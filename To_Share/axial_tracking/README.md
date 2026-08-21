# A-mode axial wall tracking (MATLAB)

Offline analysis of 8-channel WULPUS A-mode recordings. Tracked wall
positions from the Offline viewer are compared to a physical
volume→radius model of the silicone tube.

This folder is **not** synthetic-aperture B-mode. That path is
`To_Share/sa_bmode/` and does not depend on these files.

## What you need per trial

A folder (or ZIP) with:

- the recording ZIP (or unzipped `data.parquet`)
- `*.peak.gates.json` or `*.xcorr.gates.json`
- matching `*.tracks.parquet`
- `*.checkpoints.json` (`start_frame`, `mid_frame`, `end_frame`, `volume_ml`)

Place complete trial folders under `data/`, e.g. `data/Aug11-17mlStraight_3/`.
No CSV manifest is required. For “run these folders,” set `trial_select` in
the launcher. Optional override: set `manifest_path` to a CSV
(`data/trial_manifest.example.csv`) when discovery under `data/` is not
enough — recordings outside `data/`, mixed peak/xcorr in one batch, or
metadata missing from `checkpoints.json`. Do not put a folder name in
`manifest_path`.

Scoring uses the **mid** checkpoint: injected volume is one `volume_ml`,
compared to start as unloaded (\(V = 0\)). There is no timestamp-linked
volume trajectory, so MATLAB does not score a time-resolved diameter
curve against the pump.

Gates are **per channel**. MATLAB scores each `tx_rx_id` separately.

## Which script to run

From MATLAB, `cd` to this folder (`To_Share/axial_tracking/`), edit the
settings at the top of the launcher, then run it.

| Question | Launcher | Output |
|---|---|---|
| On this recording, how wrong is each channel’s mid ΔOD? Does averaging help? | `run_axial_simple` then `run_axial_simple_report` | `out_simple/` |
| Across trials: 4-metric errors and channel-combination strategies | `run_phase2_all` | `out/` |
| Does first-wall depth show where the tube sits? Does the shallowest channel beat a fixed channel? | `run_channel_localize` | `out_localize/` |

Start with `run_axial_simple` on a new recording. If the console prints
`CHECK MODEL`, fix `volume_ml` or free length `l_m` before batch scoring.

## Constants

| Quantity | Default |
|---|---|
| Sound speed (IPA) | 1170 m/s |
| Unloaded tube | ID 6 mm, OD 12 mm |
| Free length \(l\) | 0.72 m (override `l_m` in the launcher) |
| Physical channel order (left→right) | `4 3 5 2 6 1 7 0` |

Headline error: \(\Delta\) error \(=\) (US\(_\text{mid}\) − US\(_\text{start}\)) − (GT\(_\text{mid}\) − GT\(_0\)).
Absolute error (US\(_\text{mid}\) − GT\(_\text{mid}\)) is secondary.

## Notes

- Four-gate metrics assume a tube (top outer → top inner → bottom inner → bottom outer).
- Peak-quality ranking (`p2p`, `prominence`, `gate_snr`) is GT-free; the greedy **stop** rule still uses GT \(|\Delta\) error|. That is an analysis, not a live device rule.
- Xcorr tracks store NCC in `*_score` and cannot be ranked by peak metrics.
- Older peak parquets missing quality columns can be backfilled from the ZIP (`backfill_peak_quality.py`) or re-saved from the Offline viewer.

Package READMEs under `axial_simple/`, `axial_tracking/`, and `channel_localize/`
list output files and combination-strategy details.
