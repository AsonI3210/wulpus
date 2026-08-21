# Channel-position localization (MATLAB)

Does first-wall (top-outer) arrival depth, compared across the 8 channels,
show where the tube sits under the array — and does picking the shallowest
channel beat a fixed hardware channel on mid ΔOD error?

You read lateral location off the curves. The code does **not** assign
named positions (`center` / `end_A` / `end_B`).

See the package-root README for trial files, `cd`, and constants. Edit
`trial_select` / `depth_frame` / `fixed_tx` at the top of
`run_channel_localize.m`, then run it. Outputs go to `out_localize/`
(does not touch `out/` or `out_simple/`).

The recording ZIP is needed only for the supporting amplitude figure.
Depth and Δ-error run without it.

| Setting | Meaning |
|---|---|
| `trial_select = ''` | all discovered trials under `data/` |
| `trial_select = 'Aug11-17mlStraight_3'` | one folder |
| `trial_select = {'A','B'}` | several folders at once |
| `depth_frame` | `'start'` (default), `'mid'`, or `'end'` |
| `fixed_tx` | hardware ID for the fixed-choice baseline (default `4`) |

## What it does

Depth is the **tracked** `top_outer_sample` at the chosen checkpoint frame,
converted with the gate JSON `sampling_freq_hz` and `sound_speed_mps`. Gate
seed windows are not used (they can be identical across channels).

X-axis is **physical slot** left→right (`4 3 5 2 6 1 7 0`), with tick labels
showing those hardware IDs. Raw `tx_rx_id` order is not spatial.

Mid ΔOD error uses the same scoring as `run_axial_simple` (one `volume_ml`
at mid vs start at \(V = 0\)).

## Figures

| File | When several trials are selected |
|---|---|
| `figures/depth_vs_channel_overlay.png` | **One overlay**, different color per trial |
| `<trial_id>/delta_err_vs_channel.png` | **One PNG per trial** |
| `<trial_id>/amp_vs_channel.png` | **One PNG per trial** (skipped if no ZIP) |

A vertical line on the per-trial plots marks that trial’s min-depth slot.

## Tables / headline

| File | Meaning |
|---|---|
| `depth_long.csv` | one row per trial × channel |
| `min_depth_summary.csv` | min-depth channel vs `fixed_tx` on mid `\|ΔOD error\|` |

Console prints how many trials the min-depth channel beat the fixed channel,
plus mean `|ΔOD error|` for each rule.

Ties on min depth pick the **leftmost** physical slot (no GT).
