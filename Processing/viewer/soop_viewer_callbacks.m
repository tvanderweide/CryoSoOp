function C = soop_viewer_callbacks()
% UI callbacks + render dispatch for BrundageSoOp_viewer.
    C.on_reload = @on_reload;
    C.on_method_change = @on_method_change;
    C.on_range_change = @on_range_change;
    C.set_range = @set_range;
    C.rebuild_caplist = @rebuild_caplist;
    C.step_cap = @step_cap;
    C.on_export = @on_export;
    C.on_set_labels = @on_set_labels;
    C.refresh = @refresh;
    C.unbusy = @unbusy;
    C.render_now = @render_now;
    C.update_info = @update_info;
    C.on_rfi_export = @on_rfi_export;
    C.on_gap_slider_changing = @on_gap_slider_changing;
    C.on_gap_slider = @on_gap_slider;
    C.on_gap_field = @on_gap_field;
    C.on_fringe_edit = @on_fringe_edit;
    C.on_pointcolor = @on_pointcolor;
    C.on_dtc_clim = @on_dtc_clim;
    C.set_family_rows = @set_family_rows;
end


function on_dtc_clim(V, which)
% Keep the SnowTemp color-scale spinners ordered low < high by pushing the
% PARTNER of whichever one the user just moved, so an inverted pair never
% reaches the render and the edit the user made is the one that survives.
% Both spinners share the DTC_CLIM_RANGE_C travel, so a nudge can saturate;
% when it does, the moved spinner gives way instead, leaving a valid pair.
    cl = V.U.dtc_clim_order(V.sp_dtc_lo.Value, V.sp_dtc_hi.Value, which, ...
                            V.DTC_CLIM_RANGE_C, V.sp_dtc_hi.Step);
    V.sp_dtc_lo.Value = cl(1);
    V.sp_dtc_hi.Value = cl(2);
    V.CB.refresh(V);
end


function on_pointcolor(V, which)
% Point coloring owns the single colorbar strip reserved on the phase axes,
% so the two color modes are mutually exclusive: switching one on clears the
% other. Switching one off leaves the other alone.
    switch which
        case 'hour'
            if V.cb_hourcolor.Value, V.cb_snrcolor.Value = false; end
        case 'snr'
            if V.cb_snrcolor.Value, V.cb_hourcolor.Value = false; end
    end
    V.CB.refresh(V);
end


function s = ovf_src_note(S, ovf_ok, product)
% Overflow-checkbox tooltip suffix. Each disabled state names its own cause
% (fail-visible): a missing list and an unusable product schema need
% different operator fixes. product names the table the filter reads.
    if ~S.OVF_ok
        s = 'No overflow list found (run find_overflows).';
    elseif ~ovf_ok
        s = ['Disabled: the loaded ' product ' product has no usable ' ...
             'base_name column (regenerate it). Source: ' char(S.OVF_src)];
    else
        s = ['Source: ' char(S.OVF_src)];
    end
end


function set_family_rows(V, is_cand, is_candidate_plot)
% Show/hide the satellite-candidates-family controls: the row-1 weather
% checkboxes and the side-panel daily/phaseLine/SNR/overflow/theory/
% fringe/hour/style rows. Also couples AboveFreezing - Nearest to the four
% MUOS candidate plots and the daily control's current value. The remaining
% Enable states and the domain snap stay in render_now. Callable headlessly.
    S = V;
    if nargin < 3, is_candidate_plot = is_cand; end
    on = matlab.lang.OnOffSwitchState(is_cand);
    set([S.cb_depth, S.cb_swe, S.cb_airtc, S.cb_tempc, S.cb_abvfrz], ...
        'Visible', on);
    % AboveFreezing is always enabled on the candidates family; the
    % within-run views gate it on temperature data (render_now), so restore
    % it on every candidates render.
    if is_cand, S.cb_abvfrz.Enable = 'on'; end
    S.cb_snowtemp.Visible = matlab.lang.OnOffSwitchState(is_candidate_plot);
    set([S.tod_row, S.phline_row, S.snrcut_row, S.snrrel_row, S.ovf_row, ...
         S.theory_row, S.fringe_row, S.hour_row, S.snrcolor_row, ...
         S.style_row], 'Visible', on);
    nearest_on = matlab.lang.OnOffSwitchState(is_candidate_plot);
    set([S.abvfrz_nearest_row, S.abvfrz_nearest_width_row, ...
         S.snowtemp_nearest_row, S.soilvwc_row, S.dtc_clim_row], ...
         'Visible', nearest_on);
    S.cb_abvfrz_nearest.Enable = ...
        matlab.lang.OnOffSwitchState(is_candidate_plot && S.cb_tod.Value);
    % Needs both prerequisites: the daily filter defines "nearest", and there
    % is no thermograph to modify unless SnowTemp is on. Disabling leaves the
    % checked value intact, like the other modifier controls.
    S.cb_snowtemp_nearest.Enable = matlab.lang.OnOffSwitchState( ...
        is_candidate_plot && S.cb_tod.Value && S.cb_snowtemp.Value);
    % The soil overlay shares the thermograph's axes, so it needs SnowTemp on,
    % plus configured rod geometry and a matching soil_vwc column to draw from.
    S.cb_soilvwc.Enable = matlab.lang.OnOffSwitchState( ...
        is_candidate_plot && S.cb_snowtemp.Value && V.U.soil_usable(S.WX, V.cfg));
    % The color scale belongs to the thermograph, so it is only adjustable
    % while that subplot is drawn.
    dtc_clim_on = matlab.lang.OnOffSwitchState( ...
        is_candidate_plot && S.cb_snowtemp.Value);
    S.sp_dtc_lo.Enable = dtc_clim_on;
    S.sp_dtc_hi.Enable = dtc_clim_on;
