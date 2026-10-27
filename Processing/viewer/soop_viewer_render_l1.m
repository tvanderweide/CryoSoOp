function soop_viewer_render_l1(V, kind)
% L1 CSV plot family + 'Data availability' + the 'Lag:' peak-lag diagnostic.
% One public entry; render_now routes both 'Lag:*' and 'L1:*'/'Data' here.
    if startsWith(kind, 'Lag:')
        render_lag(V, kind);
    else
        render_l1(V, kind);
    end
end


function render_lag(V, ~)
    S = V;
    cfg = V.cfg;
    show_msg = @(varargin) V.U.show_msg(V, varargin{:});
    range_bounds = @(varargin) V.U.range_bounds(V, varargin{:});
    tcol = V.U.tcol;
    dataset_label = @(varargin) V.U.dataset_label(V, varargin{:});
    % Measured peak-lag index over time: Signal (meas_peak_lag, L1 CSV) plus
    % the NL / L calibration captures (nl_peak_lag / l_peak_lag, calib CSV)
    % for the active Dataset. Diagnostic only — the observable is the phase
    % at the fixed cfg.peak_lag, not this argmax.
    [t0, t1] = range_bounds();
    has_sig = ~isempty(S.L1)  && ismember('meas_peak_lag', S.L1.Properties.VariableNames);
    has_cal = ~isempty(S.CAL) && ismember('nl_peak_lag',  S.CAL.Properties.VariableNames);
    if ~has_sig && ~has_cal
        show_msg(['No measured peak-lag columns in this dataset (' ...
                  char(dataset_label()) '). Re-run compute_L1 (adds ' ...
                  'meas_peak_lag) and compute_calib (adds nl_peak_lag / ' ...
                  'l_peak_lag), then Reload.']);
        return;
    end

    % Collect the series present: {label, t, lag}.
    ser = cell(0, 3);
    if has_sig
        Ts = S.L1(tcol(S.L1) >= t0 & tcol(S.L1) < t1, :);
        ser(end+1, :) = {'Signal', tcol(Ts), Ts.meas_peak_lag};
    end
    if has_cal
        Tc = S.CAL(tcol(S.CAL) >= t0 & tcol(S.CAL) < t1, :);
        ser(end+1, :) = {'NL', tcol(Tc), Tc.nl_peak_lag};
        ser(end+1, :) = {'L',  tcol(Tc), Tc.l_peak_lag};
    end

    tl = tiledlayout(S.panel, 1, 1);
    ax = nexttile(tl);
    hold(ax, 'on');
    cmap = lines(7);
    leg  = strings(1, size(ser, 1));
    ally = [];
    ntot = 0;
    stat_lines = strings(0, 1);
    for i = 1:size(ser, 1)
        nm = ser{i, 1};  ti = ser{i, 2};  yi = double(ser{i, 3});
        ok = ~isnan(yi);  ti = ti(ok);  yi = yi(ok);
        plot(ax, ti, yi, '.', 'Color', cmap(i, :), 'MarkerSize', 9);
        n = numel(yi);  ntot = ntot + n;
        ally = [ally; yi]; %#ok<AGROW>
        if n > 0
            leg(i) = sprintf('%s (n=%d, %.0f%% @0)', nm, n, 100*mean(yi == 0));
            u  = unique(yi);
            cc = arrayfun(@(v) sum(yi == v), u);
            pr = arrayfun(@(v, c) sprintf('%+d:%d', v, c), u, cc, 'UniformOutput', false);
            stat_lines(end+1) = string(nm) + " — " + strjoin(string(pr), "  "); %#ok<AGROW>
        else
            leg(i) = sprintf('%s (no rows)', nm);
        end
    end
    S.last_n = ntot;

    grid(ax, 'on');
    ylabel(ax, 'Measured peak-lag (samples)');
    xlabel(ax, 'Capture time');
    if ~isempty(ally)
        lo = min(ally) - 1;  hi = max(ally) + 1;
        ylim(ax, [lo hi]);  yticks(ax, floor(lo):ceil(hi));
    end
    title(ax, "Measured cross-correlation peak-lag index — " + dataset_label());
    subtitle(ax, "Diagnostic only; observable phase read at fixed peak\_lag = " + ...
             sprintf('%.3f', cfg.peak_lag));
    legend(ax, leg, 'Location', 'best');

    % Per-series integer-lag counts, top-left corner of the axes.
    if ~isempty(stat_lines)
        text(ax, 0.01, 0.99, "Counts by lag:" + newline + strjoin(stat_lines, newline), ...
             'Units', 'normalized', 'VerticalAlignment', 'top', ...
             'HorizontalAlignment', 'left', 'FontName', 'monospaced', ...
             'FontSize', 9, 'BackgroundColor', [1 1 1], 'Interpreter', 'none');
    end
end


