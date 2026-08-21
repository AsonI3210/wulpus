from __future__ import annotations

import io
import json
import os
from collections import OrderedDict
from typing import Any, Literal
from zipfile import ZipFile

import numpy as np
import pandas as pd
from fastapi import HTTPException
from pydantic import BaseModel
from scipy.signal import butter, filtfilt, find_peaks, peak_prominences

from wulpus.wulpus_config_models import WulpusConfig

META_COLS = frozenset({"tx", "rx", "aq_number", "tx_rx_id", "log_version"})
_CACHE_MAX_ENTRIES = 2


class _CachedRecording:
    __slots__ = ("config", "df_flat", "sample_cols")

    def __init__(self, config: WulpusConfig, df_flat: pd.DataFrame, sample_cols: list[str]) -> None:
        self.config = config
        self.df_flat = df_flat
        self.sample_cols = sample_cols


_recording_cache: OrderedDict[tuple[str, int], _CachedRecording] = OrderedDict()


def _sample_columns(df_flat: pd.DataFrame) -> list[str]:
    return sorted(
        (c for c in df_flat.columns if c not in META_COLS),
        key=lambda c: int(c),
    )


def _load_recording(filepath: str) -> _CachedRecording:
    mtime_ns = os.stat(filepath).st_mtime_ns
    cache_key = (os.path.abspath(filepath), mtime_ns)
    cached = _recording_cache.get(cache_key)
    if cached is not None:
        _recording_cache.move_to_end(cache_key)
        return cached

    with ZipFile(filepath, "r") as zf:
        config_raw = json.loads(zf.read("config-0.json").decode("utf-8"))
        df_flat = pd.read_parquet(io.BytesIO(zf.read("data.parquet")))

    config = WulpusConfig.model_validate(config_raw)
    sample_cols = _sample_columns(df_flat)
    entry = _CachedRecording(config=config, df_flat=df_flat, sample_cols=sample_cols)

    _recording_cache[cache_key] = entry
    while len(_recording_cache) > _CACHE_MAX_ENTRIES:
        _recording_cache.popitem(last=False)
    return entry


class RecordingInfoResponse(BaseModel):
    filename: str
    frame_count: int
    num_samples: int
    t_start_us: float | None
    t_end_us: float | None
    duration_s: float | None
    config: WulpusConfig
    tx_rx_ids: list[int] = []
    # Keys are stringified tx_rx_id for JSON object compatibility
    channel_frame_counts: dict[str, int] = {}


class RecordingFrameResponse(BaseModel):
    index: int
    aq_number: int
    tx_rx_id: int
    tx: list[int]
    rx: list[int]
    timestamp_us: float
    samples: list[float]
    # Global row in the parquet when index is channel-local
    global_index: int | None = None


class TrackPeakRequest(BaseModel):
    seed_frame: int
    seed_start: int
    seed_end: int
    search_radius: int = 30
    # Ignore samples before this index (reject early noise / near-field clutter)
    min_sample: int = 0
    # Ignore samples after this index (None = end of trace)
    max_sample: int | None = None
    # Bandpass cuts used before Hilbert envelope (same idea as offline Envelope trace)
    low_cut_hz: float | None = None
    high_cut_hz: float | None = None
    # Which signal view to run peak detection on
    signal_source: Literal["raw", "filtered", "envelope"] = "envelope"
    # Preprocessing for filtered / envelope tracks
    filter_method: Literal["bandpass", "matched"] = "bandpass"
    # Optional matched-filter overrides (offline viewer); default = recording us_config
    pulse_freq: float | None = None
    num_pulses: int | None = None
    # peak = gated local maxima; xcorr = self-referential window NCC
    track_method: Literal["peak", "xcorr"] = "peak"
    # When set, track only rows for this tx_rx_id (channel-local frames)
    tx_rx_id: int | None = None


class TrackPeakResponse(BaseModel):
    seed_frame: int
    peaks: list[int | None]
    # Per-frame NCC for xcorr; p2p for peak mode (phase-2 best_snr compat)
    scores: list[float | None] | None = None
    scores_p2p: list[float | None] | None = None
    scores_prominence: list[float | None] | None = None
    scores_gate_snr: list[float | None] | None = None


INTERFACE_ROLES = ("top_outer", "top_inner", "bottom_inner", "bottom_outer")


class GateInterfacePayload(BaseModel):
    role: Literal["top_outer", "top_inner", "bottom_inner", "bottom_outer"]
    enabled: bool = True
    seed_start: int
    seed_end: int
    search_radius: int = 30
    min_sample: int = 0
    max_sample: int | None = None
    seed_frame: int = 0
    manually_adjusted: bool = False
    signal_source: Literal["raw", "filtered", "envelope"] = "envelope"
    peaks: list[int | None] | None = None
    scores: list[float | None] | None = None
    scores_p2p: list[float | None] | None = None
    scores_prominence: list[float | None] | None = None
    scores_gate_snr: list[float | None] | None = None


class GateChannelPayload(BaseModel):
    tx_rx_id: int
    interfaces: list[GateInterfacePayload]


class SaveGatesRequest(BaseModel):
    sampling_freq_hz: float
    sound_speed_mps: float
    track_method: Literal["peak", "xcorr"] = "peak"
    filter_method: Literal["bandpass", "matched"] = "bandpass"
    signal_source: Literal["raw", "filtered", "envelope"] = "envelope"
    low_cut_hz: float | None = None
    high_cut_hz: float | None = None
    channels: list[GateChannelPayload]


class SaveGatesResponse(BaseModel):
    gates_path: str
    tracks_path: str


class LoadGatesResponse(BaseModel):
    gates: dict[str, Any]
    tracks: list[dict[str, Any]]


class GateMethodsResponse(BaseModel):
    available_methods: list[str]


class SaveCheckpointsRequest(BaseModel):
    start_frame: int
    mid_frame: int
    end_frame: int
    volume_ml: float | None = None
    angle_deg: float | None = None
    repeat: int | None = None
    tube_position: Literal["center", "end_A", "end_B"] | None = None
    notes: str = ""


