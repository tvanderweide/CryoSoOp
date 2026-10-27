# Brundage SoOp P-band Processing

MATLAB post-processing pipeline and interactive viewer for Brundage P-band
signals-of-opportunity (SoOp) radiometer data: turns raw two-channel I/Q
captures into calibrated, geometry-corrected phase measurements sensitive to
snow depth, plus a season-wide RFI diagnostic and an interactive viewer for
inspection.

## Quick start

Run the entry script in MATLAB:

```matlab
CryoSoOp
```

It detects its runtime context automatically and behaves accordingly:

| Context | Behavior |
|---|---|
| HPC batch job (SLURM `sbatch`, `matlab -batch`) | Processing only (parfor), no viewer, no display |
| MATLAB GUI on the HPC (remote desktop) | Processing, then the interactive viewer opens |
| MATLAB GUI on a local PC | Interactive viewer; processing toggles exist but default off |

Every stage checks its own existing output and appends only new work, so
re-running `CryoSoOp` costs nothing beyond whatever is actually new — it
is always safe to re-run.

### Data and output paths

Point `cfg.data_dir` at your raw-capture root and `cfg.out_dir` at the
product directory near the top of `CryoSoOp.m`; both layouts described
under [Dual-format support](#dual-format-support-legacy-flat-vs-cryosoop-per-run)
are discovered automatically from `cfg.data_dir`.

### Processing toggles

Near the top of `CryoSoOp.m`, seven toggles gate the pipeline stages
(`run_L1`, `run_calib`, `run_snr`, `run_satid`, `run_L2`, `run_rfi`,
`run_sigma0`); set them to match the stages you need. A full local pass
against an external data drive reads the whole capture set (hundreds of GB
for a multi-week collection) and takes hours.

### Inspecting an RFI-excised set

The viewer and the downstream stages both operate on whatever `cfg.out_dir`
points at. To inspect an excised product set instead of the base one, point
`cfg.out_dir` at that method's directory (e.g. `...\L1_notch`) and re-run.

## Deploying at a new site

Everything site-, machine-, and season-specific — including the SDR /
correlation constants — lives in **one file:
[`site_config.json`](site_config.json)** (read by `CryoSoOp.m` and
`tools/make_muos_elevation.py`, so site coordinates and season dates cannot
drift between the two). A pre-seeded starter for the CSSL deployment is
provided as [`site_config_CSSL.json`](site_config_CSSL.json) — fill in the
`null` fields, then rename it to `site_config.json` (keeping the previous
site's copy under another name). Checklist:

1. **Edit `site_config.json`** —
   - `paths.local` / `paths.hpc`: data root, stable-inputs dir, and dated
     output root for each machine you run on (`CryoSoOp.m` picks the
     block automatically).
   - `site`: name, antenna `lat`/`lon`/`alt_m` (WGS84 ellipsoidal, at the
     antenna phase center), `tower_h_m`, `capture_tz`, and the antenna
     gain/pol fields (`ant_gain_direct_dbi`, `ant_gain_reflected_dbi`,
     `ant_pol_direct`, `ant_pol_reflected` — boresight dBic; see
     `docs/config-reference.md`). Optional pointing provenance:
     `ant_az_mag_deg`, `ant_el_direct_deg`, `ant_tilt_reflected_deg`
     (as-installed boresight; not read by any stage yet).
   - `sdr`: sample rate, center frequency, integration/segment settings,
     `peak_lag`, `lag_half_win`, and `T_load_K` — copy the Brundage block
     unchanged unless the receiver hardware or capture settings differ
     (rationale per field: `docs/config-reference.md`).
   - `season`: `start`/`end` dates, candidate NORAD ids, and the confirmed
     `norad` (see step 4).
   - `weather` (optional): a local TOA5 `.dat` logger file, the per-site
     column names behind the viewer's four weather overlays —
     `wx_temp_cols` (two temperatures), `wx_depth_cols` (snow-depth
     distance + depth pair), `wx_swe_cols` (snow-scale SWE value + error
     code), and DTC settings: `wx_dtc_cols` (header pattern or ordered list),
     `wx_dtc_sensor_spacing_cm`, `wx_dtc_bottom_height_cm`, and
     `wx_dtc_order`; null/absent keys fall back to the Brundage headers and
     cable-spec geometry — and
     `wx_tz` — the logger's clock
     zone (Campbell loggers run fixed standard time year-round; Brundage is
     UTC−7, i.e. `"Etc/GMT+7"` — note the POSIX sign convention: `Etc/GMT+7`
     IS UTC−7). When set, weather timestamps are converted into the capture
     timebase so the viewer overlay aligns; when absent, they pass through
     unconverted (the legacy-season behavior).
   - `gating` (optional): set `"toggle": true` at sites with the ~100 ms periodic
     RFI pulses seen at CSSL. `"mode"` selects which intervals are kept —
     `"quiet"` (the MUOS signal, the default) or `"loud"` (the RFI itself).
     `"window_ms"` is the rolling mean-power window; `"transition_ms"` is the
     guard band blanked at both capture ends and each side of every internal
     transition. An absent block, or `"toggle": false`, processes ungated.
     Read the enablement conditions in `docs/config-reference.md` before
     turning this on for science products.
2. **Capture timezone** — `site.capture_tz` names the timebase of the
   capture filename stamps. cryosoop builds from 2026-07 on stamp **UTC in
   code** (independent of the Pi's OS timezone), so for new deployments set
   `"UTC"` — `compute_L1` refuses to process UTC-marked runs (summary.json
   `wall_clock: "UTC"`) under a local zone. For **legacy pre-UTC data** set
   the IANA zone of the acquisition computer's clock at capture time (e.g.
   `"America/Boise"`; the field is how `compute_L2` /
   `compare_sat_candidates` convert to UTC for the elevation tables, with
   daylight-saving transitions handled automatically). Never mix UTC-era and
   legacy runs under one data root — the field applies to the whole tree.
   Caution: if it is wrong or missing on legacy data, timestamps are treated
   as already-UTC, which silently misaligns every satellite-geometry product
   by the UTC offset.
3. **Elevation tables** — regenerate with `tools/make_muos_elevation.py`
   (its `--lat/--lon/--alt/--start/--end/--norad` defaults come from
   `site_config.json`, so after step 1 no arguments are needed; CLI flags
   still override). Place the CSVs in the stable-inputs dir
   (`paths.*.input_dir`).
4. **Confirm the tracked satellite** — do not assume the same MUOS bird.
   Run the sat-id stage (`run_satid`, i.e. `compare_sat_candidates`) over
   the season's L1 output first, then set `season.norad` to the confirmed
   id before enabling `run_L2`.
5. **SLURM only** — the `#SBATCH` partition/log/mail lines and the `cd`
   path in `run_BrundageSoOp.sh` are HPC-account-specific and must be
   edited in that script (batch directives cannot read a config file).

## Dual-format support (legacy flat vs. cryosoop per-run)

`compute_L1`, `compute_calib`, and `compute_rfi_spectrum` discover raw
captures with a recursive `dir(fullfile(cfg.data_dir, '**', '<pattern>'))`
glob. `'**'` matches zero or more path levels, so the same code path finds
captures in both layouts without a format flag:

- **Legacy flat layout** (an earlier `rx_samples_to_file`-based acquisition,
  one process per capture): all `.dat` files sit directly in `cfg.data_dir`.
- **cryosoop per-run layout** (`DataCollection/`, current acquisition
  program): each run writes `<DATA_ROOT>/<YYYYMMDD>/<HHMMSS>/` with its own
  `.dat` captures, `events.csv`, `RunLog.log`, `config_effective.yaml`, and
  `summary.json`. `cfg.data_dir` should point at `<DATA_ROOT>`; the nested
  run folders are found automatically. Every downstream path is built from
  the actual hit's `.folder` (never assumed relative to `cfg.data_dir`).
  Mixed trees (flat legacy files at the root plus per-run subfolders) are
  handled per capture: subfolder captures group by their exact containing
  folder, root captures by time gaps.

**Session identity (schema v6, 2026-07-17)**: one cryosoop run folder ==
one UHD session, and that identity is persisted. `compute_L1` and
`compute_calib` write a `session_id` column into their CSVs — the
`<YYYYMMDD>/<HHMMSS>` run-folder key, `legacy-flat` (capture at the data
root), or `unknown` (raw file missing / ambiguous mapping; fails closed —
excluded from chain calibration) — and patch existing CSVs in place from a
metadata-only disk scan (no reprocessing; a stage errors rather than
appending to an unmigrated file). `compute_L2`'s chain-phase calibration
joins session-keyed captures to their own session's calib run by exact
identity (elapsed time is diagnostic only), keeps the historical
nearest-run-in-time join for `legacy-flat` rows, and records the
association per row (`chain_session` column). Before appending
incrementally it checks a config/algorithm stamp
(`BrundageSoOp_L2_chaincal_stamp.json`) AND recomputes every existing
row's chain association — any difference (config change, shifted session
mean, newly usable calibration, repaired provenance) forces a full (cheap)
L2 rebuild plus a sigma0 `_stale_*` rename.

A handful of other contract details changed with the cryosoop acquisition
program and are handled transparently by the stages, but are worth knowing
before debugging a mismatch:

- **File-name prefixes**: cryosoop emits only `UHF__NL_`, `UHF__L_`, and
  `UHF_` (signal). The legacy "small" end-of-run sets (`UHF__NLs_`,
  `UHF__Ls_`) do not exist in cryosoop output — the sequence is 4 NL + 4 L +
  15 Signal captures, all within one UHD session (vs. the legacy 2+2+15+2+2
  split across a start/end pair). `compute_calib`'s pairing handles both
  shapes.
- **Exact capture size**: a clean cryosoop capture is exactly
  `round(duration_s * fs) * 4` bytes (160,000,000 B at 2.0 s / 20 MS/s);
  legacy captures were ~156 MB (slightly truncated). `cfg.min_bytes` (the
  144 MB size gate) is unchanged and passes both.
- **Overflow tracking**: cryosoop logs overflow/late-sequence events in each
  run's `events.csv` (see the DataCollection output contract in
  `DataCollection/README.md`) instead of a UHD stdout log.
  `tools/find_overflows.m` is dual-mode (see its header) — point it at a
  `<DATA_ROOT>` directory or a single `events.csv` for events mode, or at a
  legacy acquisition stdout log for log mode; it auto-detects which.
