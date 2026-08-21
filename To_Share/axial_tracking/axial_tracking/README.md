# Axial wall-tracking analysis (MATLAB)

Multi-trial scoring of gated A-mode tracks vs the physical volume→radius
model (four metrics, channel fusion, incremental \(k\), repeatability).

See the package-root README for trial files, `cd`, and constants. Run
`run_phase2_all` (set `trial_select` to one `data/` folder name, or leave
blank for all discovered trials).

## Outputs (`out/`)

| File | Meaning |
|---|---|
| `all_errors.csv` | Per channel × checkpoint × metric abs/Δ errors |
| `mid_error_summary.csv` | Mid RMSE/mean by channel × factors |
| `combination_errors.csv` | Mid Δ fusion strategies |
| `combination_summary.csv` / `combination_win_rates.csv` | Combo aggregates; win-rate vs best single |
| `incremental_*.csv` | Error vs channel count \(k\) (oracle-ranked) |
| `repeatability_*.csv` | Repeat-to-repeat spread |
| `discover_skipped.txt` | Incomplete packages skipped during discovery |
| `figures/` | Per-metric raw/combo errors, win rates, `combo_vs_gt_*.png` |

Set `show_outputs = false` in the launcher if you do not want CSVs / the
figures folder opened automatically.

## Scoring notes

- Primary GT is the **physical model** (`wulpus_tube_gt_model`): unloaded
  ID 6 mm, OD 12 mm, free length \(l = 0.72\) m (override via
  `wulpus_tube_gt_params`). Mid uses `volume_ml`; start is \(V = 0\). There
  is no timestamp-linked volume trajectory.
- Headline metrics: **Δ error** `(US_mid−US_start)−(GT_mid−GT_0)` and
  **absolute error** `US_mid−GT_mid` at mid. Figures split these by `od` /
  `id` / `top_thickness` / `bottom_thickness` (no pooling).
- Top and bottom wall thickness are each compared to the **same** model
  thickness.
- Trial factors (`volume_ml`, `tube_position`, …) come from
  `*.checkpoints.json`.
- **Combinations** (`wulpus_combine_channels`); choose which run via
  `combo_strategies` in `run_phase2_all.m`:
  - `simple_avg`: mean of all finite channels.
  - `best_snr` / `snr_weighted`: greedy rank by `*_score` (NCC on window XC;
    p2p on peak tracks after backfill).
  - `best_p2p` / `best_prominence` / `best_gate_snr`: greedy rank by those
    peak-quality scores (peak tracks only; xcorr trials skip these).
  - `fixed_location` / `agreement`: rank by physical slot vs
    `location_center_tx`, or agreement with the median of others. Then
    **greedily add** with a **simple mean**; stop when mid `|abs_err|`
    would get worse.
  - `fixed_location` ranks by distance along the probe (left→right
    `4 3 5 2 6 1 7 0`), not numeric `tx_rx_id`. Set `location_center_tx` in
    `run_phase2_all` (blank = physical midpoint between channels 2 and 6;
    e.g. `4` left, `6` near mid, `0` right). The chosen channel need not be
    present in the trial.
  - `oracle_best`: single best channel by \|Δ error\| (GT upper bound;
    excluded from win-rate).
  - Peak quality is backfilled from the ZIP + saved peaks when those
    parquet columns are missing.
- **Incremental \(k\)** still ranks by within-trial \|Δ error\| (oracle
  diagnostic), separate from greedy combos.