class SaveCheckpointsResponse(BaseModel):
    checkpoints_path: str


class LoadCheckpointsResponse(BaseModel):
    checkpoints: dict[str, Any]


def _to_int_list(value: Any) -> list[int]:
    if isinstance(value, (list, tuple, np.ndarray)):
        return [int(v) for v in value]
    return [int(value)]


def _channel_row_indices(df_flat: pd.DataFrame, tx_rx_id: int) -> np.ndarray:
    if "tx_rx_id" not in df_flat.columns:
        return np.arange(len(df_flat), dtype=int)
    mask = df_flat["tx_rx_id"].to_numpy() == int(tx_rx_id)
    return np.flatnonzero(mask)


def _unique_tx_rx_ids(df_flat: pd.DataFrame) -> list[int]:
    if "tx_rx_id" not in df_flat.columns:
        return [0] if len(df_flat) else []
    ids = sorted({int(v) for v in df_flat["tx_rx_id"].tolist()})
    return ids


def _channel_frame_counts(df_flat: pd.DataFrame) -> dict[str, int]:
    ids = _unique_tx_rx_ids(df_flat)
    return {str(i): int(len(_channel_row_indices(df_flat, i))) for i in ids}


def _local_maxima_in_range(
    series: np.ndarray,
    start: int,
    end: int,
    min_sample: int,
    max_sample: int | None = None,
) -> list[int]:
    """Return absolute sample indices of envelope local maxima in the clipped range."""
    n = len(series)
    if n == 0:
        return []
    upper = n - 1 if max_sample is None else min(n - 1, max_sample)
    lo = max(0, min(start, end), min_sample)
    hi = min(upper, max(start, end))
    if lo > hi:
        return []
    segment = series[lo: hi + 1]
    peak_height = float(np.max(segment))
    if peak_height <= 0:
        return []
    # Require at least 10% of the local max so flat noise rarely counts as a peak
    rel_peaks, _ = find_peaks(segment, height=0.1 * peak_height)
    return [int(lo + int(p)) for p in rel_peaks]


def _pick_seed_peak(candidates: list[int], series: np.ndarray) -> int | None:
    if not candidates:
        return None
    return max(candidates, key=lambda i: float(series[i]))


def _pick_track_peak(
    candidates: list[int],
    series: np.ndarray,
    previous: int,
    min_rel_height: float = 0.35,
) -> int | None:
    """Pick the tallest strong local max; if none are strong enough, return None (coast)."""
    if not candidates:
        return None
    prev_amp = float(series[previous])
    if prev_amp <= 0:
        return max(candidates, key=lambda i: float(series[i]))
    strong = [i for i in candidates if float(series[i]) >= min_rel_height * prev_amp]
    if not strong:
        return None
    return max(strong, key=lambda i: float(series[i]))


_GATE_SNR_HALF_WIN = 3


def _clip01(x: float) -> float:
    if not np.isfinite(x):
        return 0.0
    return float(max(0.0, min(1.0, x)))


def _peak_p2p(series: np.ndarray, picked: int, candidates: list[int]) -> float:
    a1 = float(series[picked])
    if a1 <= 0:
        return 0.0
    others = [float(series[i]) for i in candidates if i != picked]
    if not others:
        return 1.0
    a2 = max(others)
    if a2 <= 0:
        return 1.0
    return _clip01(1.0 - a2 / a1)


def _peak_prominence(series: np.ndarray, picked: int, min_sample: int, max_sample: int) -> float:
    a1 = float(series[picked])
    if a1 <= 0:
        return 0.0
    lo = int(min_sample)
    hi = int(max_sample)
    if lo > hi or picked < lo or picked > hi:
        return 0.0
    segment = np.asarray(series[lo: hi + 1], dtype=float)
    rel = int(picked - lo)
    try:
        prominences, _, _ = peak_prominences(segment, [rel])
        prom = float(prominences[0])
    except ValueError:
        return 0.0
    return _clip01(prom / a1)


def _peak_gate_snr(series: np.ndarray, picked: int, min_sample: int, max_sample: int) -> float:
    a1 = float(series[picked])
    if a1 <= 0:
        return 0.0
    lo = int(min_sample)
    hi = int(max_sample)
    peak_lo = max(lo, picked - _GATE_SNR_HALF_WIN)
    peak_hi = min(hi, picked + _GATE_SNR_HALF_WIN)
    parts: list[np.ndarray] = []
    if peak_lo > lo:
        parts.append(np.asarray(series[lo:peak_lo], dtype=float))
    if peak_hi < hi:
        parts.append(np.asarray(series[peak_hi + 1: hi + 1], dtype=float))
    if not parts:
        n_med = 0.0
    else:
        noise = np.concatenate(parts)
        n_med = float(np.median(noise)) if noise.size else 0.0
        if n_med < 0:
            n_med = 0.0
    denom = a1 + n_med
    if denom <= 0:
        return 0.0
    return _clip01(a1 / denom)


def _score_peak_pick(
    series: np.ndarray,
    picked: int,
    candidates: list[int],
    min_sample: int,
    max_sample: int,
) -> tuple[float, float, float]:
    """Return (p2p, prominence, gate_snr) in [0, 1]."""
    return (
        _peak_p2p(series, picked, candidates),
        _peak_prominence(series, picked, min_sample, max_sample),
        _peak_gate_snr(series, picked, min_sample, max_sample),
    )


