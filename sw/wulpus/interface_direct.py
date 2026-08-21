from __future__ import annotations
import asyncio
import re
from typing import Callable, Union, Optional, List
import time

import numpy as np

from bleak import BleakClient, BleakScanner, BLEDevice
from bleak.exc import BleakBluetoothNotAvailableError, BleakError
from serial.tools.list_ports_common import ListPortInfo
from typing import TYPE_CHECKING
from .interface import DongleInterface, ConnectionType, ConnectionOption
if TYPE_CHECKING:
    from wulpus.wulpus import Wulpus

# Standard Nordic UART Service (NUS) UUIDs
NUS_SERVICE_UUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
NUS_RX_CHAR_UUID = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"  # From PC to Wulpus
NUS_TX_CHAR_UUID = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"  # From Wulpus to PC
WULPUS_NAME_PATTERN = re.compile(r"WULPUS_PROBE_\d+", re.IGNORECASE)
# Short form of Nordic UART Service — probe advertises this even when the name is missing.
NUS_SERVICE_UUID_SHORT = "6e400001"
# Windows often needs a longer scan; names may arrive only in scan responses.
BLE_SCAN_TIMEOUT_S = 12.0


def _adv_service_uuids(adv_data: object | None) -> list[str]:
    if adv_data is None:
        return []
    uuids = getattr(adv_data, "service_uuids", None) or []
    return [str(u).lower() for u in uuids]


def _has_nus_service(adv_data: object | None) -> bool:
    return any(NUS_SERVICE_UUID_SHORT in u.replace("-", "") for u in _adv_service_uuids(adv_data))


def _resolve_ble_name(device: BLEDevice, adv_data: object | None) -> str | None:
    """Best-effort local name (device.name is often None on Windows until scan response)."""
    name = device.name
    if name and name not in ("Unknown", "None"):
        return name
    if adv_data is not None:
        local_name = getattr(adv_data, "local_name", None)
        if local_name:
            return str(local_name)
    metadata = getattr(device, "metadata", None)
    if isinstance(metadata, dict):
        for key in ("local_name", "name"):
            if metadata.get(key):
                return str(metadata[key])
    return None


def _is_wulpus_ble_name(name: str | None) -> bool:
    if not name:
        return False
    if WULPUS_NAME_PATTERN.fullmatch(name):
        return True
    # Allow slightly non-standard firmware names while still excluding random devices.
    return name.upper().startswith("WULPUS_PROBE")


def _is_wulpus_device(device: BLEDevice, adv_data: object | None) -> tuple[bool, str]:
    """Return (is_match, display_name)."""
    name = _resolve_ble_name(device, adv_data)
    if _is_wulpus_ble_name(name):
        return True, name or str(device.address)
    if _has_nus_service(adv_data):
        return True, name or f"WULPUS (NUS) @ {device.address}"
    return False, ""


