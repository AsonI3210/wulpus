# Parallel axial track (ΔOD, one trial at a time)

On **this** recording: how wrong is each channel’s mid ΔOD, and does a
simple average of the usable channels help?

See the package-root README for trial files, `cd`, and constants.
Edit `trial_data_path` (and optionally `rank_by`) at the top of
`run_axial_simple.m`, then run it. Each trial writes
`out_simple/<trial_id>/` so runs do not overwrite each other.

## Steps

### Step 0 — coverage

`coverage.csv` lists every `tx_rx_id` in the tracks file. A channel is
**scored** only if start and mid overall-diameter are finite. Missing
channels are skipped; nothing is hard-coded.

### Step 1 — is the model expansion plausible?

The GT model maps injected volume \(V\) to ID / OD / thickness. This trial
only supplies \(V\) (from checkpoints) and the US ΔOD numbers.

**Plausible** means: the **median US ΔOD** across scored channels is in the
same ballpark as **model(\(V\)) − model(0)**. If US says ~1 mm and the model
says ~0.1 mm (or several mm), free length \(l\) or `volume_ml` is probably
wrong — fix that before trusting errors.

Console prints `plausible` or `CHECK MODEL`. Table: `gt_prediction.csv`.
Figure: `figures/step1_gt_vs_us.png`.

ID / thickness from the model are printed in that table; they are not
scored here.

### Step 2 — error per channel (report this)

`channel_od_errors.csv`:

| Column | Meaning |
|---|---|
| `us_delta` | `od_mid − od_start` |
| `gt_delta` | `model(V) − model(0)` |
| `delta_err` | `us_delta − gt_delta` |
| `abs_err` | `od_mid − model(V)` (absolute size; secondary) |
| `p2p` | mean of four-wall peak-to-second-peak at mid (peak tracks) |
| `prominence` | mean relative prominence at mid (peak tracks) |
| `gate_snr` | mean gate SNR at mid (peak tracks) |

Quality columns are NaN on old peak files until MATLAB backfills them
(or you re-save gates) and on xcorr tracks. Figure:
`figures/step2_channel_errors.png`.

### Report figures (copy into slides / paper)

From the CSVs, not the diagnostic Step 2/3 windows:

```matlab
run_axial_simple_report
```

Writes `out_simple/figures/`:

| File | What it is |
|---|---|
| `per_channel_delta_err.png` | Mid ΔOD error by channel, all trials |
| `simple_avg_vs_best_single.png` | \|simple average error\| vs \|best single error\| |

Each trial folder also gets `figures/report_channel_errors.png` and
`report_avg_vs_best.png`.

### Step 3 — simple average

Mean of `us_delta` over **scored** channels only. Table `simple_average.csv`
has the fused ΔOD, its error vs GT, and whether that beats the best single
channel. Figure: `figures/step3_simple_average.png`.

### Step 4 — more trials

Same script, different `trial_data_path`. Each run is independent.

### Step 5 — greedy ranking

In `run_axial_simple.m` set `rank_by`:

| `rank_by` | Order |
|---|---|
| `'delta_err'` (default) | ascending `|ΔOD error|` (GT oracle) |
| `'p2p'` | descending peak-to-second-peak |
| `'prominence'` | descending relative prominence |
| `'gate_snr'` | descending gate SNR |

Quality ranking is GT-free (device-like). The **stop** rule still uses
`|fused ΔOD error|` vs GT. Peak-quality scores are 0–1 (higher is better).
Older peak tracks can be backfilled from the ZIP; xcorr tracks cannot be
ranked by the peak metrics.

Table: `greedy_od.csv` + `greedy_incremental.csv`. Figure:
`figures/step5_greedy_od.png`.

ID / thickness scoring is deferred to `run_phase2_all`.

## Override GT length

In `run_axial_simple.m` set `l_m` (meters) if the clamp length is not
0.72 m. The model stays the same function; only \(l\) and this trial’s
\(V\) change.