end


function on_fringe_edit(V)
% Provenance owner for the theoretical mm-per-fringe field: a user-typed
% nonempty value is a manual override; clearing the field returns it to
% auto (repopulated by the render's fringe_latch). Programmatic writes go
% through the latch and never reach this callback.
    S = V;
    ud = S.ef_fringe.UserData;
    if ~(isstruct(ud) && isfield(ud, 'is_auto'))
        ud = struct('is_auto', true, 'last_auto_text', '', 'last_auto_mm', NaN);
    end
    ud.is_auto = isempty(strtrim(S.ef_fringe.Value));
    S.ef_fringe.UserData = ud;
    V.CB.refresh(V);
end


function on_reload(V)
    S = V;
    load_csvs = @(varargin) V.D.load_csvs(V, varargin{:});
    rebuild_caplist = @(varargin) V.CB.rebuild_caplist(V, varargin{:});
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    load_csvs();
    S.cache.key = "";
    S.calib_base_cache.dir = "";   % force re-read of base calib for anchoring
    S.calib_notch_cache.dir = "";  % force re-read of notch calib for overlay
    rebuild_caplist(false);
    refresh();
end


function on_method_change(V)
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    % Switch the active product dir to the selected RFI method's set and
    % reload. Renders show their own 'Needs ...' message if that method's
    % products are absent (e.g. you haven't generated/copied that set yet).
    % cfg.data_dir (raw captures) and the season RFI spectrum (base dir) are
    % unaffected. The synthetic 'base vs notch' entry keeps cfg.out_dir on
    % base (so every non-Calib view stays on base) and lets render_calib
    % overlay the notch series. The 'notch + chain-cal' entry pins the
    % notch dir; the chain-cal delta is applied at render time in the
    % candidate views only.
    switch_method(V);
    refresh();
end


function switch_method(V)
% Point cfg.out_dir at the dd_method selection and reload its products,
% without re-rendering.
    S = V;
    is_compare_mode = @(varargin) V.U.is_compare_mode(V, varargin{:});
    is_chaincal_mode = @(varargin) V.U.is_chaincal_mode(V, varargin{:});
    load_csvs = @(varargin) V.D.load_csvs(V, varargin{:});
    rebuild_caplist = @(varargin) V.CB.rebuild_caplist(V, varargin{:});
    if is_compare_mode()
        V.cfg.out_dir = S.base_out_dir;
    elseif is_chaincal_mode()
        V.cfg.out_dir = S.notch_out_dir;
    else
        V.cfg.out_dir = S.dd_method.Value;
    end
    load_csvs();
    S.cache.key = "";
    rebuild_caplist(false);
end


function on_range_change(V)
    rebuild_caplist = @(varargin) V.CB.rebuild_caplist(V, varargin{:});
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    rebuild_caplist(false);
    refresh();
end


function set_range(V, mode)
    S = V;
    tcol = V.U.tcol;
    rebuild_caplist = @(varargin) V.CB.rebuild_caplist(V, varargin{:});
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    % Default the pickers to the union span of both CSVs (or today).
    ts = [tcol(S.L1); tcol(S.CAL)];
    if isempty(ts), ts = datetime('today'); end
    switch mode
        case 'full', S.dp1.Value = dateshift(min(ts), 'start', 'day');
        case 'week', S.dp1.Value = dateshift(max(ts), 'start', 'day') - days(6);
    end
    S.dp2.Value = dateshift(max(ts), 'start', 'day');
    rebuild_caplist(false);
    refresh();
end


function rebuild_caplist(V, reset_sel)
    S = V;
    cfg = V.cfg;
    M = V.M;
    CAP_PATTERNS = V.CAP_PATTERNS;
    range_bounds = @(varargin) V.U.range_bounds(V, varargin{:});
    % Populate the capture dropdown from data_dir, filtered to the range.
    prev_val = '';
    if ~isempty(S.dd_cap.ItemsData), prev_val = S.dd_cap.Value; end
    S.dd_cap.ItemsData = {};   % detach before resizing Items

    if ~isfolder(cfg.data_dir)
        S.dd_cap.Items = {'(data_dir not found)'};
        S.lbl_cap.Text = sprintf('%s not reachable — plug in the drive?', cfg.data_dir);
        return;
    end
    pat = CAP_PATTERNS.(S.dd_ctype.Value);
    % Recursive glob: '**' covers run subfolders (<data_root>/<YYYYMMDD>/
    % <HHMMSS>/) and a flat data root in one pass. Record each
    % discovered capture's actual folder (base names are globally unique) so
    % rr_load_capture reads _ch0/_ch1 from the right place, not cfg.data_dir.
    d = dir(fullfile(cfg.data_dir, '**', pat));
    for i = 1:numel(d)
        S.cap_folders(char(erase(d(i).name, '_ch0.dat'))) = d(i).folder;
    end
    bases = string(erase({d.name}', '_ch0.dat'));
    ts = M.base_ts(bases);
    [t0, t1] = range_bounds();
    keep = ts >= t0 & ts < t1;
    bases = bases(keep);  ts = ts(keep);
    [~, order] = sort(ts);
    bases = bases(order);

    n_total = numel(bases);
    cap = 1000;
    note = '';
    if n_total > cap
        bases = bases(1:cap);
        note = sprintf(' (first %d of %d — narrow the date range)', cap, n_total);
    end
    if isempty(bases)
        S.dd_cap.Items = {'(no captures in range)'};
    else
        items = cellstr(bases);
        S.dd_cap.Items     = items;
        S.dd_cap.ItemsData = items;
        if ~reset_sel && ismember(prev_val, items)
            S.dd_cap.Value = prev_val;
        elseif reset_sel && ~isempty(prev_val) && ~startsWith(prev_val, '(')
            % Capture-type switch (NL<->L<->Signal): select the new-type
            % capture closest in time to the one that was on screen, so the
            % view stays time-aligned instead of jumping to the earliest in
            % range. Names never match across types, so the ismember branch
            % above can't handle this.
            prev_ts = M.base_ts(string(prev_val));
            [~, kmin] = min(abs(M.base_ts(string(items)) - prev_ts));
            S.dd_cap.Value = items{kmin};
        else
            S.dd_cap.Value = items{1};
        end
    end
    S.lbl_cap.Text = sprintf('%d %s captures in range%s', ...
                             n_total, S.dd_ctype.Value, note);
end


function step_cap(V, delta)
    S = V;
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    items = S.dd_cap.ItemsData;
    if isempty(items), return; end
    k = find(strcmp(S.dd_cap.Value, items), 1);
    k = min(max(k + delta, 1), numel(items));
    S.dd_cap.Value = items{k};
    refresh();
end


function on_export(V)
    S = V;
    cfg = V.cfg;
    PLOT_INFO = V.PLOT_INFO;
    plot_uses_method = V.U.plot_uses_method;
    dataset_label = @(varargin) V.U.dataset_label(V, varargin{:});
    plot_uses_domain = V.U.plot_uses_domain;
    domain_mode = @(varargin) V.U.domain_mode(V, varargin{:});
    kind = S.dd_plot.Value;
    % Slug: lowercase, every run of non-alphanumeric chars (':', ' ', '(',
    % '&', '/', em dash, ...) -> single '_', trimmed. Keeps the filename
    % filesystem-safe: "Calib: Power ratio (NS / L)" -> "calib_power_ratio_ns_l",
    % "Raw: PSD (ch0 & ch1)" -> "raw_psd_ch0_ch1".
    slug = regexprep(lower(char(kind)), '[^a-z0-9]+', '_');
    slug = regexprep(slug, '^_+|_+$', '');
    % Context: capture name for Raw: views; date range otherwise
    info = PLOT_INFO(strcmp({PLOT_INFO.name}, kind));
    if info.uses_cap && ~isempty(S.dd_cap.ItemsData) && ...
            ~startsWith(S.dd_cap.Value, '(')
        ctx = string(S.dd_cap.Value);
    else
        ctx = string(S.dp1.Value, 'yyyyMMdd') + "_" + ...
              string(S.dp2.Value, 'yyyyMMdd');
    end
    % Self-documenting dataset tag for plots where the Dataset selection
    % matters (product-CSV + live-filtered raw views), so base/notch
    % exports are distinguishable by name, not just by their L1/L1_notch
    % folder.
    ds = "";
    if plot_uses_method(kind)
        ds = string(regexprep(lower(dataset_label()), '[^a-z0-9]+', '_')) + "__";
    end
    if plot_uses_domain(kind)
        ds = ds + string(domain_mode()) + "__";   % sinc/fd/fd_muos/compare tag
    end
    % Figures save to cfg.fig_dir (one stable folder per dated run, shared
    % across base/notch — the dataset tag above distinguishes them),
    % not cfg.out_dir, which switches between L1/L1_notch as the
    % Dataset dropdown changes. cfg.out_dir is used when fig_dir is absent.
    if isfield(cfg, 'fig_dir') && ~isempty(cfg.fig_dir)
        fig_dir = cfg.fig_dir;
    else
        fig_dir = cfg.out_dir;
    end
    if ~isfolder(fig_dir), mkdir(fig_dir); end
    fname = fullfile(fig_dir, ...
            string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')) + ...
            "__" + slug + "__" + ds + ctx + ".png");
    exportgraphics(S.panel, fname, 'Resolution', 300);
    S.lbl_cap.Text = "Saved " + fname;
end


function on_set_labels(V)
    S = V;
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    % Capture the three label fields as overrides for the current plot, then
    % re-render: the render restores all auto labels, after which
    % apply_overrides re-applies whichever fields are non-empty — so
    % clearing one field cleanly restores just that one auto label.
    S.ov_title     = S.ef_title.Value;
    S.ov_xlabel    = S.ef_xlabel.Value;
    S.ov_ylabel    = S.ef_ylabel.Value;
    S.ov_plot_kind = S.dd_plot.Value;
    refresh();
end


function refresh(V)
    S = V;
    render_now = @(varargin) V.CB.render_now(V, varargin{:});
    unbusy = @(varargin) V.CB.unbusy(V, varargin{:});
    % Re-entrancy guard. Building a plot creates a uiprogressdlg, whose
    % internal drawnow lets a queued Prev/Next/dropdown callback interrupt
    % the in-progress render. Without this, the interrupting selection renders
    % first and then the interrupted render resumes and overwrites it. Here
    % we coalesce: a refresh that arrives mid-render only flags 'pending',
    % and the active render re-runs once on exit against the latest state.
    % This covers every control and plot type, not just Prev/Next on the
    % cross-correlation view.
    if S.busy
        S.pending = true;
        return;
    end
    S.busy = true;
    restore = onCleanup(@() unbusy());   % clears the flag even on error
    render_now();
    while S.pending
        S.pending = false;
        render_now();
    end
end


function unbusy(V)
    S = V;
    S.busy = false;
end


function render_now(V)
    S = V;
    gl = V.gl;
    PLOT_INFO = V.PLOT_INFO;
    update_info = @(varargin) V.CB.update_info(V, varargin{:});
    apply_overrides = @(varargin) V.U.apply_overrides(V, varargin{:});
    show_msg = @(varargin) V.U.show_msg(V, varargin{:});
    plot_uses_method = V.U.plot_uses_method;
    plot_uses_domain = V.U.plot_uses_domain;
    kind = S.dd_plot.Value;
    info = PLOT_INFO(strcmp({PLOT_INFO.name}, kind));

    % Reset per-plot label-text overrides when the plot type changes (a
    % title/x/y label is plot-specific). Font sizes and legend placement
    % are global style and intentionally persist.
    if ~strcmp(kind, S.ov_plot_kind)
        S.ov_title = '';  S.ov_xlabel = '';  S.ov_ylabel = '';
        S.ov_plot_kind = kind;
        S.ef_title.Value = '';  S.ef_xlabel.Value = '';  S.ef_ylabel.Value = '';
        % The within-run views open with no weather panels; the phase
        % scatter enlarges its run points, the power-ratio view keeps x1
        % markers. The user's choices then persist until the view changes.
        if V.U.is_wr_kind(kind)
            set([S.cb_depth, S.cb_swe, S.cb_airtc, S.cb_tempc, S.cb_wind, ...
                 S.cb_snowtemp], 'Value', false);
            if strcmp(kind, 'L1: Within-run phase scatter')
                S.sp_ptsz.Value = S.WRSCATTER_PT_SCALE;
            else
                S.sp_ptsz.Value = 1;
            end
        end
        % The power-ratio view opens on the notch dataset (when its L1
        % product exists) and the MUOS-band powers.
        if strcmp(kind, 'L1: Reflected/direct power ratio')
            S.dd_domain.Value = 'fd_muos';
            notch_l1 = fullfile(S.notch_out_dir, 'BrundageSoOp_L1_sig.csv');
            if ~strcmp(S.dd_method.Value, S.notch_out_dir) && isfile(notch_l1)
                S.dd_method.Value = S.notch_out_dir;
                switch_method(V);
            end
        end
    end

    % Grey out controls that don't affect this plot (Enable, not Visible,
    % so the layout never reflows). Date pickers stay live for every plot
    % — they also filter the raw capture list.
    S.dd_agg.Enable = matlab.lang.OnOffSwitchState(info.uses_agg);
    set([S.dd_ctype, S.dd_cap, S.btn_prev, S.btn_next], ...
        'Enable', matlab.lang.OnOffSwitchState(info.uses_cap));

    % 'Raw: Phase Offset' reads NL (phase-cal) captures only: pin the
    % capture-type selector to NL (rebuilding the list once on entry, which
    % picks the NL capture nearest in time to the previous selection) and
    % grey it while the view is active — dd_ctype is enabled iff
    % info.uses_cap && ~is_phoff. dd_cap/prev/next stay live. Safe here:
    % rebuild_caplist only repopulates the dropdown, it never re-renders.
    is_phoff = strcmp(kind, 'Raw: Phase Offset');
    if is_phoff
        if ~strcmp(S.dd_ctype.Value, 'NL')
            S.dd_ctype.Value = 'NL';
            V.CB.rebuild_caplist(V, true);
        end
        S.dd_ctype.Enable = 'off';
    end

    % Dataset (RFI method) selector affects product-CSV plots (it switches
    % cfg.out_dir) AND the live-filtered raw views (PSD, Spectrogram), where
    % the selected method is applied to the displayed capture per
    % welch_psd_filtered / spectro_filtered. The other 'Raw:' views read raw
    % captures / the base-dir season spectrum and ignore the method, so
    % disable it there.
    S.dd_method.Enable = matlab.lang.OnOffSwitchState(plot_uses_method(kind));

    % Phase domain (sinc / fd / freq_muos / compare) applies to the phase &
    % amplitude product-CSV plots; greyed out elsewhere.
    S.dd_domain.Enable = matlab.lang.OnOffSwitchState(plot_uses_domain(kind));

    % Units switch is only meaningful for the NS/L power-ratio view.
    is_yfactor = strcmp(kind, 'Calib: Power ratio (NS / L)');
    S.units_row.Visible = matlab.lang.OnOffSwitchState(is_yfactor);

    % Gain Norm/Raw switch is only meaningful for the gain-drift view.
    is_gain = strcmp(kind, 'Calib: Gain drift (G_De, G_Re)');
    S.gain_row.Visible = matlab.lang.OnOffSwitchState(is_gain);

    % SNR Linear/dB switch applies to the two SNR views (Eq. 37 / Eq. 39).
    is_snr = strcmp(kind, 'Calib: SNR, load (SNR_DL, SNR_RL)') || ...
             strcmp(kind, 'Calib: SNR, noise source (SNR_DNS, SNR_RNS)');
    S.snr_row.Visible = matlab.lang.OnOffSwitchState(is_snr);

    % Log/Linear y-scale switch applies only to the calib cross-correlation
    % amplitude view.
    is_ampscale = strcmp(kind, 'Calib: Cross-correlation amplitudes (C_RDL, C_RDNS)');
    S.ampscale_row.Visible = matlab.lang.OnOffSwitchState(is_ampscale);

    % Phase cal switch applies only to the Raw: Phase Offset view.
    S.phaseoff_row.Visible = matlab.lang.OnOffSwitchState(is_phoff);

    % Detrend checkbox applies to the L1 and L2 diurnal phase plots.
    is_diurnal = strcmp(kind, 'L1: Diurnal phase pattern') || ...
                 startsWith(kind, 'L2: Diurnal');
    S.detrend_row.Visible = matlab.lang.OnOffSwitchState(is_diurnal);

    % Geometry-series checkboxes apply only to the Radar Cal geometry view.
    is_geom = strcmp(kind, 'Radar Cal: geometry (r2c / r1mc / A_eff)');
    S.geom_row.Visible = matlab.lang.OnOffSwitchState(is_geom);

    % Satellite/h/date selectors apply to both Radar Cal map views. The date
    % picker means different things on the two ('' = range mean vs '' = last
    % complete day), so its tooltip follows the selected kind.
    is_map = ismember(kind, {'Radar Cal: footprint map', ...
                             'Radar Cal: specular track'});
    S.map_row.Visible = matlab.lang.OnOffSwitchState(is_map);
    if strcmp(kind, 'Radar Cal: specular track')
        S.dp_map.Tooltip = ['Track day (specular points over this one day). ' ...
            'Clear = last COMPLETE day in the date range; a pinned partial ' ...
            'day renders with its coverage labeled.'];
    else
        S.dp_map.Tooltip = ['Footprint date (day mean el/az + day mean ' ...
            'snow depth). Clear = mean over the top date range.'];
    end

    % Weather-overlay toggles and the family side-panel rows apply only to
    % the satellite-candidates family (the MUOS candidate views, wrapped
    % and unwrapped, + Sensor data); the visibility set lives in
    % set_family_rows (shared with tests).
    is_cand = V.U.is_cand_kind(kind);
    is_candidate_plot = startsWith(kind, 'L2: Candidates');
    set_family_rows(V, is_cand, is_candidate_plot);

    % Hour coloring also applies to the satellite-elevation view, which draws
    % from the L2 product CSV and sits outside the candidates family.
    is_elev = strcmp(kind, 'L2: Satellite elevation');
    S.hour_row.Visible = matlab.lang.OnOffSwitchState(is_cand || is_elev);

    % Line x / Pt x spinners also serve the within-run views: Pt x scales
    % the run points, Line x the weather-panel (and power-ratio) lines.
    is_wrscatter = V.U.is_wr_kind(kind);
    is_powratio  = strcmp(kind, 'L1: Reflected/direct power ratio');
    S.style_row.Visible = matlab.lang.OnOffSwitchState(is_cand || is_wrscatter);

    if is_cand
        % These overlay panels draw ONE phase column, so the multi-domain
        % 'Compare all' selection is meaningless here — snap the dropdown to
        % the fd it would silently resolve to (visible pinning, same idiom
        % as the Raw: Phase Offset NL snap; the dropdown stays enabled).
        if strcmp(V.U.domain_mode(V), 'compare')
            S.dd_domain.Value = 'fd';
        end
    end
    if is_cand || is_elev
        % Hour coloring keeps hour identity only under Raw captures / Per-run
        % mean. The daily filter subsets rows in the candidates branch only —
        % the elevation branch never applies it — so elevation is gated on
        % aggregation alone. The render re-checks the same predicate, so a
        % checked-but-disabled box draws nothing.
        hour_ok = any(strcmp(S.dd_agg.Value, {'Raw captures', 'Per-run mean'})) && ...
                  (is_elev || ~S.cb_tod.Value);
        S.cb_hourcolor.Enable = matlab.lang.OnOffSwitchState(hour_ok);
    end
    if is_cand
        % The spinner works only when the loaded candidate product carries
        % snr_db (S.CAND follows the Dataset dropdown, so re-check every
        % render). Products without snr_db disable the control.
        S.sp_snrcut.Enable = matlab.lang.OnOffSwitchState(V.U.snrcut_usable(S.CAND));
        % Color-by-SNR and the run-relative filter read the same column the
        % spinner filters on.
        S.cb_snrcolor.Enable = matlab.lang.OnOffSwitchState(V.U.snrcut_usable(S.CAND));
        set([S.cb_snrrel, S.sp_snrrel_db, S.dd_snrrel_ref], 'Enable', ...
            matlab.lang.OnOffSwitchState(V.U.snrcut_usable(S.CAND)));
        % Min captures/run sets the daily run-median contributor minimum here.
        S.sp_minrun.Enable = matlab.lang.OnOffSwitchState(S.cb_tod.Value);
        % Overflow filter needs a found overflow list AND a base_name column
        % in the loaded candidate product; the tooltip names the resolved
        % list so the active source is visible (fail-visible when disabled).
        ovf_ok = V.U.ovf_usable(S.CAND, S.OVF_ok);
        S.cb_ovf.Enable = matlab.lang.OnOffSwitchState(ovf_ok);
        S.cb_ovf.Tooltip = ['Drop overflow-flagged captures (find_overflows ' ...
            'list) from the candidate selection before the daily pick; ' ...
            'unchecked leaves them in and marks them as red ''Overflow'' ' ...
            'points (Raw captures; aggregated modes note the included count ' ...
            'in the title). ' ovf_src_note(S, ovf_ok, 'candidate')];
    end

    % The within-run views share the overflow checkbox, SNR cutoff,
    % color-by-SNR and the depth / SWE / temperature weather toggles with
    % the candidates family, plus AboveFreezing and their own minimum-captures,
    % snowfall-shading, warm-ring and wind rows. Flagged captures (same
    % find_overflows list, matched on the L1 base_name column) are dropped
    % before each run's statistic.
    set([S.snowfall_row, S.warmring_row, S.wind_row], 'Visible', ...
        matlab.lang.OnOffSwitchState(is_wrscatter));
    S.minrun_row.Visible = matlab.lang.OnOffSwitchState(is_wrscatter || is_cand);
    if is_wrscatter
        set([S.ovf_row, S.snrcut_row, S.snrrel_row, S.snrcolor_row, ...
             S.hour_row], 'Visible', 'on');
        S.cb_hourcolor.Enable = 'on';   % one point per run: hour always defined
        S.sp_minrun.Enable = 'on';
        set([S.cb_depth, S.cb_swe, S.cb_airtc, S.cb_tempc], 'Visible', 'on');
        snr_ok = V.U.snrcut_usable(S.L1);
        S.sp_snrcut.Enable = matlab.lang.OnOffSwitchState(snr_ok);
        S.cb_snrcolor.Enable = matlab.lang.OnOffSwitchState(snr_ok);
        set([S.cb_snrrel, S.sp_snrrel_db, S.dd_snrrel_ref], 'Enable', ...
            matlab.lang.OnOffSwitchState(snr_ok));
        % AboveFreezing needs some finite station temperature. Its checked
        % value takes priority over snowfall shading (the renderer applies
        % the same predicate), and Warm rings needs a ticked sensor with
        % data (abvfrz_sensors, shared with the renderer).
        S.cb_abvfrz.Visible = 'on';
        S.cb_abvfrz.Enable = matlab.lang.OnOffSwitchState( ...
            any(V.U.abvfrz_sensors(S.WX, [true true])));
        frz_sel = V.U.abvfrz_sensors(S.WX, [S.cb_airtc.Value, S.cb_tempc.Value]);
        S.cb_warmring.Enable = matlab.lang.OnOffSwitchState( ...
            S.cb_abvfrz.Value && any(frz_sel));
        % Snowfall shading reads AirTC, SWE and snow depth.
        wx_ok = V.U.snowfall_usable(S.WX);
        set([S.cb_wetsnow, S.cb_coldsnow], 'Enable', ...
            matlab.lang.OnOffSwitchState(wx_ok && ~S.cb_abvfrz.Value));
        S.cb_wind.Enable = matlab.lang.OnOffSwitchState( ...
            ~isempty(S.WX) && ismember('wind_ms', S.WX.Properties.VariableNames) && ...
            any(isfinite(S.WX.wind_ms)));
        % SnowTemp adds the DTC thermograph tile, whose color scale the
        % SnowTemp scale spinners set; the tile explains a range without
        % renderable profiles, so the box stays enabled like the candidates'.
        S.cb_snowtemp.Visible = 'on';
        S.dtc_clim_row.Visible = 'on';
        set([S.sp_dtc_lo, S.sp_dtc_hi], 'Enable', ...
            matlab.lang.OnOffSwitchState(S.cb_snowtemp.Value));
        % SoilMoisture overlays the SnowTemp tile, on the same predicate as
        % the candidates view (the renderer re-checks it).
        S.soilvwc_row.Visible = 'on';
        S.cb_soilvwc.Enable = matlab.lang.OnOffSwitchState( ...
            S.cb_snowtemp.Value && V.U.soil_usable(S.WX, V.cfg));
        ovf_ok = V.U.ovf_usable(S.L1, S.OVF_ok);
        S.cb_ovf.Enable = matlab.lang.OnOffSwitchState(ovf_ok);
        S.cb_ovf.Tooltip = ['Drop overflow-flagged captures (find_overflows ' ...
            'list) before each run''s statistic is computed. ' ...
            ovf_src_note(S, ovf_ok, 'L1')];
    end
    % The power-ratio view colors its series by run hour, so the point-color
    % rows are hidden there; it adds the IQR checkbox and the ratio-mode +
    % run-hour block (zero row height on every other view). Its channel
    % powers exist only as full-band and MUOS-band sums, so Time (sinc) and
    % Compare all snap to the full band (visible pinning, every render).
    S.cb_runsd.Visible = matlab.lang.OnOffSwitchState(is_powratio);
    S.hrsel_row.Visible = matlab.lang.OnOffSwitchState(is_powratio);
    ig = S.hrsel_row.Parent;
    rh = ig.RowHeight;
    rh{S.hrsel_row.Layout.Row} = is_powratio * S.POWRATIO_HRSEL_PX;
    ig.RowHeight = rh;
    if is_powratio
        set([S.hour_row, S.snrcolor_row], 'Visible', 'off');
        % One box per hour of the day, labelled with the number of days the
        % loaded L1 has a run starting at that hour; hours without runs are
        % disabled (their tick kept).
        nd = V.U.l1_hour_days(V);
        for k = 1:numel(S.cb_hrsel)
            h = S.cb_hrsel(k).UserData;
            S.cb_hrsel(k).Text = sprintf('%02d:00 (%d)', h, nd(h + 1));
            S.cb_hrsel(k).Enable = matlab.lang.OnOffSwitchState(nd(h + 1) > 0);
        end
        % Separate P_D / P_R panels: one mode at a time (the renderer
        % applies the same predicate, keeping the tick under 'All').
        S.cb_prsplit.Enable = matlab.lang.OnOffSwitchState( ...
            ~strcmp(S.dd_prmode.Value, 'all'));
        % The direct-SNR guard applies to the Calibrated panels only.
        S.sp_dsnr.Enable = matlab.lang.OnOffSwitchState( ...
            any(strcmp(S.dd_prmode.Value, {'cal', 'all'})));
        if any(strcmp(V.U.domain_mode(V), {'sinc', 'compare'}))
            S.dd_domain.Value = 'fd';
        end
    end

    % Expand the RFI control row for both season RFI views. The interactive
    % explorer ('RFI: Season spectrum') uses every control; the
    % notch-effect view ('RFI: Season PSD — notch effect') shows curated bands,
    % so only the 'RFI set' selector stays enabled there — the threshold/gap/SK
    % and Export controls are disabled (rfi_explorer/rfi_filter_psd read the
    % selector via V.U.rfi_dataset_info).
    is_explorer = strcmp(kind, 'RFI: Season spectrum');
    is_notch    = strcmp(kind, 'RFI: Season PSD — notch effect');
    is_rfi_row  = is_explorer || is_notch;
    rh = gl.RowHeight;  rh{3} = is_rfi_row * 40;  gl.RowHeight = rh;
    S.rfi_row.Visible = matlab.lang.OnOffSwitchState(is_rfi_row);
    tune_en = matlab.lang.OnOffSwitchState(is_explorer);
    set([S.rfi_excess, S.rfi_sk, S.rfi_gap, S.rfi_gap_ef, S.rfi_usesk, S.btn_rfi_export], ...
        'Enable', tune_en);
    S.rfi_dataset.Enable = matlab.lang.OnOffSwitchState(is_rfi_row);

    S.last_n = 0;
    delete(S.panel.Children);
    try
        if info.uses_cap
            soop_viewer_render_raw(V, kind);
        elseif strcmp(kind, 'RFI: Season spectrum')
            soop_viewer_render_rfi(V, kind);
        elseif startsWith(kind, 'RFI: Season PSD —')
            soop_viewer_render_rfi(V, kind);
        elseif startsWith(kind, 'Lag:')
            soop_viewer_render_l1(V, kind);
        elseif startsWith(kind, 'Calib:')
            soop_viewer_render_calib(V, kind);
        elseif startsWith(kind, 'L2:')
            soop_viewer_render_l2(V, kind);
        elseif startsWith(kind, 'Radar Cal:')
            soop_viewer_render_sigma0(V, kind);
        else   % 'L1: *' and 'Data availability' read the L1 CSV
            soop_viewer_render_l1(V, kind);
        end
    catch ME
        show_msg(ME.message);
    end
    update_info(info);
    apply_overrides();
end


function update_info(V, info)
    S = V;
    src_desc = V.U.src_desc;
    open_fun = V.U.open_fun;
    % Live settings block — re-built on every refresh, so it cannot go
    % stale, and Export PNG captures it alongside the plot.
    agg_txt = S.dd_agg.Value;
    if ~info.uses_agg, agg_txt = 'n/a for this plot'; end
    lines = "Plot: " + info.name;
    lines(end+1) = "Aggregation: " + agg_txt;
    lines(end+1) = "Date range: " + string(S.dp1.Value) + " to " + string(S.dp2.Value);
    if info.uses_cap
        lines(end+1) = "Capture: " + string(S.dd_cap.Value) + ...
                       " (" + string(S.dd_ctype.Value) + ")";
    else
        lines(end+1) = "Rows in range: " + S.last_n;
    end
    lines(end+1) = "L1 CSV: "    + src_desc(S.L1);
    lines(end+1) = "Calib CSV: " + src_desc(S.CAL);
    lines(end+1) = "L2 CSV: "    + src_desc(S.L2);
    if startsWith(info.name, 'Radar Cal:')
        lines(end+1) = "Sigma0 CSV: " + src_desc(S.SIG0);
    end
    lines(ismissing(lines)) = "";
    S.lbl_settings.Value = char(join(lines, newline));
    S.lbl_expl.Value     = info.expl;

    % Math formula + clickable link(s) to the BrundageSoOp_fun function(s).
    S.lbl_math.Value = char(info.math);
    delete(S.src_box.Children);
    fns = info.fcn(strlength(info.fcn) > 0);
    if isempty(fns)
        S.src_box.RowHeight = {22};
        uilabel(S.src_box, 'Text', '(inline — no shared function)', ...
                'FontAngle', 'italic');
    else
        S.src_box.RowHeight = repmat({22}, numel(fns), 1);
        for kf = 1:numel(fns)
            nm = fns(kf);
            uihyperlink(S.src_box, 'Text', char(nm), 'URL', '', ...
                'HyperlinkClickedFcn', @(~,~) open_fun(nm));
        end
    end
end


function on_rfi_export(V)
    S = V;
    % Write the currently-highlighted bands for the selected 'RFI set' to
    % rfi_bands_proposed<sfx>.csv (Static) and print a paste-ready snippet to
    % the console. Curate the reviewed rows into the matching per-dataset
    % curated CSV (rfi_bands.csv / rfi_bands_NL.csv / rfi_bands_L.csv).
    info = V.U.rfi_dataset_info(V);
    if isempty(S.rfi_bands)
        uialert(S.fig, sprintf('No %s bands at the current thresholds.', info.name), ...
                'RFI export');
        return;
    end
    bands = S.rfi_bands;  src = S.rfi_src;  chan = S.rfi_chan;
    Bt = table(bands(:,1), bands(:,2), src, chan, ...
               'VariableNames', {'f_lo_hz','f_hi_hz','source','channel'});
    outp = fullfile(S.rfi_dir, info.proposed);
    writetable(Bt, outp);
    fprintf('\n%% --- %d %s RFI bands -> %s (curate into %s) ---\n', ...
            size(bands,1), info.name, outp, info.curated);
    fprintf('%% f_lo_hz, f_hi_hz  (source, channel)\n');
    for i = 1:size(bands,1)
        fprintf('    %.0f, %.0f   %% %s, %s\n', bands(i,1), bands(i,2), src(i), chan(i));
    end
    uialert(S.fig, sprintf(['Exported %d %s bands to %s. Curate the reviewed ' ...
            'rows into %s.'], size(bands,1), info.name, info.proposed, info.curated), ...
            'RFI bands exported', 'Icon', 'success');
end


function on_gap_slider_changing(V, e)
    S = V;
    % Live during drag: update the numeric readout only (no re-derive).
    S.rfi_gap_ef.Value = round(e.Value);
end


function on_gap_slider(V)
    S = V;
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    % Committed drag: snap slider + field to the rounded integer, re-derive.
    v = round(S.rfi_gap.Value);
    S.rfi_gap.Value = v;  S.rfi_gap_ef.Value = v;  refresh();
end


function on_gap_field(V)
    S = V;
    refresh = @(varargin) V.CB.refresh(V, varargin{:});
    % Typed entry: validate, clamp to [0 200], sync the slider, re-derive.
    v = S.rfi_gap_ef.Value;
    if isempty(v) || ~isfinite(v), v = S.rfi_gap.Value; end
    v = min(max(round(v), 0), 200);
    S.rfi_gap_ef.Value = v;  S.rfi_gap.Value = v;  refresh();
end