function render_l1(V, kind)
    S = V;
    cfg = V.cfg;
    M = V.M;
    show_msg = @(varargin) V.U.show_msg(V, varargin{:});
    range_bounds = @(varargin) V.U.range_bounds(V, varargin{:});
    tcol = V.U.tcol;
    plot_domain_series = @(varargin) V.U.plot_domain_series(V, varargin{:});
    domain_suffix = @(varargin) V.U.domain_suffix(V, varargin{:});
    plot_series = @(varargin) V.U.plot_series(V, varargin{:});
    domain_cols = @(varargin) V.U.domain_cols(V, varargin{:});
    domain_color = V.U.domain_color;
    if isempty(S.L1)
        show_msg(sprintf('No L1 CSV found in %s', cfg.out_dir));
        return;
    end
    [t0, t1] = range_bounds();
    T = S.L1(tcol(S.L1) >= t0 & tcol(S.L1) < t1, :);
    if isempty(T)
        show_msg('No L1 rows in the selected date range.');
        return;
    end
    S.last_n = height(T);
    if V.U.is_wr_kind(kind)
        render_wrscatter(V, kind, t0, t1);
        return;
    end
    t   = tcol(T);
    agg = S.dd_agg.Value;
    tl  = tiledlayout(S.panel, 1, 1);
    ax  = nexttile(tl);

    switch kind
        case 'L1: Phase time series'
            plot_domain_series(ax, t, T, 'peak_phase_deg', 'peak_phase_deg_fd', ...
                               'peak_phase_deg_fd_muos', agg, 'phase');
            ylabel(ax, 'Phase (deg)');  ylim(ax, [-180 180]);  yticks(ax, -180:90:180);
            title(ax, ['Cross-correlation phase at peak\_lag (the snow observable, wrapped)' ...
                       domain_suffix()]);
        case 'L1: SNR time series'
            plot_series(ax, t, T.snr_db, agg, 'db');
            ylabel(ax, 'SNR (dB)');  title(ax, 'Peak SNR');
        case 'L1: Amplitude time series'
            plot_domain_series(ax, t, T, 'peak_amplitude', 'peak_amplitude_fd', ...
                               'peak_amplitude_fd_muos', agg, 'lin');
            ylabel(ax, 'Amplitude (ADC units)');
            title(ax, ['Coherent reflection amplitude' domain_suffix()]);
        case 'L1: Noise floor time series'
            plot_series(ax, t, T.noise_floor, agg, 'lin');
            ylabel(ax, 'Noise floor (ADC units)');  title(ax, 'Correlation noise floor');
        case 'L1: SNR histogram'
            histogram(ax, T.snr_db, 60);
            xlabel(ax, 'SNR (dB)');  ylabel(ax, 'Count');
            title(ax, sprintf('SNR distribution, %d captures in range', height(T)));
        case 'L1: Phase vs SNR scatter'
            [cols, labs] = domain_cols(T, 'peak_phase_deg', 'peak_phase_deg_fd', ...
                                       'peak_phase_deg_fd_muos');
            hold(ax, 'on');
            hh = gobjects(numel(cols), 1);
            for ii = 1:numel(cols)
                hh(ii) = scatter(ax, T.snr_db, T.(cols{ii}), 6, 'filled', ...
                    'MarkerFaceAlpha', 0.25, 'MarkerFaceColor', domain_color(labs{ii}));
            end
            hold(ax, 'off');
            if numel(cols) > 1, legend(hh, labs, 'Location', 'best'); end
            xlabel(ax, 'SNR (dB)');  ylabel(ax, 'Phase (deg)');
            ylim(ax, [-180 180]);  yticks(ax, -180:90:180);
            title(ax, ['Phase vs SNR — does low SNR mean phase scatter?' domain_suffix()]);
        case 'L1: Diurnal phase pattern'
            hr = hour(t);
            % When Detrend is ticked, subtract each day's circular mean from its
            % captures before binning, so the seasonal wander S(day) (common to
            % all hours within a day) is removed and only the diurnal residual
            % remains. This is the clean test for a real (vs. coverage-aliased)
            % hour-of-day signal.
            detrend_on = S.sw_detrend.Value;
            if detrend_on, day_grp = findgroups(dateshift(t, 'start', 'day')); end
            [cols, labs] = domain_cols(T, 'peak_phase_deg', 'peak_phase_deg_fd', ...
                                       'peak_phase_deg_fd_muos');
            hold(ax, 'on');
            hh = gobjects(numel(cols), 1);
            for ii = 1:numel(cols)
                yc = T.(cols{ii});
                if detrend_on
                    mu_day = splitapply(@(x) M.first_out(M.circ_stats, x), yc, day_grp);
                    % Wrapped residual (deg): complex round-trip keeps it in ±180.
                    yc = rad2deg(angle(exp(1i * deg2rad(yc - mu_day(day_grp)))));
                end
                [mu, sd] = deal(nan(24, 1));
                for h = 0:23
                    x = yc(hr == h);
                    if ~isempty(x), [mu(h+1), sd(h+1)] = M.circ_stats(x); end
                end
                hh(ii) = errorbar(ax, 0:23, mu, sd, 'o-', 'Color', domain_color(labs{ii}));
            end
            hold(ax, 'off');
            if numel(cols) > 1, legend(hh, labs, 'Location', 'best'); end
            xlabel(ax, 'Hour of day (capture timestamp — Pi clock timezone)');
            xlim(ax, [-0.5 23.5]);
            if detrend_on
                ylabel(ax, 'Residual phase \pm circ. std (deg), daily mean removed');
                title(ax, ['Diurnal phase RESIDUAL (daily circ. mean removed)' domain_suffix()]);
            else
                ylabel(ax, 'Circular mean phase \pm circ. std (deg)');
                title(ax, ['Diurnal phase pattern (melt-freeze cycling)' domain_suffix()]);
            end
        case 'L1: Peak-bin vs elevation (QA)'
            if isempty(S.L2)
                show_msg('Needs BrundageSoOp_L2.csv (run compute_L2) for elevation.');
                return;
            end
            if ~all(ismember({'base_name', 'meas_peak_lag'}, ...
                    T.Properties.VariableNames))
                show_msg(['Peak-bin vs elevation needs base_name + ' ...
                          'meas_peak_lag in L1 — re-run compute_L1.']);
                return;
            end
            % Filter BOTH tables to the date range BEFORE join, then
            % inner-join on base_name. Only captures in both L1 and L2 appear.
            L2r = S.L2(tcol(S.L2) >= t0 & tcol(S.L2) < t1, :);
            if isempty(L2r) || ~all(ismember({'base_name', 'theta_deg'}, ...
                    L2r.Properties.VariableNames))
                show_msg(['Peak-bin vs elevation needs base_name + theta_deg ' ...
                          'in L2 (in range) — re-run compute_L2.']);
                return;
            end
            J = innerjoin(T(:, {'base_name', 'meas_peak_lag'}), ...
                          L2r(:, {'base_name', 'theta_deg'}), 'Keys', 'base_name');
            th = J.theta_deg;  pl = J.meas_peak_lag;
            fin = isfinite(th) & isfinite(pl);
            th = th(fin);  pl = pl(fin);
            if isempty(th)
                show_msg('No captures present in both L1 and L2 (in range).');
                return;
            end
            hold(ax, 'on');
            hs = scatter(ax, th, pl, 10, 'filled', 'MarkerFaceAlpha', 0.25);
            lh = hs;  ls = {'per capture'};
            if max(th) > min(th)            % binned median (gross trend QA)
                edges = linspace(min(th), max(th), 13);
                bc    = 0.5 * (edges(1:end-1) + edges(2:end));
                bidx  = discretize(th, edges);
                bmed  = nan(numel(bc), 1);
                for b = 1:numel(bc)
                    bmed(b) = median(pl(bidx == b), 'omitnan');
                end
                hb = plot(ax, bc, bmed, 'o-', 'Color', [0.85 0.1 0.1], ...
                          'LineWidth', 1.2, 'MarkerFaceColor', [0.85 0.1 0.1]);
                lh(end+1) = hb;  ls{end+1} = 'binned median';
            end
            yline(ax, cfg.peak_lag, '--', sprintf(['fixed fractional ' ...
                'extraction lag (%.3f; sub-sample, not comparable to ' ...
                'integer bins)'], cfg.peak_lag), 'Color', [0.3 0.3 0.3], ...
                'LabelHorizontalAlignment', 'left');
            hold(ax, 'off');
            legend(lh, ls, 'Location', 'best');
            xlabel(ax, 'Satellite elevation \theta (deg)');
            ylabel(ax, 'Measured peak-lag bin (integer argmax, samples)');
            title(ax, sprintf(['Peak-bin vs elevation QA (n=%d; integer ' ...
                'argmax — gross check, not sub-sample drift)'], numel(th)));
        case 'Data availability'
            day_key = dateshift(t, 'start', 'day');
            is_ovf  = ismember(T.base_name, S.OVF);
            [gd, days_u] = findgroups(day_key);
            n_clean = splitapply(@(x) sum(~x), is_ovf, gd);
            n_ovf   = splitapply(@(x) sum(x),  is_ovf, gd);
            hb = bar(ax, days_u, [n_clean, n_ovf], 1, 'stacked');
            hb(1).FaceColor = [0.000 0.447 0.741];   % clean
            hb(2).FaceColor = [0.850 0.100 0.100];   % overflow-flagged
            yline(ax, 180, '--', 'expected (12 runs x 15)');
            legend(ax, {'clean', 'overflow-flagged'}, 'Location', 'best');
            ylabel(ax, 'Captures per day');
            if isempty(S.OVF)
                title(ax, 'Data availability (no overflow_timestamps.txt found)');
            else
                title(ax, sprintf('Data availability — %d overflow-flagged in range', ...
                      sum(is_ovf)));
            end
    end
    grid(ax, 'on');
end