- **Radio parameters are unchanged**: 370 MHz center, 20 MS/s, gain 54,
  `sc16` (interleaved I/Q int16), ch0 = A:A (direct), ch1 = A:B (reflected),
  capture clock `America/Boise` local time for the legacy 2025-26 season
  (cryosoop builds from 2026-07 on stamp UTC — see the timezone checklist
  item above). Nothing in the signal-processing constants (`cfg.fs`,
  `cfg.Ti`, `cfg.peak_lag`, etc.) needs to change between formats.

## Layout

```
Processing/
  CryoSoOp.m          entry script (run this)
  soop_setup_paths.m      path setup (idempotent; called first by the entry)
  soop_run_pipeline.m     parpool sizing + stage dispatch + per-method downstream loop
  stages/                 one file per processing stage (see below)
  rfi/                    RFI excision: rfi_excise.m, rfi_propose_bands.m
  lib/                    BrundageSoOp_fun.m — shared helper library used by the viewer
  tools/                  find_overflows.m, make_muos_elevation.py — season-input generators
  viewer/                 interactive uifigure viewer, split into 12 modules
  tests/                  MATLAB unit tests (rfi_excise, rfi_propose_bands)
  docs/                   config-reference.md — every cfg field, units, defaults
  run_BrundageSoOp.sh     sbatch wrapper for the HPC batch context
```

