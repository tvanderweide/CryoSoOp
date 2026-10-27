classdef SoopViewerState < handle
% Shared mutable state for BrundageSoOp_viewer modules and callbacks.
% All viewer modules receive this handle object as their first argument.

    properties (Constant)
        % Sentinel ItemsData values for synthetic Dataset entries that do not
        % represent product directories.
        COMPARE_DATASET  = '__compare_base_notch__';
        CHAINCAL_DATASET = '__notch_chaincal__';

        % Daily AboveFreezing-nearest matching and display defaults.
        % LINE_WIDTH is the spinner's initial value in points, sized so
        % consecutive warm days abut with
        % no gap: a full season across the default 1500 px window leaves
        % roughly 4-5 points per day. Rules share one color, so the slight
        % overlap at narrower spans is invisible; widen this if a hairline
        % shows on a wider window; users can adjust it per viewer session.
        ABOVE_FREEZING_THRESHOLD_C = 0;
        ABOVE_FREEZING_NEAREST_WINDOW_MIN = 35;
        ABOVE_FREEZING_NEAREST_LINE_WIDTH = 6;
        % Within-run views: warm-run ring MarkerSize (pt) at Pt x1; scales
        % with Pt x like the run points it encircles.
        WARM_RING_MARKER_SIZE = 8;
        % Subplot legends: Tag that marks them (U.mark_sublegend) and the Sub leg
        % font-size default (pt), equal to the main Legend default.
        SUBLEGEND_TAG = 'soop_sublegend';
        SUBLEGEND_FONT_PT = 22;
        % SnowTemp - Nearest: match tolerance for pairing a kept capture with a
        % DTC profile, sized for the station's 15-minute logging cadence. Held
        % separately from the AboveFreezing window so the two features stay
        % independent. Band width is in PIXELS (not points) so it needs no DPI
        % conversion and stays meaningful in headless renders.
        SNOWTEMP_NEAREST_WINDOW_MIN = 35;
        SNOWTEMP_NEAREST_BAND_PX = 8;
        % SnowTemp thermograph color limits in DEGREES C, [low high], used as
        % the spinner defaults and as the fallback whenever the pair is
        % invalid. The top sits just above 0 C so isothermal, melting-point
        % snow lands at the colormap's red end: dtc_colormap() is a sequential
        % blue -> cyan -> pale-yellow -> red ramp with no built-in anchor at
        % 0 C, so that reading is a property of THESE limits, not of the
        % colormap. Widening the top pushes 0 C down the ramp and weakens the
        % cue.
        DTC_CLIM_DEFAULT_C = [-12 1];
        % Spinner travel, wide enough for any seasonal snowpack while keeping
        % the pair physically meaningful.
        DTC_CLIM_RANGE_C = [-40 20];
        % Within-run scatter snowfall shading. A 15-min weather sample is
        % "snowing" when SWE gains >= SNOWFALL_SWE_MIN_MM (mm w.e.) AND SNOdar
        % depth gains >= SNOWFALL_DEPTH_MIN_M (m) across the centered window
        % SNOWFALL_WINDOW_H (h). It is "wet" snowfall when |AirTC| <=
        % SNOWFALL_WET_ABS_C (deg C) and "cold" snowfall when AirTC <
        % -SNOWFALL_WET_ABS_C; warmer accumulation is left unshaded.
        SNOWFALL_WINDOW_H    = 2;
        SNOWFALL_SWE_MIN_MM  = 2;
        SNOWFALL_DEPTH_MIN_M = 0.02;
        SNOWFALL_WET_ABS_C   = 1.0;
        % Within-run scatter: default minimum captures a run must keep (after
        % the SNR cutoff / overflow exclusion) to plot a circular std.
        WRSCATTER_MIN_CAPTURES = 10;
        % Within-run scatter: Pt x value applied when the view is opened.
        WRSCATTER_PT_SCALE = 3;
        % Power-ratio view: run-start hours (capture clock) offered as
        % hour-selection checkboxes, one per hour of the day.
        POWRATIO_HOURS = 0:23;
        % Power-ratio view: side-panel height (px) of the ratio-mode +
        % hour-selection block (5 lines of 22 px, the 8-line hour grid of
        % 190 px, 2 px spacing); 0 on every other view.
        POWRATIO_HRSEL_PX = 310;
        % Power-ratio view, On-schedule button: an hour is on schedule when it
        % has runs on at least this fraction of the busiest hour's days.
        POWRATIO_ON_SCHEDULE_FRAC = 0.5;
        % Power-ratio view, separate Raw P_D / P_R panels in dBFS: 0 dBFS is a
        % full-scale complex tone on the int16 I/Q samples (|x|^2 = 32767^2
        % counts^2), and the L1 powers are divided by the Hann window's mean
        % square (3/8, compute_L1's window) so the level is the unwindowed
        % signal's.
        POWRATIO_FS_COUNTS = 32767;
        POWRATIO_WINDOW_MS = 3/8;
        % Power-ratio view, calibrated S_R/S_D: default of the side-panel
        % minimum direct-channel excess SNR 10*log10((P_D - P_DN)/P_DN) (dB) a
        % capture needs. 0 dB keeps captures whose direct excess is at least
        % the receiver noise. On the Brundage season the median is ~4.5 dB;
        % captures below 0 dB sit ~4 dB from their run's median ratio, those
        % at 0-3 dB within ~0.4 dB.
        POWRATIO_MIN_DSNR_DB = 0;
        % Power-ratio view: gap (min) splitting legacy-flat captures and
        % calibration pairs into runs for the calibration join (compute_calib
        % pairs NL/L with the same 20 min rule).
        POWRATIO_CAL_RUN_GAP_MIN = 20;
        % Run-relative SNR rejection: default drop (dB below the run's
        % median/max SNR). 5 dB below the median removes ~6 % of captures on
        % the Brundage notch product; the same drop below the max removes ~17 %.
        SNRREL_DROP_DB = 5;
    end

    properties
        % ---- cfg + derived constants ----
        cfg                 % MUTABLE cfg copy (Dataset dropdown rewrites cfg.out_dir)
        npts
        n_want
        calib_N_looks
        base_out_dir
        notch_out_dir
        rfi_dir

        % ---- libraries ----
        M                   % BrundageSoOp_fun() handle struct
        Erfi                % rfi_excise() handle struct

        % ---- catalog ----
        PLOT_INFO
        CAP_PATTERNS

        % base_name -> containing folder map for raw captures (containers.Map,
        % char keys). Under the cryosoop layout captures live in per-run
        % subfolders <data_root>/<YYYYMMDD>/<HHMMSS>/; the recursive discovery
        % records each capture's actual folder here so rr_load_capture reads
        % from the right place. Flat-layout captures map base -> data_dir.
        cap_folders

        % ---- module handle structs ----
        CB
        U
        D

        % ---- data tables + caches ----
        L1
        CAL
        L2
        SIG0
        CAND
        WX
        OVF
        OVF_ok = false      % true when an overflow list file was found (gates cb_ovf)
        OVF_src = ""        % resolved overflow-list path ("" when none found)
        cache
        calib_base_cache
        calib_notch_cache

        % ---- RFI-explorer export state ----
        rfi_bands
        rfi_src
        rfi_chan

        % ---- render state ----
        busy
        pending
        last_n
        ov_title
        ov_xlabel
        ov_ylabel
        ov_plot_kind

        % ---- outer grid layout (row 3 toggled by render_now) ----
        gl

        % ---- UI widget handles ----
        fig
        dd_plot
        dd_agg
        dp1
        dp2
        cb_depth
        cb_swe
        cb_airtc
        cb_tempc
        cb_abvfrz
        cb_snowtemp
        dd_method
        dd_domain
        dd_ctype
        dd_cap
        btn_prev
        btn_next
        lbl_cap
        rfi_row
        rfi_dataset
        rfi_excess
        rfi_sk
        rfi_gap
        rfi_gap_ef
        rfi_usesk
        btn_rfi_export
        lbl_rfi
        panel
        ef_title
        ef_xlabel
        ef_ylabel
        sp_fs_title
        sp_fs_label
        sp_fs_legend
        sp_fs_tick
        dd_legend
        sp_fs_sublegend
        dd_sublegend
        sublegend_row
        sw_units
        units_row
        sw_gain
        gain_row
        sw_snr
        snr_row
        sw_ampscale
        ampscale_row
        sw_phaseoff
        phaseoff_row
        sw_detrend
        detrend_row
        cb_tod
        ef_tod
        tod_row
        cb_abvfrz_nearest
        abvfrz_nearest_row
        sp_abvfrz_nearest_linew
        abvfrz_nearest_width_row
        cb_snowtemp_nearest
        snowtemp_nearest_row
        cb_soilvwc
        soilvwc_row
        sp_dtc_lo
        sp_dtc_hi
        dtc_clim_row
        cb_phline
        phline_row
        sp_snrcut
        snrcut_row
        cb_snrrel
        sp_snrrel_db
        dd_snrrel_ref
        snrrel_row
        sp_minrun
        minrun_row
        cb_wetsnow
        cb_coldsnow
        snowfall_row
        cb_warmring
        warmring_row
        cb_wind
        cb_runsd
        wind_row
        dd_prmode
        cb_prsplit
        sp_dsnr
        cb_hrsel
        btn_hrsel_all
        btn_hrsel_none
        btn_hrsel_sched
        hrsel_row
        cb_ovf
        ovf_row
        cb_theory
        dd_thanchor
        theory_row
        ef_fringe
        fringe_row
        cb_hourcolor
        hour_row
        cb_snrcolor
        snrcolor_row
        sp_linew
        sp_ptsz
        style_row
        cb_geom_r2
        cb_geom_r1
        cb_geom_aeff
        dd_geom_h
        geom_row
        dd_map_sat
        dd_map_h
        dp_map
        map_row
        lbl_settings
        lbl_expl
        lbl_math
        src_box
    end
end