function render_wrscatter(V, kind, t0, t1)
% Within-run views, one point per 2-hourly run. 'L1: Within-run phase
% scatter' plots the circular std (deg) of each run's captures at the first
% kept capture; 'L1: Reflected/direct power ratio' plots each run's median
% channel-power ratio (linear median and IQR shown in dB; reflected = ch1,
% direct = ch0) at the full-record run start, one series per run-start hour:
% raw total power P_R/P_D, gain-corrected P_R/P_D (chain gain ratio removed),
% calibrated S_R/S_D (receiver noise subtracted and gains corrected), each
% with the run's band-matched calibration, or all three stacked; a single
% mode can instead show its direct and reflected terms as two panels over
% the same captures. Runs are identified
% on the full L1 table (S.L1); the filters (overflow exclusion, run-relative
% SNR, SNR cutoff) then drop captures from them without splitting a run, the
% [t0,t1) captures are kept, and runs keeping fewer than the minimum captures
% are hidden. Optional stacked weather panels (depth / SWE, temperatures,
% wind, the DTC snow-temperature thermograph with an optional SoilVUE
% moisture overlay) share the linked time axis,
% and wet / cold snowfall spans or, taking
% priority, AboveFreezing spans of the ticked temperature sensors shade
% every panel; AboveFreezing can also ring each plotted run whose nearest
% finite reading is above freezing (points keep their colors).
    S = V;
    M = V.M;
    tcol = V.U.tcol;
    show_msg = @(varargin) V.U.show_msg(V, varargin{:});
    domain_suffix = @(varargin) V.U.domain_suffix(V, varargin{:});
    domain_cols = @(varargin) V.U.domain_cols(V, varargin{:});
    domain_color = V.U.domain_color;
    C = SoopViewerState;
    is_pr = strcmp(kind, 'L1: Reflected/direct power ratio');

    %% Capture filters (overflow exclusion, run-relative SNR, SNR cutoff)
    % Run ids come from the FULL L1 table and are carried through row masks
    % applied in pipeline order, then the date range (T is its in-range
    % subset), so removing a capture never splits or renumbers a run. The
    % run-relative reference — the run's median or max SNR over its
    % post-overflow rows, before the absolute cutoff — spans whole runs; the
    % per-run statistics below use only the in-range captures that pass. A
    % checked-but-disabled relative box (no usable snr_db) is inert.
    L   = S.L1;
    if is_pr
        [pc0, pc1, band_lab, bsfx] = pr_band_cols(V.U.domain_mode(V));
        if ~all(ismember({pc0, pc1}, L.Properties.VariableNames))
            show_msg(sprintf(['The L1 product lacks %s / %s. Re-run ' ...
                'compute_L1 to add the channel-power columns, then Reload.'], ...
                pc0, pc1));
            return;
        end
        prmode    = char(S.dd_prmode.Value);
        want_raw  = any(strcmp(prmode, {'raw', 'all'}));
        want_gain = any(strcmp(prmode, {'gain', 'all'}));
        want_cal  = any(strcmp(prmode, {'cal', 'all'}));
        % Separate P_D / P_R panels: one mode at a time (render_now disables
        % the box under 'All').
        split = logical(S.cb_prsplit.Value) && ~strcmp(prmode, 'all');
    end
    grp_all = M.run_groups(tcol(L));
    inr = tcol(L) >= t0 & tcol(L) < t1;
    keep = true(height(L), 1);
    if S.cb_ovf.Value && V.U.ovf_usable(L, S.OVF_ok)
        keep = ~V.U.ovf_mask(L, S.OVF);
    end
    rel_on = false;
    if S.cb_snrrel.Value && V.U.snrcut_usable(L)
        [kr, rel_on] = V.U.snrrel_keep(L.snr_db(keep), grp_all(keep), ...
            S.sp_snrrel_db.Value, char(S.dd_snrrel_ref.Value));
        if rel_on, keep(keep) = kr; end
    end
    snr_cut = S.sp_snrcut.Value;
    [~, snr_ok, k_snr] = V.U.snrcut_apply(L, snr_cut);
    sel = inr & keep & k_snr;
    T = L(sel, :);
    if isempty(T)
        if rel_on
            show_msg(['No captures in the selected range pass the SNR / ' ...
                      'run-relative SNR / overflow filters.']);
        else
            show_msg('No captures in the selected range pass the SNR / overflow filters.');
        end
        return;
    end

    %% Runs and per-run statistics
    % Carried full-table run ids, compacted to 1..n in chronological order
    % for splitapply.
    t = tcol(T);
    [run_ids, ~, grp] = unique(grp_all(sel));
    if is_pr
        % Ratio statistics use only each panel's valid contributors, which
        % also set that panel's per-run capture count, so raw, gain-corrected
        % and calibrated pass or fail independently. The run start and its hour come from
        % the full L1 record, so a filter or the range edge never moves a run
        % to another hour series.
        % With split, each mode gives a direct then a reflected panel over
        % the ratio's own valid captures (same contributors and counts).
        % Ratio panels share one y-axis across Raw, Gain-corrected and
        % Calibrated, so all three ratios are built whichever mode is shown
        % (PR_all) and the range taken from every one of them.
        share_y = ~split;
        mk_raw  = want_raw  || share_y;
        mk_gain = want_gain || share_y;
        mk_cal  = want_cal  || share_y;
        ng = numel(run_ids);
        minrun = S.sp_minrun.Value;
        PR = struct('name', {}, 'P', {}, 'keep', {}, 'msg', {}, 'note', {});
        if mk_raw
            [r, ok, p0v, p1v] = pr_raw_ratios(T.(pc0), T.(pc1));
            % Split panels show the channel powers in dBFS (ratios unaffected).
            p_fs = C.POWRATIO_WINDOW_MS * C.POWRATIO_FS_COUNTS^2;   % ADC counts^2
            p0v = p0v / p_fs;  p1v = p1v / p_fs;
            PR = pr_add(PR, 'raw', {r, p0v, p1v}, ok, grp, ng, minrun, split, ...
                sprintf(['No usable %s channel powers (finite, positive %s and %s) ' ...
                         'in the captures passing the filters.'], band_lab, pc0, pc1), {}, ...
                ['usable ' band_lab ' channel powers']);
        end
        if mk_gain || mk_cal
            Q = pr_cal_ratios(V, L, sel, pc0, pc1, bsfx, band_lab, S.sp_dsnr.Value);
        end
        if mk_gain
            if isempty(Q.msg)
                PR = pr_add(PR, 'gain', {Q.rg, Q.gd, Q.gr}, Q.okg, grp, ng, minrun, split, ...
                    sprintf(['No captures with usable %s channel powers ' ...
                    'and a usable calibration from their own run.'], band_lab), {}, ...
                    ['usable ' band_lab ' gain-corrected ratios']);
            else
                PR = pr_add(PR, 'gain', {}, [], grp, ng, minrun, split, ...
                    strrep(Q.msg, 'Calibrated:', 'Gain-corrected:'), {}, '');
            end
        end
        if mk_cal
            if isempty(Q.msg)
                PR = pr_add(PR, 'cal', {Q.r, Q.sd, Q.sr}, Q.ok, grp, ng, minrun, split, ...
                    sprintf(['No captures with a usable %s calibration from their own ' ...
                             'run and direct excess SNR >= %g dB.'], band_lab, ...
                             S.sp_dsnr.Value), {}, ...
                    ['usable ' band_lab ' calibrated ratios']);
            else
                PR = pr_add(PR, 'cal', {}, [], grp, ng, minrun, split, Q.msg, {}, '');
            end
        end
        PR_all = PR;
        if share_y
            shown = {'raw', 'gain', 'cal'};
            PR = PR(ismember({PR.name}, shown([want_raw want_gain want_cal])));
        end
        if all(~cellfun(@isempty, {PR.msg}))
            show_msg(strjoin({PR.msg}, newline));
            return;
        end
        keep = false(ng, 1);
        for ip = 1:numel(PR), keep = keep | PR(ip).keep; end
        [ua, ~, ga] = unique(grp_all);
        ts_all = splitapply(@min, tcol(L), ga);
        [~, loc] = ismember(run_ids, ua);
        t_run = ts_all(loc);
    else
        t_run = splitapply(@min, t, grp);
        n_run = splitapply(@numel, t, grp);
        keep = n_run >= S.sp_minrun.Value;
        if ~any(keep)
            show_msg(sprintf('No run keeps >= %d captures after the filters.', ...
                             S.sp_minrun.Value));
            return;
        end
        [cols, labs] = domain_cols(T, 'peak_phase_deg', 'peak_phase_deg_fd', ...
                                   'peak_phase_deg_fd_muos');
        % Point coloring: nearest hour of day of the run start (capture clock),
        % or median run SNR (dB) of the kept captures. The two are mutually
        % exclusive (on_pointcolor); hour wins if both are somehow set.
        hour_on = S.cb_hourcolor.Value;
        snr_on  = S.cb_snrcolor.Value && ~hour_on && V.U.snrcut_usable(T);
        if hour_on
            cval = V.U.hour_bins(t_run) + 0.5;
        elseif snr_on
            cval = splitapply(@(x) median(x, 'omitnan'), T.snr_db, grp);
        end
        color_on = hour_on || snr_on;
    end

    %% Weather panels and snowfall shading requested
    WX = S.WX;
    has_wx = @(c) ~isempty(WX) && istable(WX) && ...
                  ismember(c, WX.Properties.VariableNames);
    if has_wx('timestamp')
        TW = WX(tcol(WX) >= t0 & tcol(WX) < t1, :);
    else
        TW = table();
    end
    fin = @(c) has_wx(c) && ~isempty(TW) && any(isfinite(TW.(c)));
    fin_any = @(c) has_wx(c) && ~isempty(TW) && any(isfinite(TW.(c)), 'all');
    show_dep  = S.cb_depth.Value && fin('depth_m');
    show_swe  = S.cb_swe.Value   && fin('swe_mm');
    show_air  = S.cb_airtc.Value && fin('airtc_c');
    show_tmp  = S.cb_tempc.Value && fin('temp_c');
    show_wind = S.cb_wind.Value  && fin('wind_ms');
    % AboveFreezing: its checked value suppresses snowfall shading (the
    % callbacks disable those boxes on the same predicate). Eligible sensors
    % are the ticked temperature boxes with finite data in the FULL weather
    % table, so the date range never changes a run's classification.
    abvfrz_chk = logical(S.cb_abvfrz.Value);
    frz_sel  = V.U.abvfrz_sensors(WX, [S.cb_airtc.Value, S.cb_tempc.Value]);
    frz_sel  = frz_sel & has_wx('timestamp');
    abvfrz_on = abvfrz_chk && any(frz_sel);
    ring_on   = abvfrz_on && logical(S.cb_warmring.Value);
    shade_ok  = V.U.snowfall_usable(WX);
    want_wet  = S.cb_wetsnow.Value  && shade_ok && ~abvfrz_chk;
    want_cold = S.cb_coldsnow.Value && shade_ok && ~abvfrz_chk;
    tiles = {};
    if show_dep || show_swe, tiles{end+1} = 'snow'; end
    if show_air || show_tmp, tiles{end+1} = 'temp'; end
    if show_wind,            tiles{end+1} = 'wind'; end
    % SnowTemp: DTC thermograph tile (2 layout rows, bottom of the stack).
    % Requested by the box alone, so a range without renderable profiles
    % still shows the tile with the reason.
    show_snowtemp = logical(S.cb_snowtemp.Value);
    if show_snowtemp, tiles{end+1} = 'snowtemp'; end
    tile_span = 1 + strcmp(tiles, 'snowtemp');
    n_wx_rows = sum(tile_span);
    DTC = struct('ok', false, 'why', '');
    if show_snowtemp
        if ~(has_wx('dtc_c') && has_wx('depth_m')) || isempty(TW)
            DTC.why = 'No weather records with DTC and snow depth in this date range.';
        else
            DTC = V.U.dtc_thermograph(tcol(TW), TW.depth_m, TW.dtc_c, V.cfg);
        end
    end
    % SoilMoisture overlays the SnowTemp tile; the render re-checks the
    % callbacks' Enable predicate, so a checked-but-disabled box is inert.
    soil_on = show_snowtemp && logical(S.cb_soilvwc.Value) && ...
              V.U.soil_usable(WX, V.cfg) && fin_any('soil_vwc');
    axV = gobjects(0);

    % Shading spans from the FULL weather table (the centered accumulation
    % window stays valid at the range edges), clipped to the range.
    spans_wet = NaT(0, 2);  spans_cold = NaT(0, 2);
    if want_wet || want_cold
        [wet, cold] = V.U.snowfall_mask(tcol(WX), WX.airtc_c, ...
            col_or_nan(WX, 'swe_mm'), col_or_nan(WX, 'depth_m'));
        spans_wet  = clip_spans(V.U.freeze_spans(tcol(WX), wet),  t0, t1);
        spans_cold = clip_spans(V.U.freeze_spans(tcol(WX), cold), t0, t1);
    end
    c_wet  = [0.00 0.45 0.74];
    c_cold = [0.49 0.18 0.56];
    c_frz  = [1.00 0.55 0.10];

    % AboveFreezing bands (full table, clipped) and warm runs: a run is warm
    % when ANY eligible sensor's nearest finite reading within the match
    % window of the plotted run time t_run is > the threshold (each sensor
    % matched independently).
    spans_frz = NaT(0, 2);
    warm_run  = false(numel(t_run), 1);
    frz_lab   = '';
    if abvfrz_on
        wxlab_f = V.U.wx_temp_labels(V.cfg);
        frz_lab = sprintf('%s > %g%sC', ...
            strrep(strjoin(wxlab_f(frz_sel), ' / '), '_', '\_'), ...
            C.ABOVE_FREEZING_THRESHOLD_C, char(176));
        spans_frz = clip_spans(V.U.freeze_spans(tcol(WX), ...
            V.U.abvfrz_level(WX, frz_sel, C.ABOVE_FREEZING_THRESHOLD_C)), t0, t1);
    end
    if ring_on
        frz_cols = {'airtc_c', 'temp_c'};
        for k = find(frz_sel)
            wk = V.U.nearest_above_freezing(t_run, tcol(WX), WX.(frz_cols{k}), ...
                minutes(C.ABOVE_FREEZING_NEAREST_WINDOW_MIN), C.ABOVE_FREEZING_THRESHOLD_C);
            warm_run = warm_run | wk(:);
        end
    end
    ring_ms = C.WARM_RING_MARKER_SIZE;
    n_ring  = 0;   % finite ring points drawn on any data panel

    %% Top panel(s): within-run circular std, or per-hour power-ratio series
    F = V.U.style_factors(S.sp_linew.Value, S.sp_ptsz.Value);
    if is_pr
        % One 2-row tile per ratio panel (raw, gain-corrected, calibrated);
        % every panel carries every selected hour so one legend on the top
        % panel toggles the hour on all of them.
        hr_run = V.U.hour_bins(t_run);
        hsel = pr_hour_pick(hr_run, [S.cb_hrsel.UserData], [S.cb_hrsel.Value]);
        pick = keep & hsel;
        % Calibration notes count only the captures of runs at the selected
        % run-start hours.
        if (mk_gain || mk_cal) && isempty(Q.msg)
            [note_c, note_g] = pr_cal_notes(Q, hsel(grp), grp);
            for ip = 1:numel(PR)
                if isempty(PR(ip).P), continue; end   % calibration unavailable
                if startsWith(PR(ip).name, 'cal'), PR(ip).note = note_c; end
                if startsWith(PR(ip).name, 'gain'), PR(ip).note = note_g; end
            end
        end
        y_lim = [];
        if share_y
            y_lim = pr_shared_ylim(PR_all, hsel, S.cb_runsd.Value);
        end
        if ~any(pick)
            show_msg('No runs at the selected run-start hours (Run hours checkboxes).');
            return;
        end
        hrs_all = unique(hr_run(pick));
        np = numel(PR);
        tl = tiledlayout(S.panel, 2*np + n_wx_rows, 1, 'TileSpacing', 'compact');
        axs = gobjects(1, np);
        hh_all = gobjects(0);
        for ip = 1:np
            axp = nexttile(tl, [2 1]);
            hold(axp, 'on');
            [lh_p, leg_p] = shade(axp, want_wet, want_cold, abvfrz_on);
            if ip == 1, lh = lh_p;  leg = leg_p; end
            [yl, ttl] = pr_panel_labels(PR(ip).name, band_lab);
            ylabel(axp, yl);
            title(axp, ttl);
            what = 'ratio';
            if split, what = 'value'; end
            % Series first (datetime x-axis), then any panel message on top.
            notes = PR(ip).note;
            pmsg  = PR(ip).msg;
            if ~isempty(pmsg)
                hh = pr_plot_hours(axp, NaT(0, 1), zeros(0, 1), [], [], [], false, hrs_all);
            else
                pp = pick & PR(ip).keep;
                P = PR(ip).P;
                drawn = pp & isfinite(P.y_db);
                n_hidden = sum(pp & ~isfinite(P.y_db));
                if n_hidden > 0
                    notes{end+1} = sprintf(['%d run(s) with median %s <= 0 ' ...
                                            '(not drawn in dB)'], n_hidden, what); %#ok<AGROW>
                end
                if ~any(drawn) && n_hidden > 0
                    pmsg = sprintf('Every selected run has a median %s <= 0.', what);
                elseif ~any(drawn)
                    pmsg = sprintf(['No run keeps >= %d captures with usable values ' ...
                                    'at the selected run-start hours.'], S.sp_minrun.Value);
                end
                hh = pr_plot_hours(axp, t_run(drawn), hr_run(drawn), P.y_db(drawn), ...
                                   P.lo_db(drawn), P.hi_db(drawn), S.cb_runsd.Value, hrs_all);
            end
            hr_ring = gobjects(0);
            if ring_on && isempty(PR(ip).msg)
                % One ring layer per hour (tag 'pr_warm', hour in UserData) on
                % this panel's own drawn runs, so the hour legend toggle
                % hides an hour's rings with its series.
                for h = reshape(hrs_all, 1, [])
                    m = drawn & warm_run & hr_run == h;
                    if ~any(m), continue; end
                    hr_ring(end+1) = plot(axp, t_run(m), P.y_db(m), 'o', ...
                        'LineStyle', 'none', 'Color', 'k', 'LineWidth', 1, ...
                        'MarkerSize', ring_ms, 'Tag', 'pr_warm', 'UserData', h, ...
                        'HandleVisibility', 'off'); %#ok<AGROW>
                    n_ring = n_ring + nnz(m);
                end
            end
            if ~isempty(pmsg), pr_panel_msg(axp, pmsg); end
            hold(axp, 'off');
            V.U.style_apply(F, hh, [hh(:); hr_ring(:)], gobjects(0));
            if ~isempty(y_lim), ylim(axp, y_lim); end
            if S.cb_runsd.Value, pr_clip_floor(axp, hh, y_lim); end
            if ~isempty(notes), pr_panel_note(axp, notes); end
            grid(axp, 'on');
            axs(ip) = axp;
            if ip == 1, hh_all = hh; end
        end
        ax = axs(1);
        [lh, leg] = ring_key(ax, lh, leg);
        labs = arrayfun(@(h) sprintf('%02d:00', h), hrs_all, 'UniformOutput', false);
        % Up to ~4 rows: one entry per populated hour (12 on the 2-hourly
        % schedule) would otherwise stack into a column covering the panel.
        legend(ax, [hh_all(:); lh(:)], [labs(:); leg(:)], 'Location', 'best', ...
               'NumColumns', max(1, ceil((numel(hh_all) + numel(lh)) / 4)), ...
               'ItemHitFcn', @pr_legend_hit);
    else
        tl = tiledlayout(S.panel, 2 + n_wx_rows, 1, 'TileSpacing', 'compact');
        ax = nexttile(tl, [2 1]);
        hold(ax, 'on');
        [lh, leg] = shade(ax, want_wet, want_cold, abvfrz_on);
        mk = {'o', 's', '^'};
        hh = gobjects(numel(cols), 1);
        hr_ring = gobjects(0);
        for ii = 1:numel(cols)
            sd_run = splitapply(@(x) M.second_out(M.circ_stats, x), T.(cols{ii}), grp);
            if color_on
                hh(ii) = scatter(ax, t_run(keep), sd_run(keep), 16, cval(keep), ...
                                 'filled', 'Marker', mk{ii});
            else
                hh(ii) = plot(ax, t_run(keep), sd_run(keep), '.', ...
                              'Color', domain_color(labs{ii}));
            end
            m = keep & warm_run & isfinite(sd_run);
            if ring_on && any(m)
                hr_ring(end+1) = plot(ax, t_run(m), sd_run(m), 'o', ...
                    'LineStyle', 'none', 'Color', 'k', 'LineWidth', 1, ...
                    'MarkerSize', ring_ms, 'Tag', 'wr_warm', ...
                    'HandleVisibility', 'off'); %#ok<AGROW>
                n_ring = n_ring + nnz(m);
            end
        end
        hold(ax, 'off');
        V.U.style_apply(F, gobjects(0), hr_ring, gobjects(0));
        [lh, leg] = ring_key(ax, lh, leg);
        % Pt x sidebar spinner scales the run points (Line x is disabled for
        % this view); x1 leaves MATLAB's default marker size unchanged.
        if color_on
            V.U.style_apply(F, gobjects(0), gobjects(0), hh);
            cb = colorbar(ax);
            cb.Layout.Tile = 'east';   % layout-level: keeps all panels x-aligned
            if hour_on
                colormap(ax, hsv(24));   % cyclic map for the cyclic hour
                clim(ax, [0 24]);
                cb.Ticks = (0:4:20) + 0.5;   % bin centers — there is no hour 24
                cb.TickLabels = compose('%d', 0:4:20);
                cb.Label.String = 'Run start hour (capture clock)';
            else
                colormap(ax, parula);
                s_fin = cval(keep & isfinite(cval));
                lo = snr_cut;
                if ~snr_ok, lo = min(s_fin); end
                hi = max(s_fin);
                if isempty(hi) || hi <= lo, hi = lo + 1; end
                clim(ax, [lo hi]);
                cb.Label.String = 'Median run SNR [dB]';
            end
        else
            V.U.style_apply(F, gobjects(0), hh, gobjects(0));
        end
        if numel(cols) > 1 || ~isempty(lh)
            legend(ax, [hh(:); lh(:)], [labs(:); leg(:)], 'Location', 'best');
        end
        ylabel(ax, 'Within-run phase spread (deg)');   % circular std of the run's captures
        title(ax, ['Within-run phase scatter (15 captures / 2-hourly run)' domain_suffix()]);
        grid(ax, 'on');
        axs = ax;
    end
    wl = gobjects(0);   % weather lines, scaled by Line x

    %% Weather panels (15-min station record)
    for k = 1:numel(tiles)
        axw = nexttile(tl, [tile_span(k) 1]);
        hold(axw, 'on');
        shade(axw, want_wet, want_cold, abvfrz_on);
        switch tiles{k}
            case 'snow'
                if show_dep && show_swe, yyaxis(axw, 'left'); end
                if show_dep
                    R = V.U.wx_axis_cfg('depth', TW.depth_m);
                    wl(end+1) = plot(axw, tcol(TW), TW.depth_m, '-', 'Color', R.color); %#ok<AGROW>
                    ylabel(axw, R.label);
                    axw.YColor = R.color;
                end
                if show_dep && show_swe, yyaxis(axw, 'right'); end
                if show_swe
                    R = V.U.wx_axis_cfg('swe', TW.swe_mm);
                    wl(end+1) = plot(axw, tcol(TW), TW.swe_mm, '-', 'Color', R.color); %#ok<AGROW>
                    ylabel(axw, R.label);
                    if show_dep, axw.YAxis(2).Color = R.color; else, axw.YColor = R.color; end
                end
            case 'temp'
                wxlab = V.U.wx_temp_labels(V.cfg);
                esc = @(s) strrep(s, '_', '\_');
                ht = gobjects(0);  lt = {};
                if show_air
                    ht(end+1) = plot(axw, tcol(TW), TW.airtc_c, '-', 'Color', [0.17 0.63 0.17]); %#ok<AGROW>
                    lt{end+1} = esc(wxlab{1}); %#ok<AGROW>
                end
                if show_tmp
                    ht(end+1) = plot(axw, tcol(TW), TW.temp_c, '-', 'Color', [0.49 0.18 0.56]); %#ok<AGROW>
                    lt{end+1} = esc(wxlab{2}); %#ok<AGROW>
                end
                wl = [wl, ht]; %#ok<AGROW>
                yline(axw, 0, 'k--');   % 0 degC melt-freeze threshold
                ylabel(axw, ['Temp (' char(176) 'C)']);
                V.U.mark_sublegend(legend(axw, ht, lt, 'Location', 'best'));
            case 'wind'
                wl(end+1) = plot(axw, tcol(TW), TW.wind_ms, '-', 'Color', [0.30 0.30 0.30]); %#ok<AGROW>
                ylabel(axw, 'Wind (m/s)');
            case 'snowtemp'
                axw.Tag = 'soop_dtc';
                if DTC.ok
                    % Flat ZData with temperature CData keeps the field in the
                    % z = 0 plane, under the snow-surface line.
                    surface(axw, DTC.t, DTC.height_cm, zeros(size(DTC.temp_c)), ...
                            DTC.temp_c, 'EdgeColor', 'none', 'FaceColor', 'interp');
                    % SNOdar snow surface, cm above ground
                    wl(end+1) = plot(axw, tcol(TW), 100 * TW.depth_m, 'k-', 'LineWidth', 1); %#ok<AGROW>
                    if DTC.ground_row
                        % Ground surface above the buried soil sensors
                        % (negative heights).
                        yline(axw, 0, '-', 'Color', [0.35 0.20 0.05], ...
                              'LineWidth', 1.2, 'Layer', 'top');
                    end
                    colormap(axw, V.U.dtc_colormap());
                    clim(axw, V.U.dtc_clim(S.sp_dtc_lo.Value, S.sp_dtc_hi.Value, ...
                                           S.DTC_CLIM_DEFAULT_C));
                    cbD = colorbar(axw);
                    cbD.Layout.Tile = 'east';   % layout-level: panels stay x-aligned
                    cbD.Label.String = 'Snow temperature [\circC]';
                    % Upper limit covers the displayed range's deepest snow.
                    y_hi = max(DTC.height_cm);
                    d_rng = 100 * TW.depth_m(isfinite(TW.depth_m));
                    if ~isempty(d_rng), y_hi = max(y_hi, max(d_rng)); end
                    ylim(axw, [min(DTC.height_cm) y_hi]);
                else
                    % Invisible datetime anchor so the linked x-axis accepts
                    % the range, then the reason.
                    plot(axw, [t0 t1], [NaN NaN], 'LineStyle', 'none');
                    text(axw, 0.5, 0.5, ['SnowTemp unavailable: ' DTC.why], ...
                         'Units', 'normalized', 'HorizontalAlignment', 'center', ...
                         'Interpreter', 'none');
                    ylim(axw, [0 1]);
                end
                ylabel(axw, 'Height Above Ground [cm]');
                if soil_on, soil_overlay(axw); end
        end
        hold(axw, 'off');
        grid(axw, 'on');
        axs(end+1) = axw; %#ok<AGROW>
    end
    V.U.style_apply(F, wl, gobjects(0), gobjects(0));
    set(axs(1:end-1), 'XTickLabel', {});   % dates on the bottom panel only
    linkaxes([axs, axV], 'x');
    if t1 > t0, xlim(ax, [t0 t1]); end

    function soil_overlay(a)
        % SoilVUE volumetric water content (m^3/m^3) on a transparent axes
        % sharing the SnowTemp tile, with its own right ruler: one line per
        % configured rod position, labelled by depth BELOW GROUND. Created
        % after the thermograph so the opaque field cannot paint over it;
        % non-pickable, so clicks reach the thermograph beneath.
        G = V.U.soil_geometry(V.cfg);
        axV = axes(tl, 'Color', 'none', 'YAxisLocation', 'right', ...
                   'XTick', [], 'Box', 'off', 'HitTest', 'off', ...
                   'PickableParts', 'none', 'Tag', 'soop_soil_vwc');
        axV.Layout.Tile = a.Layout.Tile;
        axV.Layout.TileSpan = a.Layout.TileSpan;
        hold(axV, 'on');
        % Invisible datetime anchor: the x ruler must be datetime to link
        % with the panels even when no rod has data in the range.
        plot(axV, [t0 t1], [NaN NaN], 'LineStyle', 'none', 'HandleVisibility', 'off');
        sl = gobjects(0);  slg = {};
        vmax = 0;
        for sk = 1:numel(G.rod_cm)
            vs = TW.soil_vwc(:, sk);
            if ~any(isfinite(vs)), continue; end
            % Line style is redundant with color so depth stays readable in
            % grayscale print and to color-blind viewers.
            sl(end+1) = plot(axV, tcol(TW), vs, ...
                'LineStyle', V.U.soil_linestyle(sk), ...
                'Color', V.U.soil_color(sk), 'LineWidth', 1, ...
                'HitTest', 'off', 'PickableParts', 'none'); %#ok<AGROW>
            slg{end+1} = G.labels{sk}; %#ok<AGROW>
            vmax = max(vmax, max(vs(isfinite(vs))));
        end
        hold(axV, 'off');
        % Floor pinned at 0: rod segments in air or snow sit below the
        % sensor's calibrated permittivity range and read exactly 0 m^3/m^3.
        if ~isfinite(vmax) || vmax <= 0, vmax = 0.05; end
        ylim(axV, [0, vmax * 1.1]);
        ylabel(axV, 'Soil VWC [m^3/m^3]');
        axV.YColor = V.U.soil_color(2);
        if ~isempty(sl)
            V.U.mark_sublegend(legend(axV, sl, slg, 'Location', 'northwest'));
        end
        wl = [wl, sl];
    end

    function [lh_k, leg_k] = ring_key(a, lh_k, leg_k)
        % One NaN legend key for the warm-run rings, appended only when a
        % finite ring point was drawn on some data panel. Untagged, so the
        % power-ratio legend click ignores it.
        if ~ring_on || n_ring == 0, return; end
        held = ishold(a);
        hold(a, 'on');
        hk = plot(a, NaT, NaN, 'o', 'LineStyle', 'none', 'Color', 'k', ...
                  'LineWidth', 1, 'MarkerSize', ring_ms * F.pt, 'Tag', 'warm_key');
        if ~held, hold(a, 'off'); end
        lh_k(end+1) = hk;
        leg_k{end+1} = sprintf('Warm run (nearest %s, %s%d min)', frz_lab, ...
                               char(177), C.ABOVE_FREEZING_NEAREST_WINDOW_MIN);
    end

    function [lh_s, leg_s] = shade(a, on_wet, on_cold, on_frz)
        % Wet / cold snowfall or AboveFreezing spans behind the data on axes a.
        lh_s = gobjects(0);  leg_s = {};
        if on_frz && ~isempty(spans_frz)
            hr = xregion(a, spans_frz(:, 1), spans_frz(:, 2), 'FaceColor', c_frz, ...
                         'FaceAlpha', 0.18, 'Layer', 'bottom');
            lh_s(end+1) = hr(1);
            leg_s{end+1} = frz_lab;
        end
        if on_wet && ~isempty(spans_wet)
            hr = xregion(a, spans_wet(:, 1), spans_wet(:, 2), 'FaceColor', c_wet, ...
                         'FaceAlpha', 0.15, 'Layer', 'bottom');
            lh_s(end+1) = hr(1);
            leg_s{end+1} = sprintf('Wet snowfall (|AirTC| %s %g%sC)', char(8804), ...
                                   C.SNOWFALL_WET_ABS_C, char(176));
        end
        if on_cold && ~isempty(spans_cold)
            hr = xregion(a, spans_cold(:, 1), spans_cold(:, 2), 'FaceColor', c_cold, ...
                         'FaceAlpha', 0.12, 'Layer', 'bottom');
            lh_s(end+1) = hr(1);
            leg_s{end+1} = sprintf('Cold snowfall (AirTC < -%g%sC)', ...
                                   C.SNOWFALL_WET_ABS_C, char(176));
        end
    end
