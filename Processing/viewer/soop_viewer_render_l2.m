% soop_viewer_render_l2  L2 CSV plot family: satellite candidates (wrapped or
% unwrapped phase, with optional weather overlay), candidate diurnal phase, and
% satellite elevation / azimuth.
function soop_viewer_render_l2(V, kind)
    S = V;
    cfg = V.cfg;
    M = V.M;
    show_msg = @(varargin) V.U.show_msg(V, varargin{:});
    range_bounds = @(varargin) V.U.range_bounds(V, varargin{:});
    tcol = V.U.tcol;
    domain_col1 = @(varargin) V.U.domain_col1(V, varargin{:});
    is_chaincal_mode = @(varargin) V.U.is_chaincal_mode(V, varargin{:});
    chaincal_delta = @(varargin) V.D.chaincal_delta(V, varargin{:});
    wrap_deg = V.U.wrap_deg;
    plot_series = @(varargin) V.U.plot_series(V, varargin{:});

    % --- Candidate diurnal (hour-of-day) phase, with optional detrend ---
    if startsWith(kind, 'L2: Diurnal')
        if isempty(S.CAND)
            show_msg('Needs sat_candidates_corrected.csv — run compare_sat_candidates');
            return;
        end
        [t0, t1] = range_bounds();
        T = S.CAND(tcol(S.CAND) >= t0 & tcol(S.CAND) < t1, :);
        if isempty(T)
            show_msg('No candidate rows in the selected date range.');
            return;
        end
        S.last_n = height(T);
        t  = tcol(T);
        tl = tiledlayout(S.panel, 1, 1);
        ax = nexttile(tl);
        % Candidate column (raw baseline or corr_<norad>) in the selected domain.
        m = regexp(kind, '\((\d+)\)', 'tokens', 'once');
        if isempty(m)
            c_sinc = 'phase_raw_deg';  c_fd = 'phase_raw_fd_deg';
            c_muos = 'phase_raw_fd_muos_deg';  label = 'raw (no correction)';
        else
            c_sinc = ['corr_' m{1}];  c_fd = ['corr_' m{1} '_fd'];
            c_muos = ['corr_' m{1} '_fd_muos'];
            label = regexp(kind, 'MUOS-\d+', 'match', 'once');
        end
        [col, dlab] = domain_col1(T, c_sinc, c_fd, c_muos);
        if ~ismember(col, T.Properties.VariableNames)
            show_msg(sprintf(['%s not in sat_candidates_corrected.csv — ' ...
                're-run compare_sat_candidates with that ephemeris present.'], col));
            return;
        end
        y = T.(col);
        % 'notch + phase offset cal (synth)' Dataset: chain-phase correction on
        % the corrected candidates (raw stays raw), matching the L2: Candidates
        % views. A constant offset is removed by detrend anyway, but it matters
        % when Detrend is off.
        if is_chaincal_mode() && ~isempty(m)
            [dlt, okc, why] = chaincal_delta(T);
            if ~okc, show_msg(why); return; end
            y = wrap_deg(y + dlt);
            label = [char(label) ' + phase offset cal'];
        end
        label = [char(label) ' [' char(dlab) ']'];
        % Optional detrend: subtract each day's circular mean before hour binning
        % so the seasonal wander S(day) (common to all hours within a day) is
        % stripped and only the diurnal RESIDUAL remains (mirrors L1: Diurnal).
        hr = hour(t);
        detrend_on = S.sw_detrend.Value;
        if detrend_on
            day_grp = findgroups(dateshift(t, 'start', 'day'));
            mu_day  = splitapply(@(x) M.first_out(M.circ_stats, x), y, day_grp);
            % Wrapped residual (deg): complex round-trip keeps it in ±180.
            y = rad2deg(angle(exp(1i * deg2rad(y - mu_day(day_grp)))));
        end
        [mu, sd] = deal(nan(24, 1));
        for h = 0:23
            x = y(hr == h);
            if ~isempty(x), [mu(h+1), sd(h+1)] = M.circ_stats(x); end
        end
        errorbar(ax, 0:23, mu, sd, 'o-');
        xlabel(ax, 'Hour of day (capture timestamp — Pi clock timezone)');
        xlim(ax, [-0.5 23.5]);
        if detrend_on
            ylabel(ax, 'Residual phase \pm circ. std (deg), daily mean removed');
            title(ax, ['Diurnal phase RESIDUAL — ' label ' (daily circ. mean removed)']);
        else
            ylabel(ax, 'Circular mean phase \pm circ. std (deg)');
            ylim(ax, [-180 180]);  yticks(ax, -180:90:180);
            title(ax, ['Diurnal phase pattern — ' label]);
        end
        grid(ax, 'on');
        return;
    end

    % --- Satellite candidates (phase) with optional weather overlay ---
    % Candidate views always draw phase; snow depth and station temperatures
    % are optional checkbox-controlled overlays.
    if V.U.is_cand_kind(kind)
        if isempty(S.CAND)
            show_msg('Needs sat_candidates_corrected.csv — run compare_sat_candidates');
            return;
        end
        [t0, t1] = range_bounds();
        % Candidate column names (raw baseline or corr_<norad>) — pure
        % string building from the kind.
        is_unwrap = startsWith(kind, 'L2: Candidates Unwrapped');
        m = regexp(kind, '\((\d+)\)', 'tokens', 'once');
        if isempty(m)
            c_sinc = 'phase_raw_deg';  c_fd = 'phase_raw_fd_deg';
            c_muos = 'phase_raw_fd_muos_deg';  phase_label = 'sensor data';
        else
            c_sinc = ['corr_' m{1}];  c_fd = ['corr_' m{1} '_fd'];
            c_muos = ['corr_' m{1} '_fd_muos'];
            phase_label = regexp(kind, 'MUOS-\d+', 'match', 'once');
            if is_unwrap
                phase_label = [char(phase_label) ' unwrapped'];
            end
        end
        C0  = S.CAND;
        tc0 = tcol(C0);
        % Displayed phase for every loaded row: the domain column plus, in the
        % 'notch + phase offset cal (synth)' Dataset, the per-row chain-phase
        % correction on the corrected candidates (the raw baseline stays raw).
        % Computed before selection so the daily run median can require a
        % displayable phase; the per-row values equal a post-selection
        % base_name join.
        [phase_col, dlab] = domain_col1(C0, c_sinc, c_fd, c_muos);
        phase_label = [char(phase_label) ' [' char(dlab) ']'];
        if ~ismember(phase_col, C0.Properties.VariableNames)
            show_msg(sprintf('%s not in sat_candidates_corrected.csv.', phase_col));
            return;
        end
        y_all = C0.(phase_col);
        if is_chaincal_mode() && ~isempty(m)
            [dlt, okc, why] = chaincal_delta(C0);
            if ~okc, show_msg(why); return; end
            y_all = wrap_deg(y_all + dlt);
            phase_label = [phase_label ' + phase offset cal'];
        end

        % Display filters are row masks on the full loaded table, applied in
        % pipeline order: overflow exclusion -> run-relative SNR -> absolute
        % SNR cutoff -> selection. Run ids come from the full table, so
        % neither a filter nor the date range splits a run.
        run_all = M.run_groups(tc0);
        % Overflow display filter (side-panel checkbox): flagged rows leave
        % before the selection, so a day's pick swaps to the nearest clean
        % capture. ovf_usable gates a checked-but-unusable box (no list found /
        % no base_name column) so it never silently filters with an unknown
        % list.
        ovf_on = S.cb_ovf.Value && V.U.ovf_usable(C0, S.OVF_ok);
        ovf_note = '';
        k_ovf = true(height(C0), 1);
        if ovf_on
            k_ovf = ~V.U.ovf_mask(C0, S.OVF);
            ovf_note = [' ' char(8212) ' overflow excluded'];
        end
        % Run-relative SNR rejection (side-panel checkbox): the reference —
        % the run's median or max SNR — is taken over the run's post-overflow
        % rows and before the absolute cutoff, so moving the cutoff never
        % moves it. It acts only with a usable snr_db column and valid
        % spinner/dropdown values, so a checked-but-disabled box is inert.
        k_rel  = true(height(C0), 1);
        rel_on = false;
        rel_note = '';
        if S.cb_snrrel.Value && V.U.snrcut_usable(C0)
            rel_db  = S.sp_snrrel_db.Value;
            rel_ref = char(S.dd_snrrel_ref.Value);
            [kr, rel_on] = V.U.snrrel_keep(C0.snr_db(k_ovf), run_all(k_ovf), ...
                                           rel_db, rel_ref);
            if rel_on
                k_rel(k_ovf) = kr;
                rel_note = sprintf([' ' char(8212) ' SNR ' char(8805) ' run %s ' ...
                                    char(8722) ' %g dB'], rel_ref, rel_db);
            end
        end
        % Display SNR cutoff (side-panel spinner), the producer's exact
        % predicate, applied before the selection — raising it thins a day's
        % run or moves the day to another eligible run (same semantics as
        % re-running compare_sat_candidates at the higher threshold). The
        % title notes the cutoff only when it differs from
        % the validated configured start (state-based, never keyed to how many
        % rows a given range lost). snr_ok is false for products without
        % snr_db (spinner disabled in callbacks).
        snr_cut = S.sp_snrcut.Value;
        [~, snr_ok, k_snr] = V.U.snrcut_apply(C0, snr_cut);
        snr_note = '';
        if snr_ok && snr_cut ~= V.U.snrcut_start(V.cfg)
            snr_note = sprintf([' ' char(8212) ' SNR ' char(8805) ' %g dB'], snr_cut);
        end

        % Selection (cand_select). Plain: rows in the date range; a kept row
        % whose phase is NaN still counts in n but draws no point. Daily
        % capture nearest: every contributor (row with a finite displayed
        % phase) of the run nearest each target day's target instant, among
        % runs keeping >= Min captures/run contributors, collapsed below to one
        % run-median point per day; days with no eligible run within
        % TOD_WINDOW drop. The date range selects target days, so a run just
        % outside it may serve a target day inside it.
        TOD_WINDOW = hours(1);
        tod_on = S.cb_tod.Value;
        tgt = duration(NaN, 0, 0);
        if tod_on
            [tgt, okt] = V.U.parse_tod(S.ef_tod.Value);
            if ~okt
                show_msg('Enter time as H, HHMM, or HH:MM (e.g. 0600).');
                return;
            end
        end
        min_n = S.sp_minrun.Value;
        select = @(mask, n_min) cand_select(V.U, tc0, run_all, mask, tod_on, ...
                                            t0, t1, tgt, TOD_WINDOW, n_min);
        keep = k_ovf & k_rel & k_snr;
        if tod_on
            keep = keep & isfinite(y_all);
        end
        [ix, tday] = select(keep, min_n);
        if isempty(ix)
            % Name the stage that emptied the display: re-run the selection
            % with the active stages enabled cumulatively in pipeline order
            % and report the first one that leaves nothing.
            if tod_on
                win_msg = ['No collection run within ' char(177) '1 h of ' ...
                           char(tgt, 'hh:mm') ' in the selected date range.'];
            else
                win_msg = 'No candidate rows in the selected date range.';
            end
            masks = {true(height(C0), 1)};
            msgs  = {win_msg};
            if ovf_on
                masks{end+1} = masks{end} & k_ovf;
                msgs{end+1}  = 'Captures exist there, but the overflow filter removed them.';
            end
            if rel_on
                masks{end+1} = masks{end} & k_rel;
                msgs{end+1}  = sprintf(['Captures exist there, but none have SNR ' ...
                    char(8805) ' their run''s %s ' char(8722) ' %g dB.'], rel_ref, rel_db);
            end
            if snr_ok
                masks{end+1} = masks{end} & k_snr;
                msgs{end+1}  = sprintf(['Captures exist there, but none with valid ' ...
                    'SNR ' char(8805) ' %g dB.'], snr_cut);
            end
            n_min = ones(1, numel(masks));
            if tod_on
                masks{end+1} = masks{end} & isfinite(y_all);
                n_min(end+1) = 1;
                msgs{end+1}  = ['Captures pass the filters there, but none has a ' ...
                                'displayable phase (e.g. no chain-cal match).'];
                masks{end+1} = masks{end};
                n_min(end+1) = min_n;
                msgs{end+1}  = sprintf(['No run there keeps ' char(8805) ' %d ' ...
                    'captures with a displayable phase after the filters ' ...
                    '(Min captures/run).'], min_n);
            end
            counts = zeros(1, numel(masks));
            for k = 1:numel(masks)
                counts(k) = numel(select(masks{k}, n_min(k)));
            end
            show_msg(V.U.empty_stage_msg(counts, msgs, win_msg));
            return;
        end
        TC   = C0(ix, :);
        y_ph = y_all(ix);
        % base_names of the displayed captures (every run contributor under the
        % daily filter), for the L2 theta lookup that sets the theory fringe
        % rate.
        bn_shown = strings(0, 1);
        if ismember('base_name', C0.Properties.VariableNames)
            bn_shown = string(TC.base_name);
        end
        tod_note  = '';
        n_ovf_med = 0;
        if tod_on
            % One point per day: the circular median of the contributors'
            % displayed phase (circ_median_grp), at the contributors' time
            % midpoint (the aggregate group-midpoint rule) with their median
            % SNR. The collapsed table carries only timestamp and snr_db;
            % contributor provenance (overflow count, theta base_names) is kept
            % separately. Every contributor has a finite phase, so the overflow
            % count is a contribution count.
            [~, ~, dg] = unique(tday);
            [y_ph, n_con] = V.U.circ_median_grp(y_ph, dg);
            t_mid = splitapply(@(x) min(x) + (max(x) - min(x)) / 2, tcol(TC), dg);
            if V.U.snrcut_usable(TC)
                snr_med = splitapply(@(x) median(x, 'omitnan'), TC.snr_db, dg);
            else
                snr_med = nan(numel(t_mid), 1);
            end
            if ~ovf_on
                n_ovf_med = sum(V.U.ovf_mask(TC, S.OVF));
            end
            TC = table(t_mid, snr_med, 'VariableNames', {'timestamp', 'snr_db'});
            tod_note = sprintf([' ' char(8212) ' daily run median @ %s (%d captures)'], ...
                               char(tgt, 'hh:mm'), sum(n_con));
        end
        % Unwrapped views: unwrap the DISPLAYED samples only (after the
        % date-range / SNR / overflow selection and, under the daily filter,
        % after the per-day collapse), with chain-cal already applied row-wise.
        % Changing any filter re-unwraps the series and can re-anchor it or
        % change branches; under the daily filter the unwrap runs at ~24 h
        % spacing, so a day-to-day phase change > 180° aliases by n*360°.
        if is_unwrap
            y_ph = V.U.unwrap_deg(tcol(TC), y_ph);
        end
        agg = S.dd_agg.Value;
        % Overflow marking policy (exclusion off): red per-point marks only
        % under Raw captures; aggregated modes note the included count in
        % the title instead, so aggregate views never draw non-aggregate
        % points or stretch the unwrapped auto y-limits. ovf_m is the
        % CONTRIBUTION mask — membership AND a finite displayed value: a
        % NaN row (e.g. an unmatched chain-cal join) draws nothing and
        % feeds no aggregate, so it must not create a legend entry or
        % count in the title note. Daily run-median points are aggregates too:
        % they take no marks, and the note counts the flagged contributors.
        if ovf_on || tod_on
            ovf_m = false(height(TC), 1);
        else
            ovf_m = V.U.ovf_mask(TC, S.OVF) & isfinite(y_ph);
        end
        mark_ovf = any(ovf_m) && strcmp(agg, 'Raw captures');
        if any(ovf_m) && ~strcmp(agg, 'Raw captures')
            ovf_note = sprintf([' ' char(8212) ' %d overflow included'], sum(ovf_m));
        end
        if n_ovf_med > 0
            ovf_note = sprintf([' ' char(8212) ' %d overflow included'], n_ovf_med);
        end
        % '' unless filters active
        phase_label = [phase_label tod_note rel_note snr_note ovf_note];
        % Unwrapped phase is a linear quantity — circular stats would
        % re-wrap it. Aggregated std then measures the temporal spread of a
        % trending cumulative phase, not estimator uncertainty.
        if is_unwrap, ph_kind = 'lin'; else, ph_kind = 'phase'; end
        % Weather rows in range (depth + temperatures share this table). Each
        % overlay is gated by its checkbox AND the presence of finite data.
        if ~isempty(S.WX)
            TW = S.WX(tcol(S.WX) >= t0 & tcol(S.WX) < t1, :);
        else
            TW = table();
        end
        has_col = @(c) ~isempty(TW) && ismember(c, TW.Properties.VariableNames);
        has_wx_col = @(c) ~isempty(S.WX) && ismember(c, S.WX.Properties.VariableNames);
        show_dep = S.cb_depth.Value && has_col('depth_m')  && any(isfinite(TW.depth_m));
        show_swe = S.cb_swe.Value   && has_col('swe_mm')  && any(isfinite(TW.swe_mm));
        show_air = S.cb_airtc.Value && has_col('airtc_c') && any(isfinite(TW.airtc_c));
        show_tmp = S.cb_tempc.Value && has_col('temp_c')  && any(isfinite(TW.temp_c));
        % The request to show a thermograph is a UI question; whether data
        % exists is a separate one. Keeping them apart means the subplot still
        % appears (with a reason) when the range-clipped table is empty, and
        % lets nearest mode match against the FULL weather table.
        want_snowtemp = S.cb_snowtemp.Value && startsWith(kind, 'L2: Candidates');
        snowtemp_nearest = want_snowtemp && S.cb_tod.Value && ...
            S.cb_snowtemp_nearest.Value;
        show_snowtemp = want_snowtemp;
        DTC = struct('ok', false, 'why', '', 't', [], 'height_cm', [], ...
                     'temp_c', [], 'sensor_h', [], 'ground_row', false);
        SNB = struct('on', snowtemp_nearest, 't_cap', datetime.empty(0, 1), ...
                     'cols', {{}}, 'height_cm', []);
        if want_snowtemp && ~snowtemp_nearest
            if ~(has_col('dtc_c') && has_col('depth_m'))
                DTC.why = 'No weather records with DTC and snow depth in this date range.';
            else
                DTC = V.U.dtc_thermograph(tcol(TW), TW.depth_m, TW.dtc_c, V.cfg);
            end
        elseif snowtemp_nearest
            % Nearest mode: match kept captures against the full weather table
            % so a capture just outside the range still finds its observation,
            % and only among profiles that are actually renderable.
            % Schema and emptiness are distinct failures: a typed but empty
            % table has the columns and still cannot supply a profile.
            wx_names = {};
            if istable(S.WX), wx_names = S.WX.Properties.VariableNames; end
            wx_schema_ok = all(ismember({'dtc_c', 'depth_m'}, wx_names));
            if ~wx_schema_ok
                DTC.why = 'Weather table has no DTC or snow-depth columns.';
            elseif height(S.WX) == 0
                DTC.why = 'Weather table is empty — no DTC profiles to match.';
            else
                rok = V.U.dtc_renderable(S.WX.depth_m, S.WX.dtc_c, V.cfg);
                if ~any(rok)
                    DTC.why = 'No renderable DTC snow-temperature profiles in the weather record.';
                else
                    t_cap = tcol(TC);
                    wxi = V.U.nearest_wx_idx(t_cap, tcol(S.WX), rok, ...
                        minutes(S.SNOWTEMP_NEAREST_WINDOW_MIN));
                    hit = wxi > 0;
                    if ~any(hit)
                        DTC.why = sprintf( ...
                            'No kept capture has a DTC profile within %d min.', ...
                            S.SNOWTEMP_NEAREST_WINDOW_MIN);
                    else
                        % One band per kept capture (no dedup — two captures may
                        % legitimately share the closest observation), shaped one
                        % row at a time so masking/bracketing is identical to the
                        % continuous field. Bands sit at CAPTURE times.
                        SNB = V.U.snowtemp_nearest_bands( ...
                            t_cap(hit), wxi(hit), S.WX, V.cfg);
                        if isempty(SNB.cols)
                            DTC.why = 'Matched DTC profiles could not be shaped.';
                        else
                            SNB.on = true;
                            DTC.ok = true;
                            DTC.height_cm = SNB.height_cm;
                            DTC.ground_row = SNB.ground_row;
                        end
                    end
                end
            end
        end
        % AboveFreezing swaps the ticked temperature LINES for one orange
        % indicator layer — no temperature ruler axes then.
        abvfrz = S.cb_abvfrz.Value;
        abvfrz_nearest = abvfrz && S.cb_tod.Value && ...
            S.cb_abvfrz_nearest.Value && startsWith(kind, 'L2: Candidates');
        % Temperature series the Nearest mode can match: ticked, present,
        % and holding at least one finite sample in the full weather record.
        nearest_cols = {'airtc_c', 'temp_c'};
        nearest_ok = [S.cb_airtc.Value, S.cb_tempc.Value] & ...
            cellfun(@(c) has_wx_col(c) && any(isfinite(S.WX.(c))), nearest_cols);
        want_temp = (show_air || show_tmp) && t1 > t0 && ~abvfrz;
        % Depth and temperature always plot at raw 15-min resolution; the agg
        % dropdown only applies to the phase line.
        agg_wx = 'Raw captures';
        % Hour-of-day coloring predicate (also gates the checkbox Enable in
        % the callbacks) — needed BEFORE axes creation because the hour bar
        % reserves a bottom strip in the geometry plan.
        hour_on = S.cb_hourcolor.Value && ~S.cb_tod.Value && ...
                  any(strcmp(agg, {'Raw captures', 'Per-run mean'}));
        % Color-by-SNR shares the single reserved colorbar strip with hour
        % coloring; the controls are mutually exclusive, and hour wins if a
        % stale state has both. snr_ok (not snrcut_usable) is the gate: it
        % proves snrcut_apply ran with a valid cutoff, which is what pins the
        % color floor to the cutoff actually applied.
        snr_on = S.cb_snrcolor.Value && ~hour_on && snr_ok;

        % Fixed-position axes (not tiledlayout) so every overlay is placed
        % deterministically — no mid-render drawnow, no reading of dynamic
        % axes limits/position. wx_axes_plan owns the geometry: right-ruler
        % ownership (depth in meters when shown, else SWE in mm), the SWE
        % overlay slot when both series are shown, the temperature slot,
        % and the manual point-color colorbar strip (hour or SNR).
        color_on = hour_on || snr_on;
        % Soil moisture overlays the SnowTemp axes, so it only draws when that
        % subplot is up. The render re-checks the callbacks' Enable predicate,
        % which keeps a checked-but-disabled box inert.
        soil_on = S.cb_soilvwc.Value && show_snowtemp && ...
                  V.U.soil_usable(S.WX, V.cfg) && has_col('soil_vwc') && ...
                  any(isfinite(TW.soil_vwc(:)));
        P = V.U.wx_axes_plan(show_dep, show_swe, want_temp, color_on, ...
                             soil_on, show_snowtemp);
        ax_pos = P.ax_pos;
        if show_snowtemp
            if color_on
                ax_pos = [ax_pos(1) 0.45 ax_pos(3) 0.48];
                dtc_pos = [ax_pos(1) 0.19 ax_pos(3) 0.18];
            else
                ax_pos = [ax_pos(1) 0.43 ax_pos(3) 0.50];
                dtc_pos = [ax_pos(1) 0.13 ax_pos(3) 0.22];
            end
        end
        ax  = axes(S.panel, 'Position', ax_pos);
        hold(ax, 'on');   % depth + legend proxies share ax's right side
        leg = {};  lh = gobjects(0);   % legend labels + handles, built as drawn
        % Style-scale accumulators (Line x / Pt x spinners): every handle
        % drawn as a line joins st_lines, phase-marker handles st_pts, and
        % hour-color dots st_dots; style_apply multiplies their base
        % styles ONCE after all drawing (both axes), before the legend.
        st_lines = gobjects(0);  st_pts = gobjects(0);  st_dots = gobjects(0);
        % Left axis: phase (wrapped circular, as collected)
        yyaxis(ax, 'left');
        h_phase = plot_series(ax, tcol(TC), y_ph, agg, ph_kind);
        % aggregate drops nonfinite rows, so a selection whose displayed phase
        % is entirely NaN/Inf leaves plot_series nothing to draw and MATLAB
        % returns a ZERO-ELEMENT handle. Every property write and accumulator
        % append below is skipped in that case (dot-assignment on an empty
        % handle errors); the weather overlays and SnowTemp subplot still draw.
        has_phase = isscalar(h_phase);
        if has_phase
            if S.cb_tod.Value
                % Daily-filter points read better slightly larger (works on
                % both the raw Line and the aggregated ErrorBar handle).
                h_phase.MarkerSize = h_phase.MarkerSize + 2;
            end
            % phaseLine governs the connecting line in EVERY agg mode (both
            % handle types): unchecked = markers only, checked = joined. Note a
            % joined line bridges NaN samples and long capture gaps (aggregate
            % drops nonfinite rows) and, on the wrapped views, draws jump
            % segments at ±180° wraps.
            if S.cb_phline.Value
                h_phase.LineStyle = '-';
            else
                h_phase.LineStyle = 'none';
            end
            lh(end+1) = h_phase;
            st_pts(end+1) = h_phase;    % markers scale by Pt x (incl. phaseLine)
            st_lines(end+1) = h_phase;  % the joined phaseLine scales by Line x
        end
        % Hour-of-day coloring (hour_on computed with the geometry plan, a
        % checked-but-disabled box draws nothing). Colors derive from the
        % SAME aggregate the displayed points use (Raw captures / Per-run
        % mean keep hour identity via the group-midpoint timestamp); the
        % plot_series handle keeps its phaseLine line / error bars but
        % hides its own markers so the colored scatter reads.
        % Both coloring branches rebind the legend's Phase entry to their
        % scatter, so both need the phase handle to exist. With no finite
        % displayed phase there is nothing to color anyway.
        if hour_on && has_phase
            [ta_h, ya_h] = M.aggregate(tcol(TC), y_ph, agg, ph_kind);
            h_phase.Marker = 'none';
            hsc = scatter(ax, ta_h, ya_h, 36, V.U.hour_bins(ta_h) + 0.5, 'filled');
            colormap(ax, hsv(24));           % cyclic map for a cyclic hour
            clim(ax, [0 24]);
            hcb = colorbar(ax, 'southoutside');
            % Pin the bar to the plan's reserved strip: setting Position
            % switches the colorbar to manual layout, and restoring ax_pos
            % undoes the auto-shrink — otherwise later overlay axes (built
            % from ax_pos) would misalign with the shrunken ax.
            hcb.Position = P.cb_pos;
            ax.Position = ax_pos;
            hcb.Ticks = (0:4:20) + 0.5;      % bin centers — there is no hour 24
            hcb.TickLabels = compose('%d', 0:4:20);
            hcb.Label.String = 'nearest hour (capture timebase)';
            lh(end) = hsc;                   % legend binds the colored points
            st_dots(end+1) = hsc;            % dot area scales by (Pt x)^2
        elseif snr_on && has_phase
            % Phase and SNR must summarize the SAME captures: aggregate()
            % drops non-finite y BEFORE grouping, so aggregating them
            % separately can change both group membership and the group
            % midpoint (a retained row may carry finite SNR with a
            % non-finite displayed phase). Mask jointly, then aggregate, and
            % draw nothing if the two groupings still disagree.
            keep_c = isfinite(y_ph) & isfinite(TC.snr_db);
            t_c    = tcol(TC);
            [ta_s, ya_s]  = M.aggregate(t_c(keep_c), y_ph(keep_c),      agg, ph_kind);
            [tb_s, snr_a] = M.aggregate(t_c(keep_c), TC.snr_db(keep_c), agg, 'db');
            fin = snr_a(isfinite(snr_a));
            if ~isempty(fin) && isequal(size(ta_s), size(tb_s)) && isequaln(ta_s, tb_s)
                h_phase.Marker = 'none';
                hsc = scatter(ax, ta_s, ya_s, 36, snr_a, 'filled');
                colormap(ax, parula);        % sequential — SNR has no meaningful zero
                % Floor pinned to the cutoff actually applied, so "darkest =
                % at threshold" reads the same in every date range; only the
                % top floats. snr_cut is valid here because snr_ok gates snr_on.
                lo = snr_cut;
                hi = max(fin);
                if hi <= lo, hi = lo + 1; end   % degenerate / single-value guard
                clim(ax, [lo hi]);
                hcb = colorbar(ax, 'southoutside');
                hcb.Position = P.cb_pos;        % same reserved strip as hour color
                ax.Position = ax_pos;
                hcb.Label.String = 'SNR [dB]';
                lh(end) = hsc;                  % legend binds the colored points
                st_dots(end+1) = hsc;           % dot area scales by (Pt x)^2
            end
        end
        if is_unwrap
            % Cumulative over the shown samples; auto limits.
            ylabel(ax, 'Unwrapped phase (deg)');
        else
            ylabel(ax, 'Phase (deg)');
            ylim(ax, [-180 180]);  yticks(ax, -180:90:180);
        end
        % Paired with the lh append above: skipped together when the phase
        % handle is empty, so lh and leg stay the same length.
        if has_phase
            leg{end+1} = 'Phase';
        end
        % Overflow marks (exclusion off, Raw captures only): red points at
        % the flagged captures' displayed values — exactly what those rows
        % contribute to the series (post chain-cal/unwrap). Marker-only
        % handle on the still-active LEFT axis, drawn after the phase/hour
        % handles so it overpaints them; appended after the completed
        % Phase handle/label pair so lh and leg stay aligned; markers
        % scale with Pt x (st_pts only — no line, no scatter dots).
        % Marker size/shape are copied from the phase handle, so an empty one
        % falls back to the plain defaults.
        if mark_ovf
            mk    = 'o';
            mk_sz = 6;
            if has_phase
                mk_sz = h_phase.MarkerSize;
                if ~strcmp(h_phase.Marker, 'none')  % hour coloring hides markers
                    mk = h_phase.Marker;
                end
            end
            t_TC = tcol(TC);
            h_ovf = plot(ax, t_TC(ovf_m), y_ph(ovf_m), ...
                         'LineStyle', 'none', 'Marker', mk, ...
                         'MarkerSize', mk_sz, ...
                         'Color', [0.850 0.100 0.100], ...
                         'MarkerFaceColor', [0.850 0.100 0.100]);
            lh(end+1) = h_ovf;
            leg{end+1} = 'Overflow';
            st_pts(end+1) = h_ovf;
        end
        % AboveFreezing wet-snow indicator. Nearest mode draws thick
        % collection-time rules where ANY ticked sensor's closest finite
        % observation is warm (each sensor matched independently). Normal
        % mode remains one band layer over times ANY ticked sensor is warm;
        % invalid samples and long station gaps split bands (freeze_spans).
        if abvfrz_nearest
            if any(nearest_ok)
                % Match the full weather table so a kept capture just outside
                % a target-day range can still use its nearby observation.
                match_window = minutes(S.ABOVE_FREEZING_NEAREST_WINDOW_MIN);
                warm = false(height(TC), 1);
                for k = find(nearest_ok)
                    wk = V.U.nearest_above_freezing( ...
                        tcol(TC), tcol(S.WX), S.WX.(nearest_cols{k}), ...
                        match_window, S.ABOVE_FREEZING_THRESHOLD_C);
                    warm = warm | wk(:);
                end
                if any(warm)
                    t_TC = tcol(TC);
                    % Layer 'bottom' (xline defaults to 'top') keeps the
                    % rules behind the markers they annotate — a kept
                    % capture plots at exactly the rule's x position.
                    hv = xline(ax, t_TC(warm), '-', ...
                               'Color', [1.0 0.55 0.10], ...
                               'LineWidth', S.sp_abvfrz_nearest_linew.Value, ...
                               'Layer', 'bottom');
                    % Deliberately outside st_lines: the dedicated Nearest
                    % width spinner, rather than the generic Line x style
                    % multiplier, owns these collection-time rule widths.
                    lh(end+1) = hv(1);
                    wxlab_n = V.U.wx_temp_labels(V.cfg);
                    leg{end+1} = sprintf('%s > %g%cC (nearest)', ...
                        strrep(strjoin(wxlab_n(nearest_ok), ' / '), '_', '\_'), ...
                        S.ABOVE_FREEZING_THRESHOLD_C, char(176));
                end
            end
        elseif abvfrz && (show_air || show_tmp)
            cols = [];
            if show_air, cols = [cols, TW.airtc_c]; end
            if show_tmp, cols = [cols, TW.temp_c];  end
            sp = V.U.freeze_spans(tcol(TW), max(cols, [], 2, 'omitnan'));
            if ~isempty(sp)
                hr = xregion(ax, sp(:, 1), sp(:, 2), ...
                             'FaceColor', [1.0 0.55 0.10], 'FaceAlpha', 0.18, ...
                             'Layer', 'bottom');
                lh(end+1) = hr(1);
                leg{end+1} = ['Air Temp > 0' char(176) 'C'];
            end
        end
        % Right axis: independent rulers per series (each keeps its own
        % units). SNOdar depth (red, METERS) owns the yyaxis ruler whenever
        % shown; snow-scale SWE (teal, MILLIMETERS) owns it only when depth
        % is off and otherwise moves to its own overlay axes in the inner
        % reserved slot (built beside the temperature overlay below).
        % Per-series label/color/ylim come from wx_axis_cfg (pad is
        % unit-aware: 0.1 m vs 100 mm).
        swe_ta = []; swe_pl = [];
        if ~strcmp(P.right, 'none')
            yyaxis(ax, 'right');
            own_vals = [];
            if show_dep
                [ta, ya] = M.aggregate(tcol(TW), TW.depth_m, agg_wx, 'lin');
                own_vals = ya;                      % depth owns the ruler
                lh(end+1) = plot(ax, ta, ya, 'r-', 'LineWidth', 0.5);
                st_lines(end+1) = lh(end);
                leg{end+1} = 'SNOdar depth';
            end
            if show_swe
                [ta, ya] = M.aggregate(tcol(TW), TW.swe_mm, agg_wx, 'lin');
                if P.swe_ovl
                    % Real SWE line lives on its overlay axes below; the
                    % legend (parented to ax) binds a matching proxy.
                    swe_ta = ta;  swe_pl = ya;
                    lh(end+1) = plot(ax, [t0 t0], [NaN NaN], '-', ...
                                     'Color', [0.00 0.60 0.45], 'LineWidth', 0.5);
                else
                    own_vals = ya;                  % SWE owns the ruler
                    lh(end+1) = plot(ax, ta, ya, '-', ...
                                     'Color', [0.00 0.60 0.45], 'LineWidth', 0.5);
                end
                st_lines(end+1) = lh(end);
                leg{end+1} = 'SWE';
            end
            Ro = V.U.wx_axis_cfg(P.right, own_vals);
            ylabel(ax, Ro.label);
            if isfinite(Ro.ymax), ylim(ax, [0, Ro.ymax * 1.1 + Ro.pad]); end
            ax.YAxis(2).Color = Ro.color;
            yyaxis(ax, 'left');   % restore left as active for title/labels
        end
        % yyaxis mode always draws a right ruler; hide it when nothing is
        % plotted on it (depth and SWE both off) so the figure has no bare
        % 0-1 axis on the right.
        ax.YAxis(2).Visible = matlab.lang.OnOffSwitchState(~strcmp(P.right, 'none'));

        % Theoretical phase-from-SWE overlay (LEFT phase axis — active again
        % here; raw 15-min curve in EVERY agg mode, never aggregated; drawn
        % only while the SWE overlay is shown). Fringe rate from the
        % confirmed satellite geometry: theta_inc = 90 - mean elevation of
        % the L2 rows matched to the displayed candidates (every daily run
        % contributor) by base_name
        % (fallback: finite L2 rows in range; none -> unavailable, drawn as
        % nothing). Anchoring/availability live in the pure theory_overlay
        % helper; the legend names the active mm-per-2pi rate.
        % Geometry-computed fringe rate and the auto/manual field latch
        % run on EVERY family render (not only when theory is checked) so
        % the mm/2pi field shows the actual auto value instead of a
        % placeholder. The latch never changes auto/manual ownership (owned
        % by on_fringe_edit) and passes the UNROUNDED auto rate to the
        % overlay — display rounding must not change the physics.
        th = NaN;
        if ~isempty(S.L2) && all(ismember({'base_name', 'theta_deg'}, ...
                                          S.L2.Properties.VariableNames))
            [tf_m, loc] = ismember(bn_shown, string(S.L2.base_name));
            thv = S.L2.theta_deg(loc(tf_m));
            thv = thv(isfinite(thv));
            if isempty(thv)
                L2r = S.L2(tcol(S.L2) >= t0 & tcol(S.L2) < t1, :);
                thv = L2r.theta_deg(isfinite(L2r.theta_deg));
            end
            if ~isempty(thv), th = mean(thv, 'omitnan'); end
        end
        A = V.U.fringe_latch(S.ef_fringe.Value, S.ef_fringe.UserData, ...
                             V.U.swe_per_fringe_mm(V.cfg.freq_hz, 90 - th));
        S.ef_fringe.Value = A.text;
        S.ef_fringe.UserData = A.ud;
        fringe = A.mm;
        if S.cb_theory.Value && show_swe
            if strcmp(S.dd_thanchor.Value, 'First shown')
                anch = 'first';
            else
                anch = 'swe0';
            end
            % Unwrapped views draw the theory curve continuous across
            % fringes (wrap_out false); wrapped views keep the ±180 wrap.
            O = V.U.theory_overlay(tcol(TC), y_ph, tcol(S.WX), S.WX.swe_mm, ...
                                   anch, fringe, ~is_unwrap);
            if O.ok
                mrng = O.t >= t0 & O.t < t1;
                lh(end+1) = plot(ax, O.t(mrng), O.phi_deg(mrng), '--', ...
                                 'Color', [0.35 0.35 0.35], 'LineWidth', 1);
                st_lines(end+1) = lh(end);
                % TeX \pi; paper-sign/anchor caveats live in the help text.
                leg{end+1} = sprintf('theoretical (%.0f mm/2\\pi)', fringe);
            end
        end
        if t1 > t0, xlim(ax, [t0 t1]); end

        % Third y-axis: weather-station temperature (toggleable lines). The
        % overlay axes is wider than ax to the right, with its XLim stretched
        % by the same ratio so the [t0,t1] data stays time-aligned with ax
        % while the temperature ruler sits in the reserved right margin.
        % SWE overlay axes — SWE shares no scale with depth, so when both
        % are shown SWE draws on its own transparent axes: wider than ax to
        % the right with XLim stretched by the same ratio, keeping [t0,t1]
        % data time-aligned while the teal mm ruler sits in the INNER
        % reserved slot (temperatures take the outer slot).
        % (Nonempty guard: the first datetime plot is what converts the
        % fresh axes' numeric x-ruler, so the stretch xlim needs data.)
        if P.swe_ovl && t1 > t0 && ~isempty(swe_ta)
            ax_swe = axes(S.panel, 'Position', ...
                          [ax_pos(1) ax_pos(2) P.swe_w ax_pos(4)], ...
                          'Color', 'none', 'YAxisLocation', 'right', ...
                          'XTick', [], 'Box', 'off', 'HitTest', 'off', ...
                          'PickableParts', 'none');
            hold(ax_swe, 'on');
            Rs = V.U.wx_axis_cfg('swe', swe_pl);
            st_lines(end+1) = plot(ax_swe, swe_ta, swe_pl, '-', ...
                                   'Color', Rs.color, 'LineWidth', 0.5);
            xlim(ax_swe, [t0, t0 + (t1 - t0) * (P.swe_w / ax_pos(3))]);
            if isfinite(Rs.ymax), ylim(ax_swe, [0, Rs.ymax * 1.1 + Rs.pad]); end
            ylabel(ax_swe, Rs.label);
            ax_swe.YColor = Rs.color;
        end

        if want_temp
            tmp_w = P.tmp_w;
            axT = axes(S.panel, 'Position', [ax_pos(1) ax_pos(2) tmp_w ax_pos(4)], ...
                       'Color', 'none', 'YAxisLocation', 'right', 'XTick', [], ...
                       'Box', 'off', 'HitTest', 'off', 'PickableParts', 'none');
            hold(axT, 'on');
            c_air = [0.17 0.63 0.17];  c_tmp = [0.49 0.18 0.56];
            % Legend names come from the same per-site source as the row-1
            % checkbox labels (wx_temp_labels); underscores TeX-escaped for
            % the legend's tex interpreter.
            wxlab = V.U.wx_temp_labels(V.cfg);
            esc = @(s) strrep(s, '_', '\_');
            % Real lines live on axT; the legend (parented to ax) uses
            % invisible proxy lines on ax so it never references axT.
            if show_air
                [tt, yy] = M.aggregate(tcol(TW), TW.airtc_c, agg_wx, 'lin');
                st_lines(end+1) = plot(axT, tt, yy, '-', 'Color', c_air, ...
                                       'LineWidth', 1);
                lh(end+1) = plot(ax, [t0 t0], [NaN NaN], '-', 'Color', c_air, 'LineWidth', 1);
                st_lines(end+1) = lh(end);   % proxy width matches the real line
                leg{end+1} = esc(wxlab{1});
            end
            if show_tmp
                [tt, yy] = M.aggregate(tcol(TW), TW.temp_c, agg_wx, 'lin');
                st_lines(end+1) = plot(axT, tt, yy, '-', 'Color', c_tmp, ...
                                       'LineWidth', 1);
                lh(end+1) = plot(ax, [t0 t0], [NaN NaN], '-', 'Color', c_tmp, 'LineWidth', 1);
                st_lines(end+1) = lh(end);   % proxy width matches the real line
                leg{end+1} = esc(wxlab{2});
            end
            xlim(axT, [t0, t0 + (t1 - t0) * (tmp_w / ax_pos(3))]);
            % 0 degC melt-freeze threshold — a drawn line, so it scales too
            st_lines(end+1) = yline(axT, 0, ':', 'Color', [0.3 0.3 0.3], ...
                                    'LineWidth', 0.5);
            ylabel(axT, 'Temperature (\circC)');
            axT.YColor = [0.2 0.2 0.2];
        end

        % Line x / Pt x spinners: multiply the product base styles once,
        % across all axes (ax + overlays), after the TOD marker bump and
        % before the legend binds its swatches.
        V.U.style_apply(V.U.style_factors(S.sp_linew.Value, S.sp_ptsz.Value), ...
                        st_lines, st_pts, st_dots);

        title(ax, phase_label);
        legend(lh, leg, 'Location', 'best');
        grid(ax, 'on');
        xlabel(ax, 'Date');
        if show_snowtemp
            ax.XTickLabel = [];
            % Tagged so tests and export code can find the thermograph without
            % guessing at axes order.
            axD = axes(S.panel, 'Position', dtc_pos, 'Tag', 'soop_dtc');
            if DTC.ok
                hold(axD, 'on');
                if SNB.on
                    % One two-column surface per profile. Separate objects (not
                    % one surface with NaN separators) mean no face can bridge
                    % between days regardless of renderer, and a single matched
                    % profile still produces one face. Width is in pixels, so
                    % bands stay visible on a season-long axis.
                    try
                        pp = getpixelposition(axD, true);
                        ax_px = pp(3);
                    catch
                        ax_px = 0;   % band_halfwidth falls back on a bad width
                    end
                    half = V.U.band_halfwidth(t0, t1, ax_px, ...
                        S.SNOWTEMP_NEAREST_BAND_PX);
                    for bk = 1:numel(SNB.cols)
                        c = SNB.cols{bk};
                        cd = [c.temp_c, c.temp_c];
                        surface(axD, [c.t - half, c.t + half], c.height_cm, ...
                            zeros(size(cd)), cd, ...
                            'EdgeColor', 'none', 'FaceColor', 'interp');
                    end
                else
                    % Flat ZData with temperature as CData: the field is drawn in
                    % the z=0 plane so the snow-surface and ground lines above it
                    % are never occluded by warm (z>0) parts of the pack.
                    surface(axD, DTC.t, DTC.height_cm, ...
                        zeros(size(DTC.temp_c)), DTC.temp_c, ...
                        'EdgeColor', 'none', 'FaceColor', 'interp');
                end
                plot(axD, tcol(TW), 100 * TW.depth_m, 'k-', 'LineWidth', 1);
                if DTC.ground_row
                    % Ground surface separates the snowpack from the buried
                    % soil sensors plotted at negative heights.
                    yline(axD, 0, '-', 'Color', [0.35 0.20 0.05], ...
                          'LineWidth', 1.2, 'Layer', 'top');
                end
                colormap(axD, V.U.dtc_colormap());
                % Side-panel color-scale bounds. dtc_colormap() has no built-in
                % anchor at 0 C, so where freezing lands on the ramp follows
                % these limits: the default top just above 0 C is what puts
                % melting-point snow at the red end.
                clim(axD, V.U.dtc_clim(S.sp_dtc_lo.Value, S.sp_dtc_hi.Value, ...
                                       S.DTC_CLIM_DEFAULT_C));
                cbD = colorbar(axD, 'eastoutside');
                cbD.Label.String = 'Snow temperature [\circC]';
                % Gap widens to clear the soil-moisture ruler when that overlay
                % claims the slot immediately right of this axes.
                cbD.Position = [dtc_pos(1) + dtc_pos(3) + P.dtc_cb_gap, ...
                                dtc_pos(2), 0.015, dtc_pos(4)];
                axD.Position = dtc_pos;
                ylabel(axD, 'Height Above Ground [cm]');
                % Upper limit follows the DISPLAYED RANGE's depth extent, not
                % just the drawn profiles, so the scale does not jump when the
                % Nearest modifier is toggled. Extended if a matched profile
                % sits above it (a capture matched just outside the range).
                y_hi = max(DTC.height_cm);
                if has_col('depth_m')
                    d_rng = 100 * TW.depth_m(isfinite(TW.depth_m));
                    if ~isempty(d_rng)
                        y_hi = max(y_hi, max(d_rng));
                    end
                end
                ylim(axD, [min(DTC.height_cm) y_hi]);
                grid(axD, 'on');
            else
                % Anchor a datetime x-ruler before the message: nothing
                % datetime-valued is drawn on this path, so the axes would
                % otherwise keep a numeric ruler and reject the datetime xlim
                % below. Invisible and NaN-valued, so it adds no marks.
                plot(axD, [t0 t1], [NaN NaN], 'LineStyle', 'none');
                text(axD, 0.5, 0.5, ['SnowTemp unavailable: ' DTC.why], ...
                    'Units', 'normalized', 'HorizontalAlignment', 'center', ...
                    'Interpreter', 'none');
                ylabel(axD, 'Height Above Ground [cm]');
                ylim(axD, [0 1]);
            end
            xlim(axD, [t0 t1]);
            xlabel(axD, 'Date');
            linkaxes([ax axD], 'x');
            if soil_on
                % SoilVUE volumetric water content (m^3/m^3) on a transparent
                % overlay of the thermograph axes: one line per configured rod
                % position, labelled by depth BELOW GROUND (rod position minus
                % the surface offset). Created after axD so the opaque
                % thermograph cannot paint over it. Same wider-axes/stretched-
                % XLim trick as the SWE and temperature overlays — the brown
                % VWC ruler sits in its own reserved slot while [t0,t1] stays
                % time-aligned with the thermograph beneath.
                G  = V.U.soil_geometry(V.cfg);
                % Tagged so tests and export code can find the overlay without
                % guessing at axes order.
                axV = axes(S.panel, 'Position', ...
                           [dtc_pos(1) dtc_pos(2) P.soil_w dtc_pos(4)], ...
                           'Color', 'none', 'YAxisLocation', 'right', ...
                           'XTick', [], 'Box', 'off', 'HitTest', 'off', ...
                           'PickableParts', 'none', 'Tag', 'soop_soil_vwc');
                hold(axV, 'on');
                sl  = gobjects(0);
                slg = {};
                vmax = 0;
                for sk = 1:numel(G.rod_cm)
                    [ts_k, vs_k] = M.aggregate(tcol(TW), TW.soil_vwc(:, sk), ...
                                               agg_wx, 'lin');
                    if isempty(ts_k), continue; end
                    % Line style is redundant with color so depth stays
                    % readable in grayscale print and to color-blind viewers.
                    % Non-pickable like the axes: this overlay is a readout,
                    % never a click target over the thermograph beneath.
                    sl(end+1) = plot(axV, ts_k, vs_k, ...
                        'LineStyle', V.U.soil_linestyle(sk), ...
                        'Color', V.U.soil_color(sk), 'LineWidth', 1, ...
                        'HitTest', 'off', 'PickableParts', 'none'); %#ok<AGROW>
                    slg{end+1} = G.labels{sk};                        %#ok<AGROW>
                    fin = vs_k(isfinite(vs_k));
                    if ~isempty(fin), vmax = max(vmax, max(fin)); end
                end
                % Floor pinned at 0: rod segments in air or snow sit below the
                % sensor's calibrated permittivity range and read exactly
                % 0 m^3/m^3, so that value must read as the scale's bottom
                % rather than float mid-axis.
                if ~isfinite(vmax) || vmax <= 0, vmax = 0.05; end
                ylim(axV, [0, vmax * 1.1]);
                xlim(axV, [t0, t0 + (t1 - t0) * (P.soil_w / dtc_pos(3))]);
                ylabel(axV, 'Soil VWC [m^3/m^3]');
                axV.YColor = V.U.soil_color(2);
                if ~isempty(sl)
                    legend(axV, sl, slg, 'Location', 'northwest');
                end
                % These lines are born after the shared style pass above, so
                % the Line x spinner is applied to them here.
                V.U.style_apply(V.U.style_factors(S.sp_linew.Value, ...
                    S.sp_ptsz.Value), sl, gobjects(0), gobjects(0));
            end
        end
        S.last_n = height(TC);
        return;
    end

    % --- Remaining L2 product-CSV views (satellite elevation / azimuth) ---
    if isempty(S.L2)
        show_msg(sprintf('Needs BrundageSoOp_L2.csv (run compute_L2) in %s', cfg.out_dir));
        return;
    end
    [t0, t1] = range_bounds();
    T = S.L2(tcol(S.L2) >= t0 & tcol(S.L2) < t1, :);
    if isempty(T)
        show_msg('No L2 rows in the selected date range.');
        return;
    end
    S.last_n = height(T);
    t   = tcol(T);
    agg = S.dd_agg.Value;
    tl  = tiledlayout(S.panel, 1, 1);
    ax  = nexttile(tl);

    switch kind
        case 'L2: Satellite elevation'
            h_el = plot_series(ax, t, T.theta_deg, agg, 'lin');
            ylabel(ax, 'Elevation (deg)');
            title(ax, 'Satellite elevation at capture times');
            % Hour-of-day coloring. The render re-checks the callbacks' Enable
            % predicate (the daily filter never reaches this branch, so only
            % aggregation matters), which keeps a checked-but-disabled box
            % inert. Colors come from the SAME aggregate the drawn points use,
            % so marker position and color always describe one group.
            if S.cb_hourcolor.Value && ...
               any(strcmp(agg, {'Raw captures', 'Per-run mean'}))
                [ta_h, ya_h] = M.aggregate(t, T.theta_deg, agg, 'lin');
                h_el.Marker = 'none';      % keep error bars, hide plain markers
                hold(ax, 'on');
                scatter(ax, ta_h, ya_h, 36, V.U.hour_bins(ta_h) + 0.5, 'filled');
                colormap(ax, hsv(24));     % cyclic map for a cyclic hour
                clim(ax, [0 24]);
                hcb = colorbar(ax);
                hcb.Ticks      = (0:4:20) + 0.5;   % bin centers — there is no hour 24
                hcb.TickLabels = compose('%d', 0:4:20);
                hcb.Label.String = 'nearest hour (capture timebase)';
            end
        case 'L2: Satellite Azimuth'
            if ~ismember('az_deg', T.Properties.VariableNames)
                show_msg(['Azimuth needs the az_deg column — re-run ' ...
                          'compute_L2 (adds azimuth from the ephemeris table).']);
                return;
            end
            plot_series(ax, t, T.az_deg, agg, 'lin');
            ylabel(ax, 'Azimuth (deg)');
            title(ax, 'Satellite azimuth at capture times');
    end
    grid(ax, 'on');
end


function [ix, tday] = cand_select(U, t, run, mask, daily, t0, t1, tgt, win, min_n)
% Candidate selection over the rows where mask is true. Returns ascending row
% indices into the full table and each row's nominal target day (NaT without
% the daily filter). Plain: rows in [t0,t1). Daily: tod_run_idx (runs keeping
% >= min_n masked rows) over the whole masked table, so a chosen run keeps
% members that fall outside +-win; target days in [t0,t1).
    mask = mask(:);
    if ~daily
        ix   = find(mask & t >= t0 & t < t1);
        tday = NaT(numel(ix), 1);
        return;
    end
    w = find(mask);
    [i0, td] = U.tod_run_idx(t(w), run(w), tgt, win, min_n);
    r    = td >= t0 & td < t1;
    ix   = w(i0(r));
    tday = td(r);
end
