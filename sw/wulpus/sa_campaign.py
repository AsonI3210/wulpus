"""Orchestrate 64 sequential SA measurements into one session folder."""
from __future__ import annotations

import asyncio
import os
import shutil
import time
from typing import TYPE_CHECKING, List, Optional, Tuple

from pydantic import BaseModel, Field

from wulpus.helper import PassByRef, ensure_dir, estimate_measurement_duration_seconds
from wulpus.sa_presets import SA_PAIR_COUNT, build_sa_64_pairs, build_sa_pair_config
from wulpus.wulpus_api import DATA_FILE_EXTENSION
from wulpus.wulpus_config_models import WulpusConfig
from wulpus.wulpus_model import Status

if TYPE_CHECKING:
    from wulpus.data_processing import MeasurementProcessor
    from wulpus.websocket_manager import WebsocketManager


class SaCampaignStartRequest(BaseModel):
    base_config: WulpusConfig
    interval_seconds: int = Field(gt=0, description="Seconds between measurements")


class SaCampaignStatus(BaseModel):
    active: bool = False
    session_id: str = ""
    interval_seconds: int = 0
    progress_count: int = 0
    total_pairs: int = SA_PAIR_COUNT
    current_tx: Optional[int] = None
    current_rx: Optional[int] = None
    error: Optional[str] = None


class SaCampaignConfig(BaseModel):
    active: bool = False
    session_id: str = ""
    session_dir: str = ""
    base_config: WulpusConfig
    interval_seconds: int = Field(default=10, gt=0)
    pairs: List[Tuple[int, int]] = Field(default_factory=build_sa_64_pairs)
    progress_count: int = 0
    error: Optional[str] = None

    def to_status(self) -> SaCampaignStatus:
        tx = rx = None
        if self.progress_count > 0:
            tx, rx = self.pairs[min(self.progress_count - 1, len(self.pairs) - 1)]
        elif self.active and self.pairs:
            tx, rx = self.pairs[0]
        return SaCampaignStatus(
            active=self.active,
            session_id=self.session_id,
            interval_seconds=self.interval_seconds,
            progress_count=self.progress_count,
            total_pairs=len(self.pairs),
            current_tx=tx,
            current_rx=rx,
            error=self.error,
        )


def _list_top_level_zips(measurements_dir: str) -> set[str]:
    ensure_dir(measurements_dir)
    return {
        f
        for f in os.listdir(measurements_dir)
        if f.lower().endswith(DATA_FILE_EXTENSION)
        and os.path.isfile(os.path.join(measurements_dir, f))
    }


def _pick_new_zip(measurements_dir: str, before: set[str]) -> Optional[str]:
    after = _list_top_level_zips(measurements_dir)
    new_names = after - before
    if not new_names:
        return None
    if len(new_names) == 1:
        return next(iter(new_names))
    paths = [os.path.join(measurements_dir, n) for n in new_names]
    paths.sort(key=lambda p: os.path.getmtime(p), reverse=True)
    return os.path.basename(paths[0])


async def _run_single_measurement(
    manager: WebsocketManager,
    config: WulpusConfig,
    processor: MeasurementProcessor,
) -> None:
    ready = 0
    for w in manager.get_wulpus():
        if w.get_status()["status"] == Status.READY:
            ready += 1
        w.set_config(config)
    if ready == 0:
        raise RuntimeError("No Wulpus is ready!")
    processor.reset()
    started = False
    for w in manager.get_wulpus():
        if w.get_status()["status"] == Status.READY:
            await w.start()
            started = True
    if not started:
        raise RuntimeError("No Wulpus is ready to start!")


async def _wait_ready(manager: WebsocketManager, timeout_s: float) -> bool:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if any(w.get_status()["status"] == Status.READY for w in manager.get_wulpus()):
            return True
        if not any(w.get_status()["status"] == Status.RUNNING for w in manager.get_wulpus()):
            # Not running and not ready — failed or disconnected
            if any(w.get_status()["status"] == Status.NOT_CONNECTED for w in manager.get_wulpus()):
                return False
        await asyncio.sleep(0.2)
    return False


async def sa_campaign_loop(
    manager: WebsocketManager,
    processor: MeasurementProcessor,
    campaign_info: PassByRef[Optional[SaCampaignConfig]],
    measurements_dir: str,
) -> None:
    config = campaign_info.value
    if config is None or not config.active:
        return

    ensure_dir(config.session_dir)
    est = estimate_measurement_duration_seconds(config.base_config)
    timeout_s = max(est * 2.0 + 40.0, 60.0)

    try:
        for k, (tx, rx) in enumerate(config.pairs):
            if not config.active:
                break

            pair_config = build_sa_pair_config(tx, rx, config.base_config.us_config)
            before = _list_top_level_zips(measurements_dir)

            await _run_single_measurement(manager, pair_config, processor)

            if not await _wait_ready(manager, timeout_s):
                config.error = f"Timeout or disconnect waiting for pair TX={tx} RX={rx}"
                break

            new_name = _pick_new_zip(measurements_dir, before)
            if new_name is None:
                config.error = f"No new ZIP after pair TX={tx} RX={rx}"
                break

            dest_name = f"pair_tx{tx:02d}_rx{rx:02d}{DATA_FILE_EXTENSION}"
            src = os.path.join(measurements_dir, new_name)
            dest = os.path.join(config.session_dir, dest_name)
            shutil.move(src, dest)

            config.progress_count = k + 1

            if k < len(config.pairs) - 1 and config.active:
                await asyncio.sleep(config.interval_seconds)
    except asyncio.CancelledError:
        config.error = config.error or "Campaign cancelled"
        raise
    except Exception as exc:
        config.error = str(exc)
    finally:
        config.active = False
        campaign_info.value = config