end


function y = col_or_nan(T, c)
% Column c of table T, or an all-NaN column when absent.
    if ismember(c, T.Properties.VariableNames)
        y = T.(c);
    else
        y = nan(height(T), 1);
    end
end


function sp = clip_spans(sp, t0, t1)
% [start end] datetime spans clipped to [t0, t1]; spans outside dropped.
    sp = sp(sp(:, 2) > t0 & sp(:, 1) < t1, :);
    sp(:, 1) = max(sp(:, 1), t0);
    sp(:, 2) = min(sp(:, 2), t1);
end


function [pc0, pc1, band_lab, bsfx] = pr_band_cols(dm)
% Channel-power columns for the power-ratio view: the MUOS sub-channel sum for
% the 'fd_muos' domain, the full-band sum otherwise (no time-domain power
% column exists). pc0 = direct (ch0), pc1 = reflected (ch1); ADC^2. bsfx is
% the matching band-matched calibration column suffix.
    if strcmp(dm, 'fd_muos')
        pc0 = 'pow_ch0_fd_muos';  pc1 = 'pow_ch1_fd_muos';  band_lab = 'MUOS-band';
        bsfx = '_fd_muos';
    else
        pc0 = 'pow_ch0_fd';       pc1 = 'pow_ch1_fd';       band_lab = 'full-band';
        bsfx = '_fd';
    end