def _propagate_track(
    series_by_frame: np.ndarray,
    peaks: list[int | None],
    scores_p2p: list[float | None],
    scores_prominence: list[float | None],
    scores_gate_snr: list[float | None],
    start_frame: int,
    frame_indices: range,
    search_radius: int,
    min_sample: int,
    max_sample: int,
) -> None:
    """Walk frames using last good lock; expand gate while lost so the echo can be reacquired."""
    last_good = peaks[start_frame]
    if last_good is None:
        return
    lost_streak = 0
    max_radius = max(search_radius * 4, search_radius)

    for f in frame_indices:
        radius = min(search_radius + lost_streak * search_radius, max_radius)
        candidates = _local_maxima_in_range(
            series_by_frame[f],
            last_good - radius,
            last_good + radius,
            min_sample,
            max_sample,
        )
        picked = _pick_track_peak(candidates, series_by_frame[f], last_good)
        peaks[f] = picked
        if picked is not None:
            p2p, prom, gsnr = _score_peak_pick(
                series_by_frame[f], picked, candidates, min_sample, max_sample,
            )
            scores_p2p[f] = p2p
            scores_prominence[f] = prom
            scores_gate_snr[f] = gsnr
            last_good = picked
            lost_streak = 0
        else:
            scores_p2p[f] = None
            scores_prominence[f] = None
            scores_gate_snr[f] = None
            lost_streak += 1


_XCORR_MIN_NCC = 0.35


def _ncc(a: np.ndarray, b: np.ndarray) -> float:
    """Zero-mean normalized cross-correlation between equal-length 1-D windows."""
    if a.size == 0 or a.size != b.size:
        return -1.0
    a0 = a - float(np.mean(a))
    b0 = b - float(np.mean(b))
    denom = float(np.sqrt(np.sum(a0 * a0) * np.sum(b0 * b0)))
    if denom <= 0.0:
        return -1.0
    return float(np.dot(a0, b0) / denom)


def _xcorr_window_bounds(
    center: int,
    half_left: int,
    half_right: int,
    min_sample: int,
    max_sample: int,
) -> tuple[int, int] | None:
    """Return [lo, hi] inclusive sample bounds for a window centered at center, or None if OOB."""
    lo = center - half_left
    hi = center + half_right
    if lo < min_sample or hi > max_sample:
        return None
    return lo, hi


def _best_xcorr_center(
    series: np.ndarray,
    template: np.ndarray,
    last_center: int,
    search_radius: int,
    half_left: int,
    half_right: int,
    min_sample: int,
    max_sample: int,
    min_ncc: float = _XCORR_MIN_NCC,
) -> tuple[int | None, float | None]:
    """Search candidate centers near last_center; return (center, score) or (None, None)."""
    tmpl_len = int(template.size)
    if tmpl_len < 3:
        return None, None
    lo_center = max(last_center - search_radius, min_sample + half_left)
    hi_center = min(last_center + search_radius, max_sample - half_right)
    if lo_center > hi_center:
        return None, None

    best_center: int | None = None
    best_score = -1.0
    for center in range(lo_center, hi_center + 1):
        bounds = _xcorr_window_bounds(center, half_left, half_right, min_sample, max_sample)
        if bounds is None:
            continue
        lo, hi = bounds
        score = _ncc(template, series[lo: hi + 1])
        if score > best_score:
            best_score = score
            best_center = center
    if best_center is None or best_score < min_ncc:
        return None, None
    return best_center, float(best_score)


def _propagate_xcorr(
    series_by_frame: np.ndarray,
    peaks: list[int | None],
    scores: list[float | None],
    start_frame: int,
    frame_indices: range,
    template: np.ndarray,
    half_left: int,
    half_right: int,
    search_radius: int,
    min_sample: int,
    max_sample: int,
) -> None:
    """Walk frames via self-referential window NCC; expand search while lost."""
    last_good = peaks[start_frame]
    if last_good is None:
        return
    current_template = np.asarray(template, dtype=float).copy()
    lost_streak = 0
    max_radius = max(search_radius * 4, search_radius)

    for f in frame_indices:
        radius = min(search_radius + lost_streak * search_radius, max_radius)
        picked, score = _best_xcorr_center(
            series_by_frame[f],
            current_template,
            last_good,
            radius,
            half_left,
            half_right,
            min_sample,
            max_sample,
        )
        peaks[f] = picked
        scores[f] = score
        if picked is not None:
            bounds = _xcorr_window_bounds(
                picked, half_left, half_right, min_sample, max_sample,
            )
            if bounds is not None:
                lo, hi = bounds
                current_template = series_by_frame[f, lo: hi + 1].astype(float, copy=True)
            last_good = picked
            lost_streak = 0
        else:
            lost_streak += 1


def _samples_matrix(entry: _CachedRecording) -> np.ndarray:
    return entry.df_flat[entry.sample_cols].to_numpy(dtype=float)


def _bandpass_rows(matrix: np.ndarray, fs: float, low_hz: float, high_hz: float) -> np.ndarray:
    nyq = fs / 2.0
    low = max(float(low_hz) / nyq, 1e-4)
    high = min(float(high_hz) / nyq, 0.9999)
    if not (0 < low < high < 1):
        return matrix
    b, a = butter(4, [low, high], btype="band")
    return filtfilt(b, a, matrix, axis=1)


def _ideal_pulse(fs: float, pulse_freq: float, num_pulses: int) -> np.ndarray:
    """Hann-windowed sinusoid spanning approximately num_pulses cycles at pulse_freq."""
    if fs <= 0 or pulse_freq <= 0 or num_pulses <= 0:
        return np.array([1.0], dtype=float)
    n = max(3, int(round(num_pulses * fs / pulse_freq)))
    if n % 2 == 0:
        n += 1
    t = np.arange(n, dtype=float) / fs
    pulse = np.sin(2.0 * np.pi * pulse_freq * t) * np.hanning(n)
    energy = float(np.sqrt(np.sum(pulse * pulse)))
    if energy > 0:
        pulse = pulse / energy
    return pulse


def _matched_filter_rows(
    matrix: np.ndarray,
    fs: float,
    pulse_freq: float,
    num_pulses: int,
) -> np.ndarray:
    """Correlate each frame with the ideal TX pulse (direct matched filter)."""
    pulse = _ideal_pulse(fs, pulse_freq, num_pulses)
    if matrix.size == 0:
        return matrix
    return np.apply_along_axis(
        lambda row: np.correlate(row, pulse, mode="same"),
        axis=1,
        arr=matrix,
    )


