"""Fill p2p / prominence / gate_snr on an existing peak tracks parquet.

Uses saved peak sample indices and the recording ZIP. Does not re-track.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SW_DIR = REPO_ROOT / "wulpus-1.1.3" / "sw"
if str(SW_DIR) not in sys.path:
    sys.path.insert(0, str(SW_DIR))

import pandas as pd  # noqa: E402

from wulpus.recording_viewer import backfill_saved_peak_quality  # noqa: E402


def _pick_sidecars(folder: Path) -> tuple[Path, Path]:
    peaks = sorted(folder.glob("*.peak.gates.json"))
    if not peaks:
        legacy = sorted(folder.glob("*.gates.json"))
        legacy = [p for p in legacy if ".peak." not in p.name and ".xcorr." not in p.name]
        if not legacy:
            raise FileNotFoundError(f"No peak gate JSON in {folder}")
        gates_path = legacy[0]
        tracks_path = gates_path.with_name(gates_path.name.replace(".gates.json", ".tracks.parquet"))
        return gates_path, tracks_path
    gates_path = peaks[0]
    tracks_path = gates_path.with_name(gates_path.name.replace(".peak.gates.json", ".peak.tracks.parquet"))
    return gates_path, tracks_path


def _resolve_zip(folder: Path, gates: dict) -> Path:
    rec = gates.get("recording")
    if rec:
        cand = folder / str(rec)
        if cand.is_file():
            return cand
    zips = sorted(folder.glob("*.zip"))
    if len(zips) == 1:
        return zips[0]
    if zips:
        return zips[0]
    raise FileNotFoundError(
        f"Recording ZIP not found in {folder}. Put the WULPUS zip beside the peak tracks."
    )


def _resolve_inputs(data_path: Path) -> tuple[Path, Path, Path]:
    if data_path.is_file() and data_path.suffix.lower() == ".zip":
        folder = data_path.parent
        gates_path, tracks_path = _pick_sidecars(folder)
        return data_path, gates_path, tracks_path
    if not data_path.is_dir():
        raise FileNotFoundError(f"Not a trial folder or zip: {data_path}")
    gates_path, tracks_path = _pick_sidecars(data_path)
    with gates_path.open(encoding="utf-8") as f:
        gates = json.load(f)
    zip_path = _resolve_zip(data_path, gates)
    return zip_path, gates_path, tracks_path


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python backfill_peak_quality.py <trial_folder_or_zip>", file=sys.stderr)
        return 2
    data_path = Path(sys.argv[1]).resolve()
    zip_path, gates_path, tracks_path = _resolve_inputs(data_path)
    if not tracks_path.is_file():
        raise FileNotFoundError(f"Tracks parquet not found: {tracks_path}")
    with gates_path.open(encoding="utf-8") as f:
        gates = json.load(f)
    tracks = pd.read_parquet(tracks_path)
    filled = backfill_saved_peak_quality(str(zip_path), gates, tracks)
    filled.to_parquet(tracks_path, index=False)
    print(f"Wrote peak-quality columns to {tracks_path}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"backfill_peak_quality failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