end


function x = pr_num(x)
% Real double column; text parsed, complex values NaN.
    if ~isnumeric(x), x = str2double(x); end
    x = double(x(:));
    x(imag(x) ~= 0) = NaN;
    x = real(x);
end


function [r, ok, p0, p1] = pr_raw_ratios(p0, p1)
% Raw total-power ratio r = P_R/P_D per capture; valid where both powers and
% the ratio are finite and > 0. p0 / p1 are returned as real double columns.
    p0 = pr_num(p0);  p1 = pr_num(p1);
    r  = p1 ./ p0;
    ok = isfinite(p0) & p0 > 0 & isfinite(p1) & p1 > 0 & isfinite(r) & r > 0;
end


function Q = pr_cal_ratios(V, L, sel, pc0, pc1, bsfx, band_lab, min_dsnr)
% Calibrated S_R/S_D and gain-corrected ratio for the filtered captures
% L(sel, :):
%   S_R/S_D        = ((P_R - P_RN)/GPL_Re) / ((P_D - P_DN)/GPL_De)
%   gain-corrected = (P_R/P_D) * (GPL_De/GPL_Re)   (receiver noise kept)
% with the band-matched compute_calib columns (suffix bsfx) of the capture's
% OWN run: keyed session -> the same session_id; legacy-flat -> the same
% gap-defined run (POWRATIO_CAL_RUN_GAP_MIN over legacy-flat captures and
% pairs); unknown -> none. Per run, each column is the median over the usable
% pairs (one complete-row mask). A capture is valid with finite powers, a
% positive direct excess, direct excess SNR >= min_dsnr (dB) and a
% finite ratio; the reflected excess and the ratio may be <= 0. A
% gain-corrected capture needs only the raw validity (both powers > 0) and
% the run's calibration. Q.r / Q.ok (calibrated) and Q.rg / Q.okg
% (gain-corrected) are per filtered capture, with their direct / reflected
% terms Q.sd = (P_D - P_DN)/GPL_De, Q.sr = (P_R - P_RN)/GPL_Re and
% Q.gd = P_D/GPL_De, Q.gr = P_R/GPL_Re; Q.msg is non-empty when
% calibration is unavailable (missing columns, operator mismatch). Q.has,
% Q.low and Q.kT feed the panel-note counts (pr_cal_notes).
    O   = operator_manifest();
    Q   = struct('r', [], 'ok', [], 'rg', [], 'okg', [], ...
                 'sd', [], 'sr', [], 'gd', [], 'gr', [], 'msg', '', ...
                 'has', [], 'low', [], 'kT', strings(0, 1), ...
                 'band_lab', band_lab, ...
                 'min_dsnr', min_dsnr);
    CAL = V.CAL;
    gpd = ['GPL_De' bsfx];  gpr = ['GPL_Re' bsfx];
    pdn = ['P_DN' bsfx];    prn = ['P_RN' bsfx];
    need = {'timestamp', gpd, gpr, pdn, prn};
    if isempty(CAL) || ~all(ismember(need, CAL.Properties.VariableNames))
        Q.msg = sprintf(['Calibrated: the calib product lacks %s / %s / %s / %s. Re-run ' ...
                         'compute_calib (band-matched calibration), then Reload.'], ...
                        gpd, gpr, pdn, prn);
        return;
    end

    % Operator provenance: calibration subtracted only from matching L1.
    mcal = O.read(fullfile(V.cfg.out_dir, O.CALIB_NAME));
    ml1  = O.read(fullfile(V.cfg.out_dir, O.L1_NAME));
    if isempty(mcal)
        Q.msg = sprintf(['Calibrated: no %s next to the calib product. Re-run ' ...
                         'compute_calib, then Reload.'], O.CALIB_NAME);
        return;
    end
    if isfield(mcal, 'bandmatch_valid') && ~logical(mcal.bandmatch_valid)
        Q.msg = 'Calibrated: the band-matched calibration was not computed (gating on).';
        return;
    end
    % Without an L1 manifest the operators cannot be compared; the ratio is
    % still drawn.
    if ~isempty(ml1)
        issue = O.l1_issue(ml1);
        d = O.compare(ml1, mcal);
        if ~isempty(issue)
            Q.msg = ['Calibrated: unavailable - ' issue '.'];
            return;
        elseif ~isempty(d)
            Q.msg = sprintf(['Calibrated: unavailable - the L1 and calibration operators ' ...
                             'differ (%s).'], strjoin(d, ', '));
            return;
        end
    end

    % Usable calibration rows (one complete-row mask).
    g_d = pr_num(CAL.(gpd));  g_r = pr_num(CAL.(gpr));
    n_d = pr_num(CAL.(pdn));  n_r = pr_num(CAL.(prn));
    val = isfinite(g_d) & g_d > 0 & isfinite(g_r) & g_r > 0 & ...
          isfinite(n_d) & n_d > 0 & isfinite(n_r) & n_r >= 0;
    ovf = false(height(CAL), 1);   % calib product's own NL/L overflow flag
    if ismember('overflow_flag', CAL.Properties.VariableNames)
        ovf = pr_num(CAL.overflow_flag) ~= 0;
    end
    use = val & ~ovf;

    % Run keys on the full L1 table and the calibration table.
    [kl, kc] = pr_cal_run_keys(V, L, CAL);
    use = use & kc ~= "";
    [uk, ~, gk] = unique(kc(use));
    nk  = numel(uk);
    med = @(x) accumarray(gk, x(use), [nk 1], @median, NaN);
    rk  = table(uk, med(g_d), med(g_r), med(n_d), med(n_r), ...
                accumarray(gk, 1, [nk 1]), 'VariableNames', ...
                {'key', 'gpd', 'gpr', 'pdn', 'prn', 'n'});
    rk  = rk(rk.gpd > 0 & rk.gpr > 0 & rk.pdn > 0 & rk.prn >= 0, :);

    % Per filtered capture.
    kT = kl(sel);
    [has, loc] = ismember(kT, rk.key);
    has = has & kT ~= "";
    nT  = numel(kT);
    cg  = nan(nT, 4);
    cg(has, :) = [rk.gpd(loc(has)), rk.gpr(loc(has)), rk.pdn(loc(has)), rk.prn(loc(has))];
    pd  = pr_num(L.(pc0)(sel));  pr = pr_num(L.(pc1)(sel));
    exd = pd - cg(:, 3);                       % direct excess P_D - P_DN (ADC^2)
    pos = has & isfinite(exd) & exd > 0;
    dsnr = nan(nT, 1);
    dsnr(pos) = 10 * log10(exd(pos) ./ cg(pos, 3));
    hi   = pos & dsnr >= min_dsnr;
    Q.sd = exd ./ cg(:, 1);
    Q.sr = (pr - cg(:, 4)) ./ cg(:, 2);
    Q.r  = Q.sr ./ Q.sd;
    Q.ok = has & isfinite(pd) & isfinite(pr) & hi & isfinite(Q.r);
    Q.gd  = pd ./ cg(:, 1);
    Q.gr  = pr ./ cg(:, 2);
    Q.rg  = (pr ./ pd) .* (cg(:, 1) ./ cg(:, 2));
    Q.okg = has & isfinite(pd) & pd > 0 & isfinite(pr) & pr > 0 & ...
            isfinite(Q.rg) & Q.rg > 0;

    % Per-capture count inputs; pr_cal_notes counts them over the drawn
    % run-start hours.
    Q.has   = has;
    Q.low   = has & isfinite(pd) & ~hi;
    Q.kT    = kT;
    Q.band_lab = band_lab;
    Q.min_dsnr = min_dsnr;