def _fir_hilbert_kernel(n_taps: int = 101) -> np.ndarray:
    """Hamming-windowed FIR Hilbert transformer matching frontend hilbertEnvelope()."""
    if n_taps % 2 == 0:
        n_taps += 1
    mid = (n_taps - 1) // 2
    # Same formula as helper.ts hammingWindow
    n = np.arange(n_taps, dtype=float)
    win = 0.54 - 0.46 * np.cos(2.0 * np.pi * n / (n_taps - 1))
    h = np.zeros(n_taps, dtype=float)
    for i in range(n_taps):
        k = i - mid
        if k == 0 or k % 2 == 0:
            h[i] = 0.0
        else:
            h[i] = 2.0 / (np.pi * k)
        h[i] *= win[i]
    return h


def _fir_hilbert_imag(row: np.ndarray, kernel: np.ndarray) -> np.ndarray:
    """Match helper.ts causal FIR indexing: imag[i] = sum_k h[k]*x[i-(M-1-k)]."""
    # Equivalent to lfilter(flip(h), 1, x) / convolve with reversed kernel
    full = np.convolve(row, kernel[::-1], mode="full")
    return full[: len(row)]


def _envelope_rows(matrix: np.ndarray, n_taps: int = 101) -> np.ndarray:
    """Local FIR Hilbert envelope (not FFT hilbert) to match the offline plot."""
    if matrix.size == 0:
        return matrix
    kernel = _fir_hilbert_kernel(n_taps)
    imag = np.apply_along_axis(
        lambda row: _fir_hilbert_imag(row, kernel),
        axis=1,
        arr=matrix,
    )
    return np.hypot(matrix, imag)


def track_peak(
    filepath: str,
    seed_frame: int,
    seed_start: int,
    seed_end: int,
    search_radius: int,
    min_sample: int = 0,
    max_sample: int | None = None,
    low_cut_hz: float | None = None,
    high_cut_hz: float | None = None,
    signal_source: Literal["raw", "filtered", "envelope"] = "envelope",
    filter_method: Literal["bandpass", "matched"] = "bandpass",
    pulse_freq: float | None = None,
    num_pulses: int | None = None,
    track_method: Literal["peak", "xcorr"] = "peak",
    tx_rx_id: int | None = None,
) -> TrackPeakResponse:
    """Gated track via local maxima (peak) or self-referential window NCC (xcorr)."""
    if search_radius < 0:
        raise HTTPException(status_code=400, detail="search_radius must be >= 0")
    if min_sample < 0:
        raise HTTPException(status_code=400, detail="min_sample must be >= 0")
    if pulse_freq is not None and pulse_freq <= 0:
        raise HTTPException(status_code=400, detail="pulse_freq must be > 0")
    if num_pulses is not None and num_pulses < 1:
        raise HTTPException(status_code=400, detail="num_pulses must be >= 1")
    if track_method not in ("peak", "xcorr"):
        raise HTTPException(status_code=400, detail="track_method must be 'peak' or 'xcorr'")

    entry = _load_recording(filepath)
    full_matrix = _samples_matrix(entry)
    if full_matrix.size == 0:
        raise HTTPException(status_code=400, detail="Recording has no samples")

    if tx_rx_id is not None:
        row_idx = _channel_row_indices(entry.df_flat, int(tx_rx_id))
        if row_idx.size == 0:
            raise HTTPException(
                status_code=400,
                detail=f"No frames found for tx_rx_id={tx_rx_id}",
            )
        matrix = full_matrix[row_idx]
    else:
        matrix = full_matrix

    frame_count, num_samples = matrix.shape
    fs = float(entry.config.us_config.sampling_freq)

    if frame_count == 0 or num_samples == 0:
        raise HTTPException(status_code=400, detail="Recording has no samples")
    if seed_frame < 0 or seed_frame >= frame_count:
        raise HTTPException(status_code=400, detail="seed_frame out of range")
    if min_sample >= num_samples:
        raise HTTPException(status_code=400, detail="min_sample out of range")

    effective_max = num_samples - 1 if max_sample is None else int(max_sample)
    if effective_max < min_sample:
        raise HTTPException(status_code=400, detail="max_sample must be >= min_sample")
    effective_max = min(effective_max, num_samples - 1)

    low = low_cut_hz if low_cut_hz is not None else fs / 2 * 0.1
    high = high_cut_hz if high_cut_hz is not None else fs / 2 * 0.9
    if filter_method == "matched":
        pf = float(pulse_freq) if pulse_freq is not None else float(entry.config.us_config.pulse_freq)
        npulses = int(num_pulses) if num_pulses is not None else int(entry.config.us_config.num_pulses)
        if pf <= 0 or npulses < 1:
            raise HTTPException(status_code=400, detail="Invalid matched-filter pulse_freq / num_pulses")
        filtered = _matched_filter_rows(matrix, fs, pf, npulses)
    else:
        filtered = _bandpass_rows(matrix, fs, low, high)
    envelope = _envelope_rows(filtered)
    if signal_source == "raw":
        track_series = np.abs(matrix)
    elif signal_source == "filtered":
        track_series = np.abs(filtered)
    else:
        track_series = envelope

    peaks: list[int | None] = [None] * frame_count

    if track_method == "xcorr":
        scores: list[float | None] = [None] * frame_count
        seed_lo = max(min_sample, min(int(seed_start), int(seed_end)))
        seed_hi = min(effective_max, max(int(seed_start), int(seed_end)))
        template_len = seed_hi - seed_lo + 1
        if template_len < 3:
            raise HTTPException(
                status_code=400,
                detail="Window XC seed range must span at least 3 samples (template window).",
            )
        seed_center = (seed_lo + seed_hi) // 2
        half_left = seed_center - seed_lo
        half_right = seed_hi - seed_center
        bounds = _xcorr_window_bounds(
            seed_center, half_left, half_right, min_sample, effective_max,
        )
        if bounds is None:
            raise HTTPException(
                status_code=400,
                detail="Window XC seed window does not fit within min/max sample bounds.",
            )
        template = track_series[seed_frame, seed_lo: seed_hi + 1].astype(float, copy=True)
        peaks[seed_frame] = seed_center
        scores[seed_frame] = 1.0
        _propagate_xcorr(
            track_series,
            peaks,
            scores,
            seed_frame,
            range(seed_frame + 1, frame_count),
            template,
            half_left,
            half_right,
            search_radius,
            min_sample,
            effective_max,
        )
        _propagate_xcorr(
            track_series,
            peaks,
            scores,
            seed_frame,
            range(seed_frame - 1, -1, -1),
            template,
            half_left,
            half_right,
            search_radius,
            min_sample,
            effective_max,
        )
        return TrackPeakResponse(seed_frame=seed_frame, peaks=peaks, scores=scores)

    seed_candidates = _local_maxima_in_range(
        track_series[seed_frame], seed_start, seed_end, min_sample, effective_max,
    )
    seed_peak = _pick_seed_peak(seed_candidates, track_series[seed_frame])
    if seed_peak is None:
        raise HTTPException(
            status_code=400,
            detail=(
                f"No local maximum in seed range on {signal_source} signal "
                "(check min/max sample). Widen seed or adjust bounds."
            ),
        )
    peaks[seed_frame] = seed_peak
    scores_p2p: list[float | None] = [None] * frame_count
    scores_prominence: list[float | None] = [None] * frame_count
    scores_gate_snr: list[float | None] = [None] * frame_count
    p2p, prom, gsnr = _score_peak_pick(
        track_series[seed_frame], seed_peak, seed_candidates, min_sample, effective_max,
    )
    scores_p2p[seed_frame] = p2p
    scores_prominence[seed_frame] = prom
    scores_gate_snr[seed_frame] = gsnr

    _propagate_track(
        track_series,
        peaks,
        scores_p2p,
        scores_prominence,
        scores_gate_snr,
        seed_frame,
        range(seed_frame + 1, frame_count),
        search_radius,
        min_sample,
        effective_max,
    )
    _propagate_track(
        track_series,
        peaks,
        scores_p2p,
        scores_prominence,
        scores_gate_snr,
        seed_frame,
        range(seed_frame - 1, -1, -1),
        search_radius,
        min_sample,
        effective_max,
    )

    return TrackPeakResponse(
        seed_frame=seed_frame,
        peaks=peaks,
        scores=scores_p2p,
        scores_p2p=scores_p2p,
        scores_prominence=scores_prominence,
        scores_gate_snr=scores_gate_snr,
    )