## Pipeline stages

Dispatched in order by `soop_run_pipeline`:

1. **compute_L1** cross-correlates two-channel signal captures, producing
   peak lag/amplitude/phase (time- and frequency-domain) per capture.
2. **compute_calib** pairs no-load/load calibration captures and derives
   receiver-chain calibration terms (gains, noise powers, correlation
   coefficients). It also passes each pair through compute_L1's Signal
   operator (Hann segments, the signal `rfi_bands`, full-band / MUOS bins) to
   write band-matched `kappa_`, `GPL_De_`, `GPL_Re_`, `P_DN_`, `P_RN_` columns
   (suffix `_fd` / `_fd_muos`, ADC² in L1 units) for the calibrated power
   ratio, and records that operator in `BrundageSoOp_calib_bandmatch.json`.
3. **compute_rfi_spectrum** — season-wide diagnostic: aggregates PSD,
   spectral occupancy, spectral kurtosis, and inter-channel coherence across
   sample captures, and proposes RFI excision bands. Runs once per dataset —
   Signal, NL (noise+load), and L (load-only) — writing
   `rfi_spectrum{,_NL,_L}.csv`/`.png` and `rfi_bands_proposed{,_NL,_L}.csv`.
   NL/L band-finding is PSD-excess only (no spectral-kurtosis gate). The curated
   band files applied downstream are `rfi_bands.csv` (signal, compute_L1) and
   `rfi_bands_NL.csv` / `rfi_bands_L.csv` (per calibration state, compute_calib);
   a missing calibration band file leaves that state unexcised.