end


function [note, note_g] = pr_cal_notes(Q, in_hr, grp)
% Calibrated (note) and gain-corrected (note_g) panel notes counted over the
% filtered captures whose run start is at a selected hour (in_hr; grp their
% run ids): runs with no capture calibrated from their own run, which can
% draw no point, and (calibrated only) captures below the direct excess SNR
% guard.
    note = {};
    m = in_hr(:) & ~isnan(grp(:));
    if any(m)
        [~, ~, g] = unique(grp(m));
        lost = accumarray(g, double(Q.has(m)), [], @max) == 0;
        n_cap = sum(lost(g));
        if any(lost)
            note{end+1} = sprintf('%d run(s) not drawn: no own-run calibration (%d capture(s))', ...
                                  sum(lost), n_cap);
        end
    end
    note_g = note;
    n_low = sum(in_hr & Q.low);
    if n_low > 0
        note{end+1} = sprintf('%d capture(s) below direct excess SNR %g dB', ...
                              n_low, Q.min_dsnr);
    end
end


function [kl, kc] = pr_cal_run_keys(V, L, CAL)
% Calibration run key per L1 row (kl) and per calib row (kc): the session_id
% for run-folder sessions, "gap:<n>" for legacy-flat rows split into runs at
% gaps > POWRATIO_CAL_RUN_GAP_MIN over the combined legacy-flat timestamps,
% "" for unknown / malformed / missing provenance (never calibrated).
    C    = SoopViewerState;
    tcol = V.U.tcol;
    sl = pr_sessions(L);
    sc = pr_sessions(CAL);
    kl = sl;  kc = sc;
    kl(sl == "unknown") = "";
    kc(sc == "unknown") = "";
    fl = sl == "legacy-flat";
    fc = sc == "legacy-flat";
    t  = [tcol(L); tcol(CAL)];
    f  = [fl; fc];
    if any(f)
        [ts, o] = sort(t(f));
        g  = cumsum([1; minutes(diff(ts)) > C.POWRATIO_CAL_RUN_GAP_MIN]);
        gg = zeros(sum(f), 1);
        gg(o) = g;
        kf = strings(numel(t), 1);
        kf(f) = "gap:" + string(gg);
        kl(fl) = kf([fl; false(height(CAL), 1)]);
        kc(fc) = kf([false(height(L), 1); fc]);
    end