def _sample_to_depth_mm(sample: float, fs: float, sound_speed_mps: float) -> float:
    return (float(sample) / float(fs)) * (float(sound_speed_mps) / 2.0) * 1e3


def _legacy_sidecar_paths(filepath: str) -> tuple[str, str]:
    stem = os.path.splitext(filepath)[0]
    return f"{stem}.gates.json", f"{stem}.tracks.parquet"


def _sidecar_paths(
    filepath: str,
    track_method: Literal["peak", "xcorr"],
) -> tuple[str, str]:
    stem = os.path.splitext(filepath)[0]
    method = "peak" if track_method == "peak" else "xcorr"
    return f"{stem}.{method}.gates.json", f"{stem}.{method}.tracks.parquet"


def _legacy_method_if_present(filepath: str) -> str | None:
    gates_path, tracks_path = _legacy_sidecar_paths(filepath)
    if not (os.path.isfile(gates_path) and os.path.isfile(tracks_path)):
        return None
    try:
        with open(gates_path, "r", encoding="utf-8") as f:
            doc = json.load(f)
        method = str(doc.get("track_method") or "peak")
        if method not in ("peak", "xcorr"):
            method = "peak"
        return method
    except (OSError, json.JSONDecodeError, TypeError, ValueError):
        return "peak"


def _discover_sidecar_methods(filepath: str) -> list[str]:
    """Return available track methods, preferring tagged files over legacy."""
    found: set[str] = set()
    for method in ("peak", "xcorr"):
        gates_path, tracks_path = _sidecar_paths(filepath, method)  # type: ignore[arg-type]
        if os.path.isfile(gates_path) and os.path.isfile(tracks_path):
            found.add(method)
    legacy_method = _legacy_method_if_present(filepath)
    if legacy_method is not None and legacy_method not in found:
        found.add(legacy_method)
    return sorted(found)


def _resolve_sidecar_paths_for_method(
    filepath: str,
    track_method: Literal["peak", "xcorr"],
) -> tuple[str, str]:
    """Prefer method-tagged pair; fall back to legacy if it matches this method."""
    tagged_gates, tagged_tracks = _sidecar_paths(filepath, track_method)
    if os.path.isfile(tagged_gates) and os.path.isfile(tagged_tracks):
        return tagged_gates, tagged_tracks
    legacy_gates, legacy_tracks = _legacy_sidecar_paths(filepath)
    legacy_method = _legacy_method_if_present(filepath)
    if (
        legacy_method == track_method
        and os.path.isfile(legacy_gates)
        and os.path.isfile(legacy_tracks)
    ):
        return legacy_gates, legacy_tracks
    raise HTTPException(
        status_code=404,
        detail=f"Gate/track sidecars not found for method '{track_method}'",
    )


def list_recording_gate_methods(filepath: str) -> GateMethodsResponse:
    return GateMethodsResponse(available_methods=_discover_sidecar_methods(filepath))


def _checkpoint_path(filepath: str) -> str:
    stem = os.path.splitext(filepath)[0]
    return f"{stem}.checkpoints.json"