4. **compute_snr** — SNR distribution across the season; a candidate
   detection threshold.
5. **compare_sat_candidates** scores candidate MUOS satellites against the
   observed sky-signal phase to confirm which one the antenna is tracking.
6. **compute_L2** — applies the geometric range correction and receiver-chain
   phase calibration to produce the final corrected phase series.
7. **compute_sigma0** derives apparent normalized bistatic radar cross
   section (sigma0) and coherent power reflectivity (Gamma) via a
   direct-referenced radar equation, from L1 (incl. its channel-power
   columns), L2's corrected phase and elevation angle, compute_calib's gain
   ratio, the elevation table's range, and SNOdar snow depth for the
   snow-corrected footprint variant. Writes `BrundageSoOp_sigma0.csv` per
   RFI-method product dir; requires re-running `compute_L1` on any season
   processed before the channel-power columns existed.

Full detail on inputs, outputs, CSV columns, and per-stage configuration
fields is in each `stages/*.m` file header and in
[`docs/config-reference.md`](docs/config-reference.md).

## RFI excision

Off by default. When enabled (`cfg.rfi_methods`), each method writes a
self-contained product set (`'none'` -> `cfg.out_dir`, `'notch_interp'` ->
a sibling `<out_dir>_notch`); `compute_L1`/`compute_calib` process all
selected methods in one read/FFT pass. Every `cfg` field involved carries a
one-line comment at its assignment in the entry script; the full
explanation (units, provenance, cross-stage consumers, and the hidden
default that applies when a field is left unset) is in
[`docs/config-reference.md`](docs/config-reference.md).

## Viewer

`BrundageSoOp_viewer.m` is an interactive uifigure for inspecting any
product set — cross-correlation, calibration, RFI spectrum, L2 phase,
weather overlay, radar-cal products and forward-model maps (Fresnel
footprint and within-day specular-point track on a geo-registered
satellite basemap — these need only an elevation table, no products), and
on-demand raw-capture views. It is UI-only; all
computation runs through `lib/BrundageSoOp_fun.m`. The viewer itself is
split into 12 files under `viewer/` (shared state object, callbacks,
catalog, data loading, layout, five per-plot-family renderers, and UI
utility helpers).

`L1: Within-run phase scatter` plots each 2-hourly run's circular phase
standard deviation. Runs are identified on the full L1 record. The side-panel
SNR cutoff, the run-relative SNR filter and `Exclude overflow captures` then
drop captures from those runs without splitting any, and runs keeping fewer
than `Min captures/run` are hidden. The points can be colored by run start hour or
by median run SNR. The top-row Snow depth, SWE and temperature boxes, plus the
side-panel `Wind speed` box (`cfg.wx_wind_col`), add stacked weather-station
panels on a linked time axis; they start unticked each time the view is
opened. The top-row `SnowTemp` box adds the Digital Temperature Cable
thermograph as the bottom panel, drawn as the continuous field described under
the candidates view below, with the SNOdar snow surface and the `SnowTemp scale`
colorbar limits. If the range has no renderable profiles, the panel shows the
reason instead. `SnowTemp - SoilMoisture` adds the SoilVUE overlay described
under the candidates view below to that panel, on its own right ruler; it is
enabled only while `SnowTemp` is on and the rod geometry is configured.
The side-panel `Sub leg` row sets the font size and placement of these
lower-panel legends (temperature, soil moisture) apart from the main
`Legend` row; `same as Legend` follows the main placement and `none` hides
them. It is enabled only while the plot has such a legend.
`SnowTemp - Nearest` stays a candidates-view option. `Wet snowfall` and `Cold snowfall` shade the times SWE and snow depth
are both rising (rain absorbed by the pack raises SWE only) with air
temperature within ±1 °C or below −1 °C (the `SNOWFALL_*` constants in
`viewer/SoopViewerState.m`).