class WulpusDongleDirect(DongleInterface):
    """
    Class representing the Wulpus via direct Bluetooth connection
    """

    def __init__(self, disconnected_callback: Optional[Callable[[BleakClient], None]] = None) -> None:
        super().__init__()
        self._devices: list[BLEDevice] = []
        self._bleak_client: Union[BleakClient, None] = None
        self._data_queue: Optional["asyncio.Queue[bytes]"] = None
        self._loop: Optional[asyncio.AbstractEventLoop] = None
        self._disconnected_callback = disconnected_callback
        self._last_frame_time: Optional[float] = None

    async def get_available(self) -> List[ConnectionOption]:
        """
        Get a list of available devices.

        Returns:
            list[dict[str, object]]: A list of dicts with keys "device", "description" and "type" (ConnectionType).
        """
        import sys

        scan_kwargs: dict = {}
        if sys.platform == "win32":
            # Passive scan on Windows often leaves device.name unset (see bleak #1717).
            scan_kwargs["scanning_mode"] = "active"

        try:
            matched: list[tuple[BLEDevice, str]] = []
            seen: set[str] = set()

            entries_list: list[tuple[str, tuple[BLEDevice, object | None]]] = []
            try:
                discovered = await BleakScanner.discover(
                    timeout=BLE_SCAN_TIMEOUT_S,
                    return_adv=True,
                    **scan_kwargs,
                )
                entries_list = list(discovered.items())
            except TypeError:
                # Older bleak without return_adv
                devices = await BleakScanner.discover(
                    timeout=BLE_SCAN_TIMEOUT_S, **scan_kwargs
                )
                entries_list = [(d.address, (d, None)) for d in devices]

            total_ble_count = len(entries_list)
            for _address, (device, adv_data) in entries_list:
                is_match, display_name = _is_wulpus_device(device, adv_data)
                if not is_match:
                    continue
                addr = str(device.address)
                if addr in seen:
                    continue
                seen.add(addr)
                matched.append((device, display_name))

            # Service-UUID filter can find the probe when the OS omits names in advertisements.
            if not matched:
                try:
                    nus_only = await BleakScanner.discover(
                        timeout=BLE_SCAN_TIMEOUT_S,
                        return_adv=True,
                        service_uuids=[NUS_SERVICE_UUID],
                        **scan_kwargs,
                    )
                    for _address, (device, adv_data) in nus_only.items():
                        addr = str(device.address)
                        if addr in seen:
                            continue
                        seen.add(addr)
                        name = _resolve_ble_name(device, adv_data)
                        matched.append(
                            (device, name or f"WULPUS (NUS) @ {addr}"))
                except TypeError:
                    pass

            matched.sort(key=lambda pair: pair[1])
            self._devices = [device for device, _name in matched]

            if not matched:
                print(
                    "BLE scan finished: no WULPUS probe found "
                    f"({total_ble_count} BLE devices seen, none matched WULPUS).\n"
                    "  • Power-cycle the probe, then scan within ~3 minutes "
                    "(firmware advertises only ~180 s after power-on).\n"
                    "  • If the USB dongle is plugged in or paired to the probe, "
                    "use the COM port in the list instead of BLE.\n"
                    "  • Disconnect the probe from phones/tablets/other PCs.\n"
                    "  • Expected BLE name: WULPUS_PROBE_0 (see fw/.../us_defines.h)."
                )

            return [
                {
                    "device": str(device.address),
                    "description": str(name),
                    "type": ConnectionType.BLE.value,
                }
                for device, name in matched
            ]
        except BleakBluetoothNotAvailableError:
            print(
                "Bluetooth is turned off or unavailable. Enable Bluetooth in Windows settings and retry."
            )
            return []
        except (OSError, BleakError) as e:
            print("Error during Bluetooth discovery:", e)
            return []

    async def connect(self, device: Optional[ListPortInfo] = None, device_str: Optional[str] = None) -> bool:
        """
        Open the device connection.
        """
        if (device):
            raise ValueError(
                "Device works only with Serial USB Dongle (not direct BLE connection)")

        target_address: Optional[str] = None
        if device_str:
            target_address = device_str
        # If a previous discovery returned devices, allow selecting by index via device.device if provided as ListPortInfo-like.
        # But for BLE we'll take device_str (MAC) as the source of truth.

        if not target_address:
            # Try to pick the first discovered WULPUS device
            if not self._devices:
                await self.get_available()
            if not self._devices:
                print("Error: no BLE WULPUS device found.")
                return False
            target = self._devices[0]
            target_address = target.address

        try:
            # Bind to the current running loop and create queue here to avoid cross-loop issues
            self._loop = asyncio.get_running_loop()
            # Reasonable buffer to absorb short bursts without unbounded growth
            self._data_queue = asyncio.Queue(maxsize=1000)
            self._bleak_client = BleakClient(
                target_address, disconnected_callback=self._disconnected_callback)
            await self._bleak_client.connect()
            await self._bleak_client.start_notify(NUS_TX_CHAR_UUID, self._notification_handler)
            return True
        except (BleakError, OSError, TimeoutError) as e:
            print("Error while trying to open BLE device:", e)
            return False

    def _notification_handler(self, _sender: int, data: bytearray):
        """
        Handle incoming notifications from the BLE device.
        """
        # Ensure we enqueue on the correct event loop thread (Bleak callback may be on another thread)
        if self._loop and self._data_queue is not None:
            def _enqueue():
                try:
                    if self._data_queue.full():
                        # Drop oldest to make space
                        self._data_queue.get_nowait()
                    self._data_queue.put_nowait(bytes(data))
                except (asyncio.QueueEmpty, asyncio.QueueFull):
                    # Swallow to avoid noisy exceptions in callback thread
                    pass
            self._loop.call_soon_threadsafe(_enqueue)

    async def close(self):
        """
        Close the device connection.
        """
        try:
            if self._bleak_client and self._bleak_client.is_connected:
                await self._bleak_client.stop_notify(NUS_TX_CHAR_UUID)
                try:
                    await self._bleak_client.disconnect()
                except BleakError:
                    pass
        except BleakError as e:
            print("Error while trying to close BLE device:", e)
        finally:
            self._bleak_client = None
            self._data_queue = None
            self._loop = None

    async def send_config(self, conf_bytes_pack: bytes):
        """
        Send a configuration package to the device.
        """
        if not self._bleak_client:
            print("Error: BLE client is not connected.")
            return False

        try:
            # NUS RX is typically write-without-response; try that first for reliability on Windows.
            try:
                await self._bleak_client.write_gatt_char(
                    NUS_RX_CHAR_UUID, conf_bytes_pack, response=False)
            except TypeError:
                await self._bleak_client.write_gatt_char(NUS_RX_CHAR_UUID, conf_bytes_pack)
            print(f"BLE config written ({len(conf_bytes_pack)} bytes)")
            return True
        except BleakError as e:
            print("Error while trying to send config to BLE device:", e)
            return False

    async def receive_data(self, wulpus: Wulpus, acq_length: int = 400):
        """
        Receives and processes data from the Wulpus device.

        Firmware sends one US frame as 4 NUS notifications (202 + 201 + 201 + 201).
        On some Windows BLE stacks those chunks are split/coalesced, so we assemble a
        byte stream and extract 804-byte frames starting at 0xFF rather than requiring
        exact notification sizes.

        Frame layout (804 bytes):
        - 1-byte start of frame marker (0xFF)
        - 1-byte tx_rx_id
        - 2-byte acquisition number (little-endian)
        - 800-byte RF data payload (400 samples of 16-bit signed integers)
        """
        if not self._bleak_client or not self._bleak_client.is_connected:
            print("Error: BLE client is not connected.")
            return None, None, None

        if self._data_queue is None:
            print("Error: Data queue not initialized.")
            return None, None, None

        # Stream buffer handles both classic 201/202 packets and fragmented/coalesced ones.
        stream = bytearray()
        FRAME_LEN = 804
        notify_count = 0
        byte_count = 0
        last_diag = time.perf_counter()
        size_hist: dict[int, int] = {}

        while wulpus.get_acquisition_running():
            try:
                data = await asyncio.wait_for(self._data_queue.get(), timeout=0.5)
            except asyncio.TimeoutError:
                now = time.perf_counter()
                if now - last_diag >= 2.0:
                    sizes = ", ".join(
                        f"{sz}B×{n}" for sz, n in sorted(size_hist.items())[:8]
                    ) or "none"
                    print(
                        f"BLE waiting for frames: notifications={notify_count}, "
                        f"bytes={byte_count}, stream={len(stream)}, sizes=[{sizes}]"
                    )
                    last_diag = now
                continue

            notify_count += 1
            byte_count += len(data)
            size_hist[len(data)] = size_hist.get(len(data), 0) + 1

            # Preserve legacy handling: first firmware packet is 202 bytes with a junk tail byte.
            if len(data) == 202 and data[0] == 0xFF:
                stream.extend(data[:201])
            else:
                stream.extend(data)

            # Extract as many complete frames as possible from the stream.
            while True:
                sof = stream.find(b"\xff")
                if sof < 0:
                    # Keep a little tail in case SOF was split across notifications.
                    if len(stream) > 3:
                        del stream[:-3]
                    break
                if sof > 0:
                    del stream[:sof]
                if len(stream) < FRAME_LEN:
                    break

                frame = bytes(stream[:FRAME_LEN])
                del stream[:FRAME_LEN]

                tx_rx_id = frame[1]
                acq_nr = int.from_bytes(frame[2:4], "little")
                rf_arr = np.frombuffer(frame[4:], dtype="<i2")

                if len(rf_arr) != acq_length:
                    print(
                        f"Warning: Malformed frame (data length {len(rf_arr)}, "
                        f"expected {acq_length}). Discarding."
                    )
                    continue

                now = time.perf_counter()
                if self._last_frame_time is not None:
                    dt_ms = (now - self._last_frame_time) * 1000.0
                    dt_str = f"{dt_ms:.1f} ms"
                else:
                    dt_str = "n/a"
                self._last_frame_time = now
                if acq_nr % 100 == 0 or acq_nr < 5:
                    absmax = int(np.max(np.abs(rf_arr))) if len(rf_arr) else 0
                    print(
                        f"state of frames: acq_nr={acq_nr}, tx_rx_id={tx_rx_id}, "
                        f"dt={dt_str}, absmax={absmax}"
                    )
                return rf_arr, acq_nr, tx_rx_id

        return None, None, None

    def get_status(self):
        if self._bleak_client and self._bleak_client.is_connected:
            addr = getattr(self._bleak_client, 'address', None)
            return f"connected to {addr}" if addr else "connected"
        return "not connected"

    def get_connection_endpoint(self) -> str:
        if self._bleak_client and self._bleak_client.is_connected:
            addr = getattr(self._bleak_client, 'address', None)
            return addr if addr else ""
        return ""


if __name__ == "__main__":
    async def _main():
        dongle = WulpusDongleDirect()
        print(await dongle.get_available())
    asyncio.run(_main())
