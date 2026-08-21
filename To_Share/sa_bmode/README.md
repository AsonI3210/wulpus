# Synthetic-aperture B-mode (MATLAB)

Offline envelope delay-and-sum (DAS) B-mode from a 64-pair synthetic-aperture
(SA) campaign. One ZIP per TX/RX pair, loaded as an RF cube
`[samples × RX × TX]` and beamformed over the 1×8 collinear array.

This folder is **self-contained**. It does not use `To_Share/axial_tracking/`
or `playback/`. It is **not** A-mode wall tracking.

Do not use the live dashboard SA DAS view for publication figures. That UI
still assumes a 2×4 layout at 520 µm pitch; this package uses the 1×8
geometry below.

## What you need per trial

A folder of **64 measurement ZIPs** from the WULPUS SA campaign (one ZIP per
TX/RX pair), e.g. `July03-SingleWire/`. Place that folder **in this
directory** (`To_Share/sa_bmode/`), next to `run_manual_das_compare.m`.

This is not a single 8-channel A-mode ZIP. Gates, tracks, and checkpoints
are not used here.

## Which script to run

From MATLAB, `cd` to this folder (`To_Share/sa_bmode/`), set
`trial_folder_names` (and any flags) at the top of
`run_manual_das_compare.m`, then run it.

| Goal | Setting |
|---|---|
| Envelope B-mode (supported) | `BEAMFORMER = 'envelope'` (default) |
| Optional RX F-number / Hanning | `APODIZATION_ENABLED`, `USE_HANNING` |
| A-mode overlay | `SHOW_AMODE = true` |
| Pulse-echo pair stack | `SHOW_PULSE_ECHO = true` |
| TX–RX coverage map | `SHOW_TX_RX_COVERAGE = true` |
| Pitch / sound-speed PNG sweep | set `RUN_SWEEP = true` in the second section |

Hilbert envelopes per TX–RX pair are delay-aligned with round-trip time
\(\tau = (d_\mathrm{tx} + d_\mathrm{rx}) / c\) and summed
(`manual_das_sa.m`).

## Beamformers

**Supported:** envelope DAS (`manual_das_sa.m`). Use this for figures.

**Unfinished:** coherent RF DAS (`manual_das_sa_coherent.m`) and MV-Capon
(`manual_mv_capon_sa.m`). The launcher can set `BEAMFORMER` to `'coherent'`,
`'both'`, or `'mv-capon'`, but those paths do not produce the expected
results. Do not use them for reported images.

## Constants

| Quantity | Default |
|---|---|
| Sound speed (IPA) | 1170 m/s |
| Pitch | 905.7 µm (`PITCH_M` in the launcher) |
| Physical channel order (left→right) | `4 3 5 2 6 1 7 0` |
| Sampling | 8 MHz, 400 samples (~29 mm imaging depth) |

Element positions use that pitch directly (`slot_factor * PITCH_M`).
A 900–915 µm sweep means 900–915 µm.

## Notes

- MATLAB TX/RX indices in `ACTIVE_ELEMENT_INDICES` are 1–8 (hardware
  channels 0–7).
- Sweep PNGs write under `pitch_c_sweep/<trial>/` in this folder.
- This package does not score wall thickness or diameter; that is
  `To_Share/axial_tracking/`.