The top-row `AboveFreezing` box works on both within-run views. Tick one or both
temperature boxes to choose the sensors. Every panel is then shaded orange over
the times any chosen sensor reads above 0 °C, and the temperature panel keeps its
lines. The side-panel `AboveFreezing - Warm-run rings` box (off by default) also
draws an open black ring around each plotted run whose nearest finite reading
from a chosen sensor, within ±35 min of the run's plotted time, is above 0 °C.
Points keep their hour or SNR colors, and the legend's hour toggle also hides
that hour's rings. Sensor eligibility and the ring match use the full weather
record, so changing the date range never reclassifies a run. While
`AboveFreezing` is checked, `Wet snowfall` and `Cold snowfall` are disabled and
draw nothing. Their ticks are kept and return when it is unchecked. The
threshold and window are the `ABOVE_FREEZING_*` constants in
`viewer/SoopViewerState.m`.

`L1: Reflected/direct power ratio` plots one point per run: the median of the
run's linear capture ratios, shown as `10*log10(median(r))`, as one series per
run-start hour (capture clock). Opening the view selects `Frequency - MUOS
band` and, when its L1 product exists, the `notch` dataset; both can be changed
afterwards. The side-panel `Ratio` dropdown selects:

- `Raw P_R/P_D` — total processed channel power from the L1 `pow_ch1_*` /
  `pow_ch0_*` columns: `r = P_R / P_D`. It includes receiver noise and the
  ratio of the two chains' gains.
- `Gain-corrected` — the raw ratio with the chain gain ratio removed, receiver
  noise kept: `r = (P_R / P_D) * (GPL_De / GPL_Re)`. It needs the run's
  calibration but not the direct-SNR guard.
- `Calibrated S_R/S_D` — receiver noise subtracted and chain gains removed with
  the run's band-matched calibration (Eqs. 31-36 of the processing equations
  applied in the L1 operator's band):
  `r = ((P_R - P_RN) / GPL_Re) / ((P_D - P_DN) / GPL_De)`.
- `All` — the three as stacked panels on one time axis (raw, gain-corrected,
  calibrated).

All ratio panels share one y-axis: its range covers the run medians of all
three ratios at the selected hours, plus their quartiles when `IQR` is on,
whichever mode is shown. Switching modes therefore keeps the scale.

`Separate P_D and P_R panels` replaces the selected ratio's panel with two
stacked panels: its direct term above its reflected term, each the run median
in dB. Raw shows `P_D` and `P_R` in dBFS: 0 dBFS is a full-scale complex tone on the
int16 I/Q samples (`|x|^2 = 32767^2` counts²), with the Hann window's mean
square (3/8) divided out so the level is the unwindowed signal's
(`POWRATIO_FS_COUNTS`, `POWRATIO_WINDOW_MS`). Gain-corrected shows
`P_D / GPL_De` and `P_R / GPL_Re`. Calibrated shows
`S_D = (P_D - P_DN) / GPL_De` and `S_R = (P_R - P_RN) / GPL_Re`. `GPL_*` is
in ADC², so the last two pairs are dimensionless. Both panels use exactly the
captures the ratio would, so their counts and `Min captures/run` match the
ratio panel. A reflected median <= 0 is counted in the panel note, as for the
ratio. The option is disabled while `All` is selected.