def list_sidecar_files(filepath: str) -> list[str]:
    """Absolute paths of all present gate/track/checkpoint sidecar files."""
    paths: list[str] = []
    seen: set[str] = set()
    candidates = [
        *_legacy_sidecar_paths(filepath),
        *_sidecar_paths(filepath, "peak"),
        *_sidecar_paths(filepath, "xcorr"),
        _checkpoint_path(filepath),
    ]
    for path in candidates:
        if path in seen:
            continue
        seen.add(path)
        if os.path.isfile(path):
            paths.append(path)
    return paths


def save_recording_checkpoints(
    filepath: str,
    filename: str,
    body: SaveCheckpointsRequest,
) -> SaveCheckpointsResponse:
    """Write trial-level start/mid/end frame indices as a JSON sidecar."""
    for label, value in (
        ("start_frame", body.start_frame),
        ("mid_frame", body.mid_frame),
        ("end_frame", body.end_frame),
    ):
        if int(value) < 0:
            raise HTTPException(status_code=400, detail=f"{label} must be >= 0")

    if body.tube_position is not None and body.tube_position not in (
        "center",
        "end_A",
        "end_B",
    ):
        raise HTTPException(
            status_code=400,
            detail="tube_position must be 'center', 'end_A', 'end_B', or null",
        )

    path = _checkpoint_path(filepath)
    doc = {
        "schema_version": 1,
        "recording": filename,
        "start_frame": int(body.start_frame),
        "mid_frame": int(body.mid_frame),
        "end_frame": int(body.end_frame),
        "volume_ml": body.volume_ml,
        "angle_deg": body.angle_deg,
        "repeat": body.repeat,
        "tube_position": body.tube_position,
        "notes": body.notes or "",
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
    return SaveCheckpointsResponse(checkpoints_path=os.path.basename(path))


def load_recording_checkpoints(filepath: str) -> LoadCheckpointsResponse:
    path = _checkpoint_path(filepath)
    if not os.path.isfile(path):
        raise HTTPException(status_code=404, detail="Checkpoint sidecar not found")
    with open(path, "r", encoding="utf-8") as f:
        checkpoints = json.load(f)
    return LoadCheckpointsResponse(checkpoints=checkpoints)


def save_recording_gates(
    filepath: str,
    filename: str,
    body: SaveGatesRequest,
) -> SaveGatesResponse:
    """Write MATLAB-friendly gate metadata JSON + tracks parquet beside the ZIP."""
    if body.sampling_freq_hz <= 0:
        raise HTTPException(status_code=400, detail="sampling_freq_hz must be > 0")
    if body.sound_speed_mps <= 0:
        raise HTTPException(status_code=400, detail="sound_speed_mps must be > 0")
    if body.track_method not in ("peak", "xcorr"):
        raise HTTPException(status_code=400, detail="track_method must be 'peak' or 'xcorr'")

    gates_path, tracks_path = _sidecar_paths(filepath, body.track_method)
    gates_doc = {
        "schema_version": 1,
        "recording": filename,
        "sampling_freq_hz": float(body.sampling_freq_hz),
        "sound_speed_mps": float(body.sound_speed_mps),
        "track_method": body.track_method,
        "filter_method": body.filter_method,
        "signal_source": body.signal_source,
        "low_cut_hz": body.low_cut_hz,
        "high_cut_hz": body.high_cut_hz,
        "channels": [],
    }

    track_rows: list[dict[str, Any]] = []
    fs = float(body.sampling_freq_hz)
    c = float(body.sound_speed_mps)

    for ch in body.channels:
        if len(ch.interfaces) != 4:
            raise HTTPException(
                status_code=400,
                detail=f"Channel {ch.tx_rx_id} must have exactly 4 interfaces",
            )
        roles = [iface.role for iface in ch.interfaces]
        if tuple(roles) != INTERFACE_ROLES:
            raise HTTPException(
                status_code=400,
                detail=f"Channel {ch.tx_rx_id} interfaces must be ordered {INTERFACE_ROLES}",
            )

        ch_meta = {
            "tx_rx_id": int(ch.tx_rx_id),
            "interfaces": [],
        }
        peaks_by_role: dict[str, list[int | None] | None] = {}
        scores_by_role: dict[str, list[float | None] | None] = {}
        p2p_by_role: dict[str, list[float | None] | None] = {}
        prom_by_role: dict[str, list[float | None] | None] = {}
        gsnr_by_role: dict[str, list[float | None] | None] = {}
        for iface in ch.interfaces:
            ch_meta["interfaces"].append({
                "role": iface.role,
                "enabled": bool(iface.enabled),
                "seed_start": int(iface.seed_start),
                "seed_end": int(iface.seed_end),
                "search_radius": int(iface.search_radius),
                "min_sample": int(iface.min_sample),
                "max_sample": iface.max_sample,
                "seed_frame": int(iface.seed_frame),
                "manually_adjusted": bool(iface.manually_adjusted),
                "signal_source": iface.signal_source,
            })
            peaks_by_role[iface.role] = iface.peaks
            scores_by_role[iface.role] = iface.scores
            p2p_by_role[iface.role] = iface.scores_p2p
            prom_by_role[iface.role] = iface.scores_prominence
            gsnr_by_role[iface.role] = iface.scores_gate_snr
        gates_doc["channels"].append(ch_meta)

        lengths = [
            len(peaks_by_role[r])
            for r in INTERFACE_ROLES
            if peaks_by_role[r] is not None
        ]
        if not lengths:
            continue
        n = min(lengths)
        for frame in range(n):
            samples = []
            scores = []
            p2ps = []
            proms = []
            gsnrs = []
            for role in INTERFACE_ROLES:
                p_list = peaks_by_role[role]
                s_list = scores_by_role[role]
                sample = p_list[frame] if p_list is not None and frame < len(p_list) else None
                score = s_list[frame] if s_list is not None and frame < len(s_list) else None
                p2p_list = p2p_by_role[role]
                prom_list = prom_by_role[role]
                gsnr_list = gsnr_by_role[role]
                p2p = p2p_list[frame] if p2p_list is not None and frame < len(p2p_list) else None
                prom = prom_list[frame] if prom_list is not None and frame < len(prom_list) else None
                gsnr = gsnr_list[frame] if gsnr_list is not None and frame < len(gsnr_list) else None
                samples.append(sample)
                scores.append(score)
                p2ps.append(p2p)
                proms.append(prom)
                gsnrs.append(gsnr)

            s0, s1, s2, s3 = samples
            row: dict[str, Any] = {
                "tx_rx_id": int(ch.tx_rx_id),
                "frame": int(frame),
                "top_outer_sample": s0,
                "top_inner_sample": s1,
                "bottom_inner_sample": s2,
                "bottom_outer_sample": s3,
                "top_outer_score": scores[0],
                "top_inner_score": scores[1],
                "bottom_inner_score": scores[2],
                "bottom_outer_score": scores[3],
                "top_outer_p2p": p2ps[0],
                "top_inner_p2p": p2ps[1],
                "bottom_inner_p2p": p2ps[2],
                "bottom_outer_p2p": p2ps[3],
                "top_outer_prominence": proms[0],
                "top_inner_prominence": proms[1],
                "bottom_inner_prominence": proms[2],
                "bottom_outer_prominence": proms[3],
                "top_outer_gate_snr": gsnrs[0],
                "top_inner_gate_snr": gsnrs[1],
                "bottom_inner_gate_snr": gsnrs[2],
                "bottom_outer_gate_snr": gsnrs[3],
                "top_thickness_mm": None,
                "internal_diameter_mm": None,
                "bottom_thickness_mm": None,
                "overall_diameter_mm": None,
                "valid": False,
            }
            if s0 is not None and s1 is not None and s2 is not None and s3 is not None:
                d0 = _sample_to_depth_mm(s0, fs, c)
                d1 = _sample_to_depth_mm(s1, fs, c)
                d2 = _sample_to_depth_mm(s2, fs, c)
                d3 = _sample_to_depth_mm(s3, fs, c)
                if d0 < d1 < d2 < d3:
                    row["top_thickness_mm"] = d1 - d0
                    row["internal_diameter_mm"] = d2 - d1
                    row["bottom_thickness_mm"] = d3 - d2
                    row["overall_diameter_mm"] = d3 - d0
                    row["valid"] = True
            track_rows.append(row)

    with open(gates_path, "w", encoding="utf-8") as f:
        json.dump(gates_doc, f, indent=2)

    tracks_df = pd.DataFrame(track_rows) if track_rows else pd.DataFrame(columns=[
        "tx_rx_id", "frame",
        "top_outer_sample", "top_inner_sample", "bottom_inner_sample", "bottom_outer_sample",
        "top_outer_score", "top_inner_score", "bottom_inner_score", "bottom_outer_score",
        "top_outer_p2p", "top_inner_p2p", "bottom_inner_p2p", "bottom_outer_p2p",
        "top_outer_prominence", "top_inner_prominence",
        "bottom_inner_prominence", "bottom_outer_prominence",
        "top_outer_gate_snr", "top_inner_gate_snr",
        "bottom_inner_gate_snr", "bottom_outer_gate_snr",
        "top_thickness_mm", "internal_diameter_mm", "bottom_thickness_mm", "overall_diameter_mm",
        "valid",
    ])
    tracks_df.to_parquet(tracks_path, index=False)

    return SaveGatesResponse(
        gates_path=os.path.basename(gates_path),
        tracks_path=os.path.basename(tracks_path),
    )


def load_recording_gates(
    filepath: str,
    track_method: Literal["peak", "xcorr"] | None = None,
) -> LoadGatesResponse:
    available = _discover_sidecar_methods(filepath)
    if not available:
        raise HTTPException(status_code=404, detail="Gate sidecar not found")

    method: str
    if track_method is not None:
        if track_method not in ("peak", "xcorr"):
            raise HTTPException(status_code=400, detail="track_method must be 'peak' or 'xcorr'")
        method = track_method
    elif len(available) == 1:
        method = available[0]
    else:
        raise HTTPException(
            status_code=409,
            detail={
                "message": "Multiple gate methods available; specify track_method",
                "available_methods": available,
            },
        )

    gates_path, tracks_path = _resolve_sidecar_paths_for_method(
        filepath, method,  # type: ignore[arg-type]
    )

    with open(gates_path, "r", encoding="utf-8") as f:
        gates = json.load(f)
    tracks_df = pd.read_parquet(tracks_path)
    # Replace NaN with None for JSON
    tracks_df = tracks_df.where(pd.notnull(tracks_df), None)
    tracks = tracks_df.to_dict(orient="records")
    return LoadGatesResponse(gates=gates, tracks=tracks)


def _optional_int(value: Any) -> int | None:
    if value is None:
        return None
    if isinstance(value, (float, np.floating)) and not np.isfinite(value):
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _channel_track_series(
    filepath: str,
    tx_rx_id: int,
    signal_source: str,
    filter_method: str,
    low_cut_hz: float | None,
    high_cut_hz: float | None,
) -> np.ndarray:
    """Build the same 2-D track series track_peak uses for one channel."""
    entry = _load_recording(filepath)
    full_matrix = _samples_matrix(entry)
    row_idx = _channel_row_indices(entry.df_flat, int(tx_rx_id))
    if row_idx.size == 0:
        raise ValueError(f"No frames found for tx_rx_id={tx_rx_id}")
    matrix = full_matrix[row_idx]
    fs = float(entry.config.us_config.sampling_freq)
    low = low_cut_hz if low_cut_hz is not None else fs / 2 * 0.1
    high = high_cut_hz if high_cut_hz is not None else fs / 2 * 0.9
    if filter_method == "matched":
        pf = float(entry.config.us_config.pulse_freq)
        npulses = int(entry.config.us_config.num_pulses)
        filtered = _matched_filter_rows(matrix, fs, pf, npulses)
    else:
        filtered = _bandpass_rows(matrix, fs, float(low), float(high))
    envelope = _envelope_rows(filtered)
    if signal_source == "raw":
        return np.abs(matrix)
    if signal_source == "filtered":
        return np.abs(filtered)
    return envelope


def _peak_quality_columns_filled(tracks: pd.DataFrame) -> bool:
    cols = [f"{role}_p2p" for role in INTERFACE_ROLES]
    if any(c not in tracks.columns for c in cols):
        return False
    for col in cols:
        if pd.to_numeric(tracks[col], errors="coerce").notna().any():
            return True
    return False


def backfill_saved_peak_quality(
    zip_path: str,
    gates: dict[str, Any],
    tracks: pd.DataFrame,
) -> pd.DataFrame:
    """Score already-saved peak sample indices. Does not re-track or move peaks."""
    method = str(gates.get("track_method") or "peak")
    if method != "peak":
        raise ValueError("Peak-quality backfill only applies to peak tracks, not xcorr.")
    if _peak_quality_columns_filled(tracks):
        return tracks

    filter_method = str(gates.get("filter_method") or "bandpass")
    default_source = str(gates.get("signal_source") or "envelope")
    low_cut = gates.get("low_cut_hz")
    high_cut = gates.get("high_cut_hz")
    if low_cut is not None:
        low_cut = float(low_cut)
    if high_cut is not None:
        high_cut = float(high_cut)

    out = tracks.copy()
    for role in INTERFACE_ROLES:
        for metric in ("p2p", "prominence", "gate_snr"):
            col = f"{role}_{metric}"
            if col not in out.columns:
                out[col] = np.nan

    iface_by_tx: dict[int, dict[str, Any]] = {}
    for ch in gates.get("channels") or []:
        tx = int(ch["tx_rx_id"])
        iface_by_tx[tx] = {str(iface["role"]): iface for iface in ch.get("interfaces") or []}

    series_cache: dict[tuple[int, str], np.ndarray] = {}
    frame_col = "frame" if "frame" in out.columns else "frame_index"

    for i, row in out.iterrows():
        tx = int(row["tx_rx_id"])
        frame = int(row[frame_col])
        ifaces = iface_by_tx.get(tx, {})
        for role in INTERFACE_ROLES:
            sample = _optional_int(row.get(f"{role}_sample"))
            if sample is None:
                continue
            iface = ifaces.get(role) or {}
            source = str(iface.get("signal_source") or default_source)
            cache_key = (tx, source)
            if cache_key not in series_cache:
                series_cache[cache_key] = _channel_track_series(
                    zip_path, tx, source, filter_method, low_cut, high_cut,
                )
            series_by_frame = series_cache[cache_key]
            if frame < 0 or frame >= series_by_frame.shape[0]:
                continue
            series = series_by_frame[frame]
            n_samp = int(series.shape[0])
            min_s = int(iface.get("min_sample") or 0)
            max_raw = iface.get("max_sample")
            max_s = n_samp - 1 if max_raw is None else min(int(max_raw), n_samp - 1)
            radius = int(iface.get("search_radius") or 30)
            candidates = _local_maxima_in_range(
                series, sample - radius, sample + radius, min_s, max_s,
            )
            if sample not in candidates:
                candidates = [*candidates, sample]
            p2p, prom, gsnr = _score_peak_pick(series, sample, candidates, min_s, max_s)
            out.at[i, f"{role}_p2p"] = p2p
            out.at[i, f"{role}_prominence"] = prom
            out.at[i, f"{role}_gate_snr"] = gsnr
            score_col = f"{role}_score"
            if score_col not in out.columns:
                out[score_col] = np.nan
            existing = out.at[i, score_col]
            if existing is None or (
                isinstance(existing, (float, np.floating)) and not np.isfinite(existing)
            ):
                out.at[i, score_col] = p2p
    return out


def get_recording_info(filepath: str, filename: str) -> RecordingInfoResponse:
    entry = _load_recording(filepath)
    df_flat = entry.df_flat
    frame_count = len(df_flat)
    num_samples = len(entry.sample_cols)
    tx_rx_ids = _unique_tx_rx_ids(df_flat)
    channel_frame_counts = _channel_frame_counts(df_flat)

    t_start_us: float | None = None
    t_end_us: float | None = None
    duration_s: float | None = None
    if frame_count > 0:
        timestamps = df_flat.index.to_numpy(dtype=float)
        t_start_us = float(timestamps[0])
        t_end_us = float(timestamps[-1])
        duration_s = (t_end_us - t_start_us) / 1e6

    return RecordingInfoResponse(
        filename=filename,
        frame_count=frame_count,
        num_samples=num_samples,
        t_start_us=t_start_us,
        t_end_us=t_end_us,
        duration_s=duration_s,
        config=entry.config,
        tx_rx_ids=tx_rx_ids,
        channel_frame_counts=channel_frame_counts,
    )


def get_recording_frame(
    filepath: str,
    index: int,
    tx_rx_id: int | None = None,
) -> RecordingFrameResponse:
    entry = _load_recording(filepath)
    df_flat = entry.df_flat

    if tx_rx_id is not None:
        row_idx = _channel_row_indices(df_flat, int(tx_rx_id))
        if index < 0 or index >= len(row_idx):
            raise HTTPException(status_code=404, detail="Frame index out of range for channel")
        global_index = int(row_idx[index])
    else:
        if index < 0 or index >= len(df_flat):
            raise HTTPException(status_code=404, detail="Frame index out of range")
        global_index = index

    row = df_flat.iloc[global_index]
    samples = row[entry.sample_cols].to_numpy(dtype=float).tolist()

    frame_tx_rx_id = int(row["tx_rx_id"]) if "tx_rx_id" in df_flat.columns else global_index
    aq_number = int(row["aq_number"]) if "aq_number" in df_flat.columns else global_index

    return RecordingFrameResponse(
        index=index,
        aq_number=aq_number,
        tx_rx_id=frame_tx_rx_id,
        tx=_to_int_list(row["tx"]),
        rx=_to_int_list(row["rx"]),
        timestamp_us=float(df_flat.index[global_index]),
        samples=samples,
        global_index=global_index,
    )
