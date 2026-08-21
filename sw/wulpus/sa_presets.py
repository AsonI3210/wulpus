"""Synthetic-aperture TX/RX pair presets (8x8 = 64)."""
from __future__ import annotations

from typing import List, Tuple

from wulpus.wulpus_config_models import TxRxConfig, UsConfig, WulpusConfig

SA_ELEMENT_COUNT = 8
SA_PAIR_COUNT = SA_ELEMENT_COUNT * SA_ELEMENT_COUNT


def build_sa_64_pairs() -> List[Tuple[int, int]]:
    """Return 64 (tx, rx) pairs: tx = k // 8, rx = k % 8."""
    pairs: List[Tuple[int, int]] = []
    for k in range(SA_PAIR_COUNT):
        pairs.append((k // SA_ELEMENT_COUNT, k % SA_ELEMENT_COUNT))
    return pairs


def build_sa_pair_config(tx: int, rx: int, base_us: UsConfig) -> WulpusConfig:
    """Single-config WulpusConfig for one TX/RX SA pair."""
    us = base_us.model_copy(
        update={
            "num_txrx_configs": 1,
            "tx_configs": [0],
            "rx_configs": [0],
        }
    )
    return WulpusConfig(
        tx_rx_config=[
            TxRxConfig(
                config_id=0,
                tx_channels=[tx],
                rx_channels=[rx],
                optimized_switching=True,
            )
        ],
        us_config=us,
    )