end


function s = pr_sessions(T)
% Normalized session sentinels (session_norm); a missing column is unknown.
    if ismember('session_id', T.Properties.VariableNames)
        s = session_norm(T.session_id);
    else
        s = repmat("unknown", height(T), 1);
    end
    s = s(:);
end


function P = pr_run_stats(r, ok, grp, ng)
% Per-run statistics of the linear capture ratios r over valid contributors
% ok: y_db = 10*log10(median(r)), lo_db / hi_db = 10*log10 of the 25th / 75th
% percentiles (quantile on the linear values: the linear-ratio median and IQR
% shown in dB). A median <= 0 gives y_db = NaN (not drawable in dB); a
% quartile <= 0 gives -Inf. n_valid = contributor count; runs without
% contributors get NaN. grp holds run indices 1..ng.
    grp = grp(:);  r = r(:);  ok = ok(:);
    P.n_valid = accumarray(grp, double(ok), [ng 1]);
    P.y_db  = nan(ng, 1);  P.lo_db = nan(ng, 1);  P.hi_db = nan(ng, 1);
    for g = find(P.n_valid > 0)'
        q = quantile(r(ok & grp == g), [0.25 0.5 0.75]);
        if q(2) > 0
            P.y_db(g)  = 10 * log10(q(2));
            P.lo_db(g) = db_or_neginf(q(1));
            P.hi_db(g) = db_or_neginf(q(3));
        end
    end

    function d = db_or_neginf(x)
        if x > 0, d = 10 * log10(x); else, d = -Inf; end
    end
end


function p = pr_panel(name, P, minrun, msg_empty, note, what)
% One ratio panel: its statistics, the runs meeting the contributor minimum
% (on that panel's own valid captures), and its empty-state message ('' when
% it has runs to draw). what names the valid captures in that message.
    p = struct('name', name, 'P', P, 'keep', [], 'msg', '', 'note', {note});
    if isempty(P)
        p.msg  = msg_empty;
        p.keep = false;
        return;
    end
    p.keep = P.n_valid >= minrun;
    if ~any(P.n_valid > 0)
        p.msg = msg_empty;
    elseif ~any(p.keep)
        p.msg = sprintf('No run keeps >= %d captures with %s after the filters.', minrun, what);
    end
end


function PR = pr_add(PR, name, vals, ok, grp, ng, minrun, split, msg_empty, note, what)
% Append one mode's panel(s) to PR: the ratio panel from vals{1}, or with
% split a direct (name_d, vals{2}) then a reflected (name_r, vals{3}) panel
% over the same valid captures ok. Empty vals give message-only panel(s).
    if split
        names = {[name '_d'], [name '_r']};
        idx = [2 3];
        what = strrep(what, 'ratios', 'powers');
    else
        names = {name};
        idx = 1;
    end
    for k = 1:numel(names)
        if isempty(vals)
            P = [];
        else
            P = pr_run_stats(vals{idx(k)}, ok, grp, ng);
        end
        PR(end+1) = pr_panel(names{k}, P, minrun, msg_empty, note, what); %#ok<AGROW>
    end
end