Calibration comes from the capture's own run only: the same `session_id` for
run-folder data, the same gap-defined run (gaps > 20 min,
`POWRATIO_CAL_RUN_GAP_MIN`) for legacy flat data, none for an `unknown`
session. Each calibration column is the median over the run's usable pairs
(not overflow-flagged; finite, `GPL_* > 0`, `P_DN > 0`, `P_RN >= 0`). Overflow-flagged pairs
(the calib product's own NL/L `overflow_flag`) are always dropped; the
`Exclude overflow` checkbox acts only on signal captures. A capture
contributes when its direct excess SNR `10*log10((P_D - P_DN)/P_DN)` is at least
the side-panel `Min direct SNR (dB)` spinner (default 0 dB,
`POWRATIO_MIN_DSNR_DB`; enabled for Calibrated and All). On the Brundage
season the direct excess SNR median is about 4.5 dB. Captures below 0 dB
(about 2 %) sit about 4 dB from their run's median ratio, against about 0.4 dB
at 0-3 dB, so 0 dB marks where the ratio stops being stable. Captures whose reflected excess `P_R - P_RN` is
zero or negative are kept, so low reflected SNR does not bias the median up; a
run whose median is <= 0 cannot be drawn in dB and is counted in the panel
note. Gain-corrected and calibrated output need the band-matched calib columns and
`BrundageSoOp_calib_bandmatch.json`. It is unavailable when the L1 product's
operator manifest (`BrundageSoOp_L1_operator.json`, written by compute_L1 or by
`write_l1_operator_manifest` for older products) differs, or when the L1 product
is gated. Without an L1 manifest the operators cannot be compared and it is
drawn as is. The panel notes count, over runs at the ticked `Run hours`, the runs not
drawn because none of their captures has an own-run calibration (with their
capture count) and, on Calibrated, the captures below the direct excess SNR
guard.

The gain ratio `GPL_Re/GPL_De` comes from the NL − L power difference of each
channel. The load alone cannot separate a channel's gain from its receiver
noise. The calibrated ratio is a ratio of receiver-input powers. It still includes
antenna and background noise, such as ground thermal emission seen by the
reflected antenna, so it is not a coherent reflectivity. It assumes the
receiver noise in the Signal state equals that in the load state, scalar chain
gains over the band, and ungated L1.

The side-panel `Run hours` checkboxes choose which collections are plotted:
one per hour of the day (00:00-23:00), each labelled with the number of days
the loaded L1 product has a run starting at that hour (so unusual collection
times stand out) and greyed out when it has none, with `All`, `None` and
`On-schedule`, which ticks only the hours with runs on at least half as many
days as the busiest hour (`POWRATIO_ON_SCHEDULE_FRAC`).
Clicking a legend entry temporarily hides or shows that hour on every ratio panel. Phase domain `Frequency - MUOS band`
selects the MUOS sub-channel powers and calibration; every other choice uses
the full band. The view shares the within-run filters, `Min captures/run`
(counting each panel's own valid captures), weather panels and snowfall
shading. The side-panel `IQR per run` box adds error bars from the 25th to
the 75th percentile of the linear capture ratios, shown in dB. They show the
within-run spread, not the uncertainty of the median. A lower quartile <= 0 is
drawn to the axis floor and marked with a downward triangle.

On the wrapped and unwrapped `L2: Candidates` plots, `AboveFreezing` can be
combined with the side-panel `AboveFreezing - Nearest` option after enabling
`Daily capture nearest`. With one or both temperature series selected, this
mode draws thick orange rules only at kept daily run midpoints where a selected
series' nearest finite observation (each series matched on its own) is strictly
above 0 °C and no more than 35 minutes away.

`Daily capture nearest` (whole candidates family) plots each day as the
circular median phase of the collection run nearest the target time. The median
is the direction that minimizes the summed arc distance, and the point sits at
the run's time midpoint. Only contributing captures count: those that pass the
SNR cutoff, the run-relative SNR filter and the overflow exclusion, and that
have a displayable phase (chain-cal is applied per capture first). The filters
therefore thin a run rather than drop the day. Runs with fewer contributors
than `Min captures/run` cannot serve, so the day falls to another run within
±1 h or is dropped. The Nearest overlays match at the run midpoint. The
run-relative SNR filter (`Drop > X dB below median|max`, default 5 dB against
the run median) removes captures more than X dB below their run's median or max
SNR, on the candidates family and the within-run scatter. Its reference uses
the run's captures after the overflow exclusion and before the SNR cutoff.

`SnowTemp` adds a linked lower Digital Temperature Cable thermograph to those
four Candidates plots. It colors the snowpack beneath the SNOdar snow surface
by DTC temperature and leaves air above the surface blank. The sensor above
the surface brackets the interpolation, so the colored field reaches the
surface line rather than stopping at the topmost buried sensor. Sensors below
ground are plotted at negative heights with a ground reference line at 0 cm,
so the soil profile appears beneath the pack (`wx_dtc_bottom_height_cm`).

The side-panel `SnowTemp - Nearest` option, enabled only while both `Daily
capture nearest` and `SnowTemp` are on, replaces that continuous field with one
band per kept capture — drawn at the capture time and colored from its nearest
DTC profile within ±35 min, matched against the full weather record and only
among profiles the thermograph can draw. The snow-depth and ground lines stay
continuous, and the height axis keeps the displayed range's depth extent.

The side-panel `SnowTemp scale` spinners set the thermograph colorbar's lower
and upper bounds in °C (default −12 to 1, spinner travel −40 to 20). They are
enabled whenever `SnowTemp` is on and apply to both the continuous field and
the `SnowTemp - Nearest` bands. The pair is held ordered automatically: moving
one past the other pushes its partner rather than accepting an inverted range.

Note that the DTC colormap is a sequential blue → cyan → pale-yellow → red ramp
with **no built-in anchor at 0 °C** — the default top of 1 °C is what places
melting-point snow at the red end. Raising the top moves 0 °C down the ramp, so
that visual cue weakens; widen the top deliberately, not by habit.

The side-panel `SnowTemp - SoilMoisture` option, enabled only while `SnowTemp`
is on and the site configures SoilVUE rod geometry (`wx_soil_vwc_cols`,
`wx_soil_rod_cm`, `wx_soil_surface_rod_cm`), overlays volumetric water content
in m³/m³ on the thermograph axes with its own brown right ruler — one line per
configured rod position, shaded light-to-dark and styled solid/dashed/dotted
with increasing depth so the traces stay separable in grayscale print. Legend
labels are depth **below ground** (rod position minus the surface offset), not
the rod positions the logger headers name, and carry a `~` because the surface
position is surveyed only approximately. The rod list must be strictly
increasing and sit entirely below a configured surface position; anything else
disables the overlay rather than risk mislabelling depths. The scale is pinned at 0 because rod
segments standing in air or snow fall below the sensor's calibrated
permittivity range and return exactly 0 m³/m³ — a valid reading, not a gap —
which is why only the buried rod positions are worth configuring.

## Testing

MATLAB unit tests live in `tests/` (`*_test.m`). `run_soop_tests` runs them in
one MATLAB session, sets up the path itself, and errors (non-zero exit under
`matlab -batch`) if any test fails. From the `Processing/` folder:

```matlab
addpath('tests');
run_soop_tests                                    % tests affected by uncommitted changes
run_soop_tests('changed', 'DryRun', true)         % print the selection only
run_soop_tests('changed', 'Base', 'origin/main')  % changes relative to another revision
run_soop_tests('full')                            % everything
run_soop_tests({'gating_test', 'viewer_unwrap_test'})   % named suites
```

`'changed'` compares the working tree (staged and unstaged edits plus untracked
files) directly with `Base` (default `HEAD`) and selects suites by text
reference: a changed source file selects the suites that name it or any source
file that uses it; edits inside a viewer/library helper function select only the
suites reaching that function; edits reaching the viewer layout or callbacks
select every viewer suite; render files are also matched by the view names they
draw; a data/config file selects the suites that name the file; comment-only
and Markdown edits select nothing; a path-setup change, or a used source file
with no test reach, selects the full set. The printed log shows the rule behind
each selection. Run `run_soop_tests('full')` before publishing.

`rfi_excise_test.m` is a plain function returning a PASS/FAIL logical rather
than a `functiontests` file, so `runtests('tests')` skips it; `run_soop_tests`
calls it and checks the result. All pipeline code is additionally kept
`checkcode`-clean.

## Further reading

- [`docs/config-reference.md`](docs/config-reference.md) — every `cfg`
  field, its units, consumers, and hidden defaults
- Each `stages/*.m` and `viewer/*.m` file header documents that module's
  inputs, outputs, and contract