function [yl, ttl] = pr_panel_labels(name, band_lab)
% Y label and title of a power-ratio panel: the ratio of a mode (raw, gain,
% cal) or its direct (_d, ch0) / reflected (_r, ch1) term. Raw powers are
% shown in dBFS (POWRATIO_FS_COUNTS, POWRATIO_WINDOW_MS); GPL_De / GPL_Re are the band-matched chain gain x load power
% (ADC^2), so the gain-corrected and calibrated terms are dimensionless.
    switch name
        case 'raw'
            yl  = 'P_R / P_D (dB)';
            ttl = 'P_R / P_D by run-start hour [%s]';
        case 'gain'
            yl  = 'P_R G_D / (P_D G_R) (dB)';
            ttl = ['Gain-corrected P_R / P_D by run-start hour [%s] ' ...
                   '(gain ratio removed, receiver noise kept)'];
        case 'cal'
            yl  = 'S_R / S_D (dB)';
            ttl = ['Calibrated S_R / S_D by run-start hour [%s] ' ...
                   '(receiver noise subtracted, gain corrected)'];
        case 'raw_d'
            yl  = 'P_D (dBFS)';
            ttl = 'Direct power P_D by run-start hour [%s]';
        case 'raw_r'
            yl  = 'P_R (dBFS)';
            ttl = 'Reflected power P_R by run-start hour [%s]';
        case 'gain_d'
            yl  = 'P_D / GPL_{De} (dB)';
            ttl = ['Gain-corrected direct power P_D / GPL_{De} by run-start hour [%s] ' ...
                   '(receiver noise kept)'];
        case 'gain_r'
            yl  = 'P_R / GPL_{Re} (dB)';
            ttl = ['Gain-corrected reflected power P_R / GPL_{Re} by run-start hour [%s] ' ...
                   '(receiver noise kept)'];
        case 'cal_d'
            yl  = 'S_D (dB)';
            ttl = 'Calibrated direct S_D = (P_D - P_{DN}) / GPL_{De} by run-start hour [%s]';
        case 'cal_r'
            yl  = 'S_R (dB)';
            ttl = 'Calibrated reflected S_R = (P_R - P_{RN}) / GPL_{Re} by run-start hour [%s]';
    end
    ttl = sprintf(ttl, band_lab);
end


function lim = pr_shared_ylim(PR, hsel, iqr_on)
% Common y-limits (dB) of the ratio panels in PR: the finite run medians of
% every panel's drawable runs at the selected hours (hsel), plus their finite
% quartiles when iqr_on. [] when nothing is drawable.
    v = [];
    for ip = 1:numel(PR)
        if ~isempty(PR(ip).msg), continue; end
        P = PR(ip).P;
        m = hsel & PR(ip).keep & isfinite(P.y_db);
        v = [v; P.y_db(m)]; %#ok<AGROW>
        if iqr_on, v = [v; P.lo_db(m); P.hi_db(m)]; end %#ok<AGROW>
    end
    v = v(isfinite(v));
    if isempty(v), lim = []; else, lim = pr_pad_lim(v); end
end


function lim = pr_pad_lim(v)
% Y-limits around values v (dB): 8 % of the span each side, at least 0.5 dB.
    pad = max(0.5, 0.08 * (max(v) - min(v)));
    lim = [min(v) - pad, max(v) + pad];
end


function hh = pr_plot_hours(ax, t_run, hr, y_db, lo_db, hi_db, iqr_on, hrs)
% One series per hour in hrs (capture clock, nearest hour), ascending, each
% sorted by time and colored by its hour on the cyclic hsv(24) map used by
% Color by hour; an hour without runs here gets an empty series so every
% ratio panel carries the same hours. iqr_on draws asymmetric IQR bars (a
% lower quartile <= 0 is drawn to the floor by pr_clip_floor). Series are
% tagged 'pr_hour' with the hour in UserData for the legend toggle.
    cmap = hsv(24);
    hh   = gobjects(numel(hrs), 1);
    for k = 1:numel(hrs)
        m = hr == hrs(k);
        [tx, o] = sort(t_run(m));
        y = y_db(m);  y = y(o);
        if isempty(tx), tx = NaT;  y = NaN; end
        c = cmap(hrs(k) + 1, :);
        if iqr_on
            if any(m)
                lo = lo_db(m);  lo = lo(o);  hi = hi_db(m);  hi = hi(o);
            else
                lo = NaN;  hi = NaN;
            end
            neg = y(:) - lo(:);  neg(~isfinite(neg)) = 0;
            pos = hi(:) - y(:);  pos(~isfinite(pos)) = 0;
            hh(k) = errorbar(ax, tx, y, neg, pos, 'o-', 'Color', c, ...
                             'MarkerFaceColor', c, 'MarkerSize', 4, 'CapSize', 3, ...
                             'Tag', 'pr_hour', 'UserData', hrs(k));
            setappdata(hh(k), 'pr_lo_db', lo(:));
        else
            hh(k) = plot(ax, tx, y, 'o-', 'Color', c, 'MarkerFaceColor', c, ...
                         'MarkerSize', 4, 'Tag', 'pr_hour', 'UserData', hrs(k));
        end
    end
end


function pr_clip_floor(ax, hh, y_lim)
% Fix the y-limits (y_lim, or from the finite plotted values and quartiles
% when empty; manual, so later drawing cannot move them), then draw each
% lower quartile <= 0 to the axis floor and mark it with a downward triangle
% ('pr_clip', the hour in UserData).
    if ~isempty(y_lim)
        floor_db = y_lim(1);
        ylim(ax, y_lim);
    else
        [floor_db, ok] = pr_auto_floor(ax, hh);
        if ~ok, return; end
    end
    pr_draw_clips(ax, hh, floor_db);
end


function [floor_db, ok] = pr_auto_floor(ax, hh)
% Y-limits from the finite plotted values and quartiles of hh on ax.
    floor_db = NaN;
    v = [];
    for k = 1:numel(hh)
        lo = getappdata(hh(k), 'pr_lo_db');
        y  = hh(k).YData(:);
        v  = [v; y; lo(:); y + hh(k).YPositiveDelta(:)]; %#ok<AGROW>
    end
    v = v(isfinite(v));
    ok = ~isempty(v);
    if ~ok, return; end
    lim = pr_pad_lim(v);
    floor_db = lim(1);
    ylim(ax, lim);
end


function pr_draw_clips(ax, hh, floor_db)
% Draw each lower quartile <= 0 of hh down to floor_db with a 'v' marker.
    held = ishold(ax);
    hold(ax, 'on');
    for k = 1:numel(hh)
        lo = getappdata(hh(k), 'pr_lo_db');
        y  = hh(k).YData(:);
        clip = isinf(lo) & isfinite(y);
        if ~any(clip), continue; end
        neg = hh(k).YNegativeDelta(:);
        neg(clip) = y(clip) - floor_db;
        hh(k).YNegativeDelta = neg;
        x = hh(k).XData(:);
        plot(ax, x(clip), repmat(floor_db, sum(clip), 1), 'v', ...
             'Color', hh(k).Color, 'MarkerFaceColor', hh(k).Color, 'MarkerSize', 6, ...
             'Tag', 'pr_clip', 'UserData', hh(k).UserData, 'HandleVisibility', 'off', ...
             'Visible', hh(k).Visible);
    end
    if ~held, hold(ax, 'off'); end
end


function pr_panel_msg(ax, msg)
% Empty-state text inside one ratio panel (the other panels keep drawing).
    text(ax, 0.5, 0.5, msg, 'Units', 'normalized', 'HorizontalAlignment', 'center', ...
         'Tag', 'pr_panelmsg', 'Interpreter', 'none');
end


function pr_panel_note(ax, notes)
% Small top-left annotation of a ratio panel's counts and provenance.
    text(ax, 0.01, 0.98, strjoin(notes, newline), 'Units', 'normalized', ...
         'VerticalAlignment', 'top', 'FontSize', 8, 'Color', [0.35 0.35 0.35], ...
         'Tag', 'pr_note', 'Interpreter', 'none');
end


function tf = pr_hour_pick(hr, hrs, on)
% Runs whose run-start hour (per run, 0..23) has its checkbox on.
    tf = ismember(hr, hrs(logical(on)));
end


function pr_legend_hit(~, evt)
% Legend click on an hour entry toggles that hour on every ratio panel (the
% series, its clipped-quartile markers and its warm-run rings). A restyled legend lists NaN
% proxies whose UserData is the plotted series; the proxy's own visibility
% mirrors it so the entry dims. Other entries (snowfall shading) are ignored.
    p = evt.Peer;
    h = p;
    if strcmp(p.Tag, 'legendproxy'), h = p.UserData; end
    if isempty(h) || ~isgraphics(h) || ~strcmp(h.Tag, 'pr_hour'), return; end
    if strcmp(h.Visible, 'on'), v = 'off'; else, v = 'on'; end
    root = ancestor(h, 'figure');
    if isempty(root), root = ancestor(h, 'axes'); end
    hs = [findall(root, 'Tag', 'pr_hour'); findall(root, 'Tag', 'pr_clip'); ...
          findall(root, 'Tag', 'pr_warm')];
    hs = hs(arrayfun(@(x) isequal(x.UserData, h.UserData), hs));
    set(hs, 'Visible', v);
    p.Visible = v;
end
