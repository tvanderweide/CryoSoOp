function soop_viewer_layout(V)
% Build the viewer uifigure and wire controls to callbacks that capture V.
    S = V;
    cfg = V.cfg;
    COMPARE_DATASET = V.COMPARE_DATASET;
    CHAINCAL_DATASET = V.CHAINCAL_DATASET;
    PLOT_INFO = V.PLOT_INFO;
    cfgdef = @(varargin) V.U.cfgdef(V, varargin{:});
    % ---- Figure & layout ----
    % 1500 px wide: row 1 declares 15 columns (10 fixed = 946 px + 14 gaps
    % at 5 px + five fit-width weather checkboxes ~450 px) and must fit at
    % the initial size — see the r1 budget note below.
    S.fig = uifigure('Name', 'Brundage SoOp Viewer', 'Position', [80 80 1500 720]);
    gl = uigridlayout(S.fig, [4 1]);
    V.gl = gl;
    gl.RowHeight = {38, 38, 0, '1x'};   % row 3 = RFI explorer controls, collapsed by default
    gl.Padding   = [8 8 8 8];

    % Row 1 — plot type, aggregation, date range, action buttons, wx toggles
    % 15 children (10 controls + 5 weather checkboxes) — the grid must declare
    % all 15 columns, or the extras wrap onto an auto-added second row that
    % cannot fit in the fixed 38 px outer cell and the whole row clips.
    % Pixel budget at the 1500 px initial width: 946 fixed + 14x5 spacing
    % + ~450 for the fit checkboxes = ~1466 <= 1484 interior (pinned by the
    % row-1 replica test in viewer_swe_phaseline_test).
    r1 = uigridlayout(gl, [1 16]);
    r1.Layout.Row = 1;
    r1.ColumnWidth = {230, 110, 36, 100, 22, 100, 75, 75, 64, 80, 'fit', 'fit', 'fit', 'fit', 'fit', 'fit'};
    r1.ColumnSpacing = 5;
    r1.Padding = [0 0 0 0];

    S.dd_plot = uidropdown(r1, 'Items', {PLOT_INFO.name}, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_agg  = uidropdown(r1, 'Items', ...
        {'Raw captures', 'Per-run mean', 'Daily mean', 'Range mean'}, ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(r1, 'Text', 'From', 'HorizontalAlignment', 'right');
    S.dp1 = uidatepicker(r1, 'ValueChangedFcn', @(~,~) V.CB.on_range_change(V));
    uilabel(r1, 'Text', 'To', 'HorizontalAlignment', 'right');
    S.dp2 = uidatepicker(r1, 'ValueChangedFcn', @(~,~) V.CB.on_range_change(V));
    uibutton(r1, 'Text', 'Full season', 'ButtonPushedFcn', @(~,~) V.CB.set_range(V, 'full'));
    uibutton(r1, 'Text', 'Last 7 days', 'ButtonPushedFcn', @(~,~) V.CB.set_range(V, 'week'));
    uibutton(r1, 'Text', 'Reload',      'ButtonPushedFcn', @(~,~) V.CB.on_reload(V));
    uibutton(r1, 'Text', 'Export PNG',  'ButtonPushedFcn', @(~,~) V.CB.on_export(V));
    % Weather-overlay toggles for the L2: Candidates views (shown only there):
    % snow depth (right axis, m) + snow-scale SWE (independent axis, mm) +
    % the two station temperatures (own overlay axis).
    S.cb_depth = uicheckbox(r1, 'Text', 'Snow depth', 'Value', true, ...
                            'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_swe   = uicheckbox(r1, 'Text', 'SWE', 'Value', false, ...
                            'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    % Temperature checkbox labels are the per-site column names (single
    % source wx_temp_labels, shared with the render legend; long names are
    % middle-truncated so distinguishing suffixes survive, and the tooltip
    % carries the full configured header).
    [wxlab, wxfull] = V.U.wx_temp_labels(cfg);
    S.cb_airtc = uicheckbox(r1, 'Text', wxlab{1},  'Value', false, ...
                            'Tooltip', wxfull{1}, ...
                            'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_tempc = uicheckbox(r1, 'Text', wxlab{2}, 'Value', false, ...
                            'Tooltip', wxfull{2}, ...
                            'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    % AboveFreezing (wet-snow indicator): the ticked temperature series draw
    % as one semi-translucent orange band layer over the times ANY of them
    % is > 0 degC — on the candidates views instead of temperature lines
    % (soop_viewer_render_l2), on the within-run views across every panel
    % plus optional warm-run rings (soop_viewer_render_l1).
    S.cb_abvfrz = uicheckbox(r1, 'Text', 'AboveFreezing', 'Value', false, ...
                             'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_snowtemp = uicheckbox(r1, 'Text', 'SnowTemp', 'Value', false, ...
        'Tooltip', 'DTC snowpack temperature thermograph below the phase plot.', ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));

    % Row 2 — Dataset (RFI method) + Phase domain selectors + capture selector.
    % The Dataset dropdown switches the active product dir between the base
    % (unfiltered) set and the notch RFI-excised set (<out_dir>_notch), so the
    % same viewer compares filtering methods. The Phase domain dropdown selects
    % which phase column the product-CSV plots read: the frequency-domain value
    % (full band or MUOS sub-bands), the time-domain sinc value, or all overlaid.
    % Raw captures (cfg.data_dir) are shared, unaffected by either choice.
    r2 = uigridlayout(gl, [1 9]);
    r2.Layout.Row = 2;
    r2.ColumnWidth = {54, 110, 46, 152, 84, '1x', 60, 60, 200};
    r2.Padding = [0 0 0 0];

    uilabel(r2, 'Text', 'Dataset', 'HorizontalAlignment', 'right');
    S.dd_method = uidropdown(r2, ...
        'Items',     {'base (none)', 'notch', 'notch + phase offset cal (synth)', 'base vs notch'}, ...
        'ItemsData', {cfg.out_dir, S.notch_out_dir, CHAINCAL_DATASET, COMPARE_DATASET}, ...
        'Value',     cfg.out_dir, ...
        'ValueChangedFcn', @(~,~) V.CB.on_method_change(V));
    uilabel(r2, 'Text', 'Phase', 'HorizontalAlignment', 'right');
    S.dd_domain = uidropdown(r2, ...
        'Items',     {'Frequency - full band', 'Frequency - MUOS band', 'Time (sinc)', 'Compare all'}, ...
        'ItemsData', {'fd', 'fd_muos', 'sinc', 'compare'}, ...
        'Value',     'compare', ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_ctype = uidropdown(r2, 'Items', {'Signal', 'NL', 'L'}, ...
                            'ValueChangedFcn', @(~,~) V.CB.rebuild_caplist(V, true));
    S.dd_cap   = uidropdown(r2, 'Items', {'(no captures)'}, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.btn_prev = uibutton(r2, 'Text', '< Prev', 'ButtonPushedFcn', @(~,~) V.CB.step_cap(V, -1));
    S.btn_next = uibutton(r2, 'Text', 'Next >', 'ButtonPushedFcn', @(~,~) V.CB.step_cap(V, +1));
    S.lbl_cap  = uilabel(r2, 'Text', '');

    % Row 3 — RFI band-explorer controls (shown for the two season RFI views;
    % collapsed to height 0 otherwise, toggled in refresh — on the notch-effect
    % view only the 'RFI set' selector stays enabled). 'RFI set' picks which
    % season spectrum (Signal / NL / L) feeds the view; adjust the
    % thresholds/gap to re-derive and re-highlight the proposed bands live,
    % then Export to write that set's rfi_bands_proposed CSV. (Named 'RFI set'
    % because row 2 already has a 'Dataset' label for the method selector.)
    S.rfi_row = uigridlayout(gl, [1 13]);
    S.rfi_row.Layout.Row = 3;
    S.rfi_row.ColumnWidth = {46, 72, 72, 60, 28, 64, 58, 150, 52, 74, 110, 220, '1x'};
    S.rfi_row.Padding = [0 0 0 0];
    uilabel(S.rfi_row, 'Text', 'RFI set', 'HorizontalAlignment', 'right');
    S.rfi_dataset = uidropdown(S.rfi_row, 'Items', {'Signal', 'NL', 'L'}, ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(S.rfi_row, 'Text', 'Excess dB', 'HorizontalAlignment', 'right');
    S.rfi_excess = uieditfield(S.rfi_row, 'numeric', 'Limits', [0 40], ...
        'Value', cfgdef('rfi_excess_db', 6), 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(S.rfi_row, 'Text', 'SK', 'HorizontalAlignment', 'right');
    S.rfi_sk = uieditfield(S.rfi_row, 'numeric', 'Limits', [0 1e4], ...
        'Value', cfgdef('rfi_sk_threshold', 100), 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(S.rfi_row, 'Text', 'Gap kHz', 'HorizontalAlignment', 'right');
    % Gap kHz = slider + synced numeric field, integer kHz. The slider snaps to a
    % rounded integer on commit, the field mirrors it, and render_rfi reads
    % S.rfi_gap.Value — one source of truth, so the readout never disagrees with the
    % value used to derive bands. The field has NO Limits (a numeric field with
    % Limits can reject out-of-range input before its callback fires); on_gap_field
    % clamps manually to [0 200].
    S.rfi_gap = uislider(S.rfi_row, 'Limits', [0 200], 'MajorTicks', 0:50:200, ...
        'Value', round(cfgdef('rfi_merge_khz', 25)), ...
        'ValueChangingFcn', @(~,e) V.CB.on_gap_slider_changing(V, e), 'ValueChangedFcn', @(~,~) V.CB.on_gap_slider(V));
    S.rfi_gap_ef = uieditfield(S.rfi_row, 'numeric', 'RoundFractionalValues', 'on', ...
        'Value', round(cfgdef('rfi_merge_khz', 25)), 'ValueChangedFcn', @(~,~) V.CB.on_gap_field(V));
    S.rfi_usesk = uicheckbox(S.rfi_row, 'Text', 'Use SK', ...
        'Value', logical(cfgdef('rfi_use_sk', true)), 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.btn_rfi_export = uibutton(S.rfi_row, 'Text', 'Export bands', ...
        'ButtonPushedFcn', @(~,~) V.CB.on_rfi_export(V));
    S.lbl_rfi = uilabel(S.rfi_row, 'Text', '— bands', 'FontWeight', 'bold');

    % Row 4 — plot panel (left) + explanation side panel (right)
    r3 = uigridlayout(gl, [1 2]);
    r3.Layout.Row = 4;
    r3.ColumnWidth = {'1x', 300};
    r3.Padding = [0 0 0 0];

    S.panel = uipanel(r3);   % plots (tiledlayout rebuilt per render)

    % Rows 34/35 (geometry toggles, footprint-map controls) are two-line
    % sub-grids — 56 px so both lines fit inside the ~240 px side panel.
    % The control rows are children 1-33 (28 px each, except row 29), so a
    % new control row's height entry must be inserted BEFORE the two 56s.
    % Row 29 is the power-ratio hour-selection block: 0 px except on that
    % view, where render_now sets SoopViewerState.POWRATIO_HRSEL_PX.
    info_gl = uigridlayout(r3, [43 1]);
    info_gl.RowHeight  = [repmat({28}, 1, 28), {0}, repmat({28}, 1, 4), ...
                         {56, 56, 22, 150, 22, 250, 22, 60, 22, 'fit'}];
    info_gl.Padding    = [6 6 6 6];
    info_gl.Scrollable = 'on';   % side panel can scroll if content is tall
    % Title / X-label / Y-label override rows — text field + Set button. Empty
    % field = the plot's auto label. These reset when the plot type changes.
    title_row = uigridlayout(info_gl, [1 3]);
    title_row.ColumnWidth = {44, '1x', 36};
    title_row.Padding = [0 0 0 0];
    uilabel(title_row, 'Text', 'Title', 'FontWeight', 'bold');
    S.ef_title = uieditfield(title_row, 'text', 'Placeholder', '(auto)', ...
        'ValueChangedFcn', @(~,~) V.CB.on_set_labels(V));
    uibutton(title_row, 'Text', 'Set', 'ButtonPushedFcn', @(~,~) V.CB.on_set_labels(V));

    xlabel_row = uigridlayout(info_gl, [1 3]);
    xlabel_row.ColumnWidth = {44, '1x', 36};
    xlabel_row.Padding = [0 0 0 0];
    uilabel(xlabel_row, 'Text', 'X-label', 'FontWeight', 'bold');
    S.ef_xlabel = uieditfield(xlabel_row, 'text', 'Placeholder', '(auto)', ...
        'ValueChangedFcn', @(~,~) V.CB.on_set_labels(V));
    uibutton(xlabel_row, 'Text', 'Set', 'ButtonPushedFcn', @(~,~) V.CB.on_set_labels(V));

    ylabel_row = uigridlayout(info_gl, [1 3]);
    ylabel_row.ColumnWidth = {44, '1x', 36};
    ylabel_row.Padding = [0 0 0 0];
    uilabel(ylabel_row, 'Text', 'Y-label', 'FontWeight', 'bold');
    S.ef_ylabel = uieditfield(ylabel_row, 'text', 'Placeholder', '(auto)', ...
        'ValueChangedFcn', @(~,~) V.CB.on_set_labels(V));
    uibutton(ylabel_row, 'Text', 'Set', 'ButtonPushedFcn', @(~,~) V.CB.on_set_labels(V));

    % Font-size controls (points): title / axis labels / legend. Applied live
    % to every axes & legend in the panel and persist across plots (global
    % style, so a deck keeps consistent sizing).
    fs_row = uigridlayout(info_gl, [1 6]);
    fs_row.ColumnWidth = {'fit', 46, 'fit', 46, 'fit', 46};
    fs_row.Padding = [0 0 0 0];
    fs_row.ColumnSpacing = 4;
    uilabel(fs_row, 'Text', 'Ttl', 'FontWeight', 'bold');
    S.sp_fs_title = uispinner(fs_row, 'Limits', [6 40], 'Step', 1, 'Value', 28, ...
        'ValueDisplayFormat', '%g', 'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));
    uilabel(fs_row, 'Text', 'Lab', 'FontWeight', 'bold');
    S.sp_fs_label = uispinner(fs_row, 'Limits', [6 40], 'Step', 1, 'Value', 24, ...
        'ValueDisplayFormat', '%g', 'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));
    uilabel(fs_row, 'Text', 'Leg', 'FontWeight', 'bold');
    S.sp_fs_legend = uispinner(fs_row, 'Limits', [6 40], 'Step', 1, 'Value', 22, ...
        'ValueDisplayFormat', '%g', 'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));

    % Axis tick-label font size (points) — the numbers along the x and y axes.
    % One control drives both axes (like the single 'Lab' axis-label control);
    % applied live to every axes in the panel and persists across plots.
    tick_row = uigridlayout(info_gl, [1 2]);
    tick_row.ColumnWidth = {54, 46};
    tick_row.Padding = [0 0 0 0];
    uilabel(tick_row, 'Text', 'Ticks', 'FontWeight', 'bold');
    S.sp_fs_tick = uispinner(tick_row, 'Limits', [6 40], 'Step', 1, 'Value', 20, ...
        'ValueDisplayFormat', '%g', 'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));

    % Legend placement (also draggable by mouse in the figure); 'none' hides it.
    legend_row = uigridlayout(info_gl, [1 2]);
    legend_row.ColumnWidth = {54, '1x'};
    legend_row.Padding = [0 0 0 0];
    uilabel(legend_row, 'Text', 'Legend', 'FontWeight', 'bold');
    S.dd_legend = uidropdown(legend_row, 'Items', ...
        {'best', 'northeast', 'northwest', 'southeast', 'southwest', ...
         'north', 'south', 'east', 'west', ...
         'northoutside', 'southoutside', 'eastoutside', 'westoutside', 'none'}, ...
        'Value', 'best', 'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));

    % Subplot legends: font size (points) and placement of the legends a render
    % marks as subplot legends (U.mark_sublegend), set apart from the main
    % legend above. 'same as Legend' follows the main placement. Enabled by
    % apply_overrides only while the panel holds a marked legend.
    sublegend_row = uigridlayout(info_gl, [1 3]);
    sublegend_row.ColumnWidth = {54, 46, '1x'};
    sublegend_row.Padding = [0 0 0 0];
    sublegend_row.ColumnSpacing = 4;
    uilabel(sublegend_row, 'Text', 'Sub leg', 'FontWeight', 'bold', ...
        'Tooltip', 'Font size and placement of the subplot (lower-panel) legends.');
    S.sp_fs_sublegend = uispinner(sublegend_row, 'Limits', [6 40], 'Step', 1, ...
        'Value', SoopViewerState.SUBLEGEND_FONT_PT, 'ValueDisplayFormat', '%g', ...
        'Enable', 'off', 'Tooltip', 'Subplot legend font size (points).', ...
        'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));
    S.dd_sublegend = uidropdown(sublegend_row, 'Items', ...
        [{'same as Legend'}, S.dd_legend.Items], 'Value', 'same as Legend', ...
        'Enable', 'off', 'Tooltip', 'Subplot legend placement; none hides them.', ...
        'ValueChangedFcn', @(~,~) V.U.apply_overrides(V));
    S.sublegend_row = sublegend_row;

    % Line-width / point-size scale spinners — candidates family only.
    % Multipliers on the product base styles (x1 = today's look): Line x
    % scales the width of every drawn line (phase line, weather / theory /
    % temperature lines and their legend proxies, the 0 degC threshold);
    % Pt x scales the phase marker size and the hour-color dot size.
    % Applied at render time via style_factors + style_apply.
    style_row = uigridlayout(info_gl, [1 4]);
    style_row.ColumnWidth = {'fit', 58, 'fit', 58};
    style_row.Padding = [0 0 0 0];
    style_row.ColumnSpacing = 4;
    uilabel(style_row, 'Text', ['Line ' char(215)], 'FontWeight', 'bold');
    S.sp_linew = uispinner(style_row, 'Limits', [0.25 5], 'Step', 0.25, ...
        'Value', 1, 'ValueDisplayFormat', '%g', ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V), ...
        'Tooltip', ['Multiplies the width of every drawn line ' ...
                    '(1 = default; also thickens outlined marker edges)']);
    uilabel(style_row, 'Text', ['Pt ' char(215)], 'FontWeight', 'bold');
    S.sp_ptsz = uispinner(style_row, 'Limits', [0.25 5], 'Step', 0.25, ...
        'Value', 1, 'ValueDisplayFormat', '%g', ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V), ...
        'Tooltip', ['Multiplies the phase marker size and the ' ...
                    'hour-color dot size (1 = default)']);
    S.style_row = style_row;
    S.style_row.Visible = 'off';

    % Units switch — shown only for the 'Calib: Power ratio (NS / L)' view.
    units_row = uigridlayout(info_gl, [1 2]);
    units_row.ColumnWidth = {54, 'fit'};
    units_row.Padding = [0 0 0 0];
    uilabel(units_row, 'Text', 'Units', 'FontWeight', 'bold');
    S.sw_units = uiswitch(units_row, 'slider', 'Items', {'Linear', 'dB'}, ...
                          'Value', 'Linear', 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.units_row = units_row;
    S.units_row.Visible = 'off';

    % Gain scaling switch — shown only for the 'Calib: Gain drift' view.
    % Norm = each gain / its season median (drift about 1); Raw = Eq. 34 output.
    gain_row = uigridlayout(info_gl, [1 2]);
    gain_row.ColumnWidth = {54, 'fit'};
    gain_row.Padding = [0 0 0 0];
    uilabel(gain_row, 'Text', 'Gain', 'FontWeight', 'bold');
    S.sw_gain = uiswitch(gain_row, 'slider', 'Items', {'Norm', 'Raw'}, ...
                         'Value', 'Norm', 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.gain_row = gain_row;
    S.gain_row.Visible = 'off';

    % SNR units switch — shown only for the two SNR views (Eq. 37 / Eq. 39).
    % Linear = unitless power ratio (log y-axis); dB = 10*log10(ratio).
    snr_row = uigridlayout(info_gl, [1 2]);
    snr_row.ColumnWidth = {54, 'fit'};
    snr_row.Padding = [0 0 0 0];
    uilabel(snr_row, 'Text', 'SNR', 'FontWeight', 'bold');
    S.sw_snr = uiswitch(snr_row, 'slider', 'Items', {'Linear', 'dB'}, ...
                        'Value', 'dB', 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.snr_row = snr_row;
    S.snr_row.Visible = 'off';

    % Y-scale switch — shown only for 'Calib: Cross-correlation amplitudes'.
    % Log (default) keeps the ~10x load-to-noise-source
    % separation legible; Linear shows the raw ADC^2 magnitude.
    ampscale_row = uigridlayout(info_gl, [1 2]);
    ampscale_row.ColumnWidth = {54, 'fit'};
    ampscale_row.Padding = [0 0 0 0];
    uilabel(ampscale_row, 'Text', 'Scale', 'FontWeight', 'bold');
    S.sw_ampscale = uiswitch(ampscale_row, 'slider', 'Items', {'Log', 'Linear'}, ...
                             'Value', 'Log', 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.ampscale_row = ampscale_row;
    S.ampscale_row.Visible = 'off';

    % Phase cal switch — shown only for 'Raw: Phase Offset'. On rotates the
    % reflected channel by the capture's measured inter-channel offset
    % (angle(mean(D .* conj(R))) over the loaded analysis window) so the
    % correlated components align; Off shows the channels as recorded.
    phaseoff_row = uigridlayout(info_gl, [1 2]);
    phaseoff_row.ColumnWidth = {60, 'fit'};
    phaseoff_row.Padding = [0 0 0 0];
    uilabel(phaseoff_row, 'Text', 'Phase cal', 'FontWeight', 'bold');
    S.sw_phaseoff = uiswitch(phaseoff_row, 'slider', 'Items', {'Off', 'On'}, ...
                             'Value', 'Off', 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.phaseoff_row = phaseoff_row;
    S.phaseoff_row.Visible = 'off';

    % Detrend toggle — shown only for 'L1: Diurnal phase pattern'. When on, each
    % capture's phase has its day's circular mean removed before hour binning, so
    % the plot shows the diurnal residual with the seasonal wander taken out.
    detrend_row = uigridlayout(info_gl, [1 1]);
    detrend_row.Padding = [0 0 0 0];
    S.sw_detrend = uicheckbox(detrend_row, 'Text', 'Detrend (subtract daily circ. mean)', ...
                              'Value', false, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.detrend_row = detrend_row;
    S.detrend_row.Visible = 'off';

    % Daily time-of-day filter — shown only on the candidates-family views.
    % When ticked, each target day plots one point: the circular median phase
    % of every contributing capture (finite displayed phase, after the SNR /
    % overflow filters) in the run nearest the entered time (H, HHMM, or
    % HH:MM; capture/Pi clock), at the run midpoint. Days with no run holding
    % >= Min captures/run contributors within 1 h are dropped (TOD_WINDOW in
    % soop_viewer_render_l2).
    tod_tip = ['Plot each day as the circular median phase of the ' ...
               'collection run nearest the target time (within ' char(177) ...
               '1 h), at the run midpoint. The SNR cutoff, run-relative SNR ' ...
               'and overflow filters drop single captures from the run; runs ' ...
               'with fewer than Min captures/run contributing captures are ' ...
               'skipped, and days without an eligible run are dropped.'];
    tod_row = uigridlayout(info_gl, [1 2]);
    tod_row.ColumnWidth = {'1x', 64};
    tod_row.Padding = [0 0 0 0];
    S.cb_tod = uicheckbox(tod_row, 'Text', 'Daily capture nearest', ...
                          'Value', false, 'Tooltip', tod_tip, ...
                          'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.ef_tod = uieditfield(tod_row, 'text', 'Value', '0600', 'Placeholder', 'HHMM', ...
        'Tooltip', ['Target time of day (H, HHMM, or HH:MM; capture/Pi ' ...
                    'clock). ' tod_tip], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.tod_row = tod_row;
    S.tod_row.Visible = 'off';

    % AboveFreezing - Nearest modifies the wet-snow overlay on the four MUOS
    % Candidates views. With the daily filter on, thick orange collection-time
    % rules replace the continuous bands for captures whose nearest finite
    % air-temperature observation is warm within the configured match window.
    abvfrz_nearest_row = uigridlayout(info_gl, [1 1]);
    abvfrz_nearest_row.Padding = [0 0 0 0];
    S.cb_abvfrz_nearest = uicheckbox(abvfrz_nearest_row, ...
        'Text', 'AboveFreezing - Nearest', 'Value', false, 'Enable', 'off', ...
        'Tooltip', sprintf(['With Daily capture nearest, AboveFreezing and one ' ...
            'or both temperature boxes enabled, draw a thick rule at a kept ' ...
            'collection only when a ticked series'' nearest finite ' ...
            'observation within %c%d min of the run midpoint is > %g %cC.'], ...
            char(177), S.ABOVE_FREEZING_NEAREST_WINDOW_MIN, ...
            S.ABOVE_FREEZING_THRESHOLD_C, char(176)), ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.abvfrz_nearest_row = abvfrz_nearest_row;
    S.abvfrz_nearest_row.Visible = 'off';

    % This is deliberately independent of the generic Line x multiplier: it
    % controls only the AboveFreezing - Nearest collection-time rules.
    abvfrz_nearest_width_row = uigridlayout(info_gl, [1 3]);
    abvfrz_nearest_width_row.ColumnWidth = {'fit', 60, 'fit'};
    abvfrz_nearest_width_row.Padding = [0 0 0 0];
    abvfrz_nearest_width_row.ColumnSpacing = 4;
    uilabel(abvfrz_nearest_width_row, 'Text', 'Nearest width', ...
            'FontWeight', 'bold');
    S.sp_abvfrz_nearest_linew = uispinner(abvfrz_nearest_width_row, ...
        'Limits', [1 20], 'Step', 0.5, ...
        'Value', S.ABOVE_FREEZING_NEAREST_LINE_WIDTH, ...
        'ValueDisplayFormat', '%g', ...
        'Tooltip', ['Width in points of the AboveFreezing - Nearest rules. ' ...
                    'This is independent of Line ' char(215) '.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(abvfrz_nearest_width_row, 'Text', 'pt', 'FontWeight', 'bold');
    S.abvfrz_nearest_width_row = abvfrz_nearest_width_row;
    S.abvfrz_nearest_width_row.Visible = 'off';

    % SnowTemp - Nearest modifies the DTC thermograph subplot on the four MUOS
    % Candidates views: with Daily capture nearest on, the subplot shows one
    % band per kept capture drawn from that capture's nearest DTC profile
    % instead of the continuous 15-minute field.
    snowtemp_nearest_row = uigridlayout(info_gl, [1 1]);
    snowtemp_nearest_row.Padding = [0 0 0 0];
    S.cb_snowtemp_nearest = uicheckbox(snowtemp_nearest_row, ...
        'Text', 'SnowTemp - Nearest', 'Value', false, 'Enable', 'off', ...
        'Tooltip', sprintf(['With Daily capture nearest and SnowTemp on, the ' ...
                    'thermograph shows only the DTC profile nearest each kept ' ...
                    'daily run (within %d min of its midpoint), as a band at ' ...
                    'the run midpoint. The snow-depth and ground lines stay ' ...
                    'continuous.'], ...
                    S.SNOWTEMP_NEAREST_WINDOW_MIN), ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.snowtemp_nearest_row = snowtemp_nearest_row;
    S.snowtemp_nearest_row.Visible = 'off';

    % SoilMoisture overlays the SoilVUE volumetric water content on the same
    % SnowTemp subplot, on its own right ruler, so soil wetting can be read
    % against the snowpack thermograph above it. Needs the configured rod
    % geometry and a soil_vwc column in the weather table.
    soilvwc_row = uigridlayout(info_gl, [1 1]);
    soilvwc_row.Padding = [0 0 0 0];
    S.cb_soilvwc = uicheckbox(soilvwc_row, ...
        'Text', 'SnowTemp - SoilMoisture', 'Value', false, 'Enable', 'off', ...
        'Tooltip', ['Overlay SoilVUE volumetric water content (m^3/m^3) on ' ...
                    'the SnowTemp subplot, one line per configured rod ' ...
                    'position, labelled by depth below ground. Rod segments ' ...
                    'in air or snow sit below the sensor''s calibrated ' ...
                    'permittivity range and read exactly 0.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.soilvwc_row = soilvwc_row;
    S.soilvwc_row.Visible = 'off';

    % SnowTemp color-scale bounds in degrees C. Both spinners share one row and
    % one handler, which keeps low < high by nudging its partner rather than
    % letting an inverted pair reach the render.
    dtc_clim_row = uigridlayout(info_gl, [1 5]);
    dtc_clim_row.ColumnWidth   = {'fit', 62, 'fit', 62, 'fit'};
    dtc_clim_row.Padding       = [0 0 0 0];
    dtc_clim_row.ColumnSpacing = 4;
    uilabel(dtc_clim_row, 'Text', 'SnowTemp scale', 'FontWeight', 'bold');
    dtc_tip = ['Color limits for the SnowTemp thermograph, in ' char(176) 'C. ' ...
               'The default top sits just above 0 ' char(176) 'C so ' ...
               'melting-point snow reads at the colormap''s red end — that ' ...
               'cue comes from the LIMITS, not the colormap, so raising the ' ...
               'top moves 0 ' char(176) 'C down the ramp. Low is held below ' ...
               'high automatically.'];
    S.sp_dtc_lo = uispinner(dtc_clim_row, ...
        'Limits', S.DTC_CLIM_RANGE_C, 'Step', 1, ...
        'Value', S.DTC_CLIM_DEFAULT_C(1), 'ValueDisplayFormat', '%g', ...
        'Tooltip', dtc_tip, ...
        'ValueChangedFcn', @(~,~) V.CB.on_dtc_clim(V, 'lo'));
    uilabel(dtc_clim_row, 'Text', 'to', 'FontWeight', 'bold');
    S.sp_dtc_hi = uispinner(dtc_clim_row, ...
        'Limits', S.DTC_CLIM_RANGE_C, 'Step', 1, ...
        'Value', S.DTC_CLIM_DEFAULT_C(2), 'ValueDisplayFormat', '%g', ...
        'Tooltip', dtc_tip, ...
        'ValueChangedFcn', @(~,~) V.CB.on_dtc_clim(V, 'hi'));
    uilabel(dtc_clim_row, 'Text', [char(176) 'C'], 'FontWeight', 'bold');
    S.dtc_clim_row = dtc_clim_row;
    S.dtc_clim_row.Visible = 'off';

    % phaseLine — shown only on the candidates-family views. Governs the
    % phase series' connecting line in EVERY aggregation mode: unchecked =
    % markers only (scatter), checked = markers joined by a line (aggregated
    % modes keep their error bars either way).
    phline_row = uigridlayout(info_gl, [1 1]);
    phline_row.Padding = [0 0 0 0];
    S.cb_phline = uicheckbox(phline_row, 'Text', 'phaseLine (connect phase points)', ...
        'Value', false, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.phline_row = phline_row;
    S.phline_row.Visible = 'off';

    % SNR display cutoff — shown only on the candidates-family views.
    % Filters the DISPLAYED candidates with the producer's exact predicate
    % (isfinite(snr_db) & snr_db >= cut); rows below the pipeline scoring
    % threshold never reached the CSV, so lowering below the configured
    % start is a harmless no-op. Disabled when the loaded candidate product
    % has no snr_db column (regenerate to enable).
    snrcut_row = uigridlayout(info_gl, [1 3]);
    snrcut_row.ColumnWidth = {'fit', 60, 'fit'};
    snrcut_row.Padding = [0 0 0 0];
    snrcut_row.ColumnSpacing = 4;
    uilabel(snrcut_row, 'Text', ['SNR ' char(8805)], 'FontWeight', 'bold');
    % Limits bracket the validated start on BOTH sides — the pipeline allows
    % negative thresholds, and construction must never reject the start.
    snr0 = V.U.snrcut_start(cfg);
    S.sp_snrcut = uispinner(snrcut_row, ...
        'Limits', [min(0, floor(snr0)) max(60, ceil(snr0))], ...
        'Step', 1, 'Value', snr0, 'ValueDisplayFormat', '%g', ...
        'Tooltip', ['Display-only SNR floor for the candidate points (dB). ' ...
                    'Raising it can swap a day''s daily-filter pick to the ' ...
                    'nearest PASSING capture. Values below the processing ' ...
                    'threshold cannot restore rows absent from the CSV. ' ...
                    'Disabled = the loaded candidate product has no snr_db ' ...
                    'column (regenerate to filter).'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(snrcut_row, 'Text', 'dB', 'FontWeight', 'bold');
    S.snrcut_row = snrcut_row;
    S.snrcut_row.Visible = 'off';

    % Run-relative SNR rejection — candidates family and within-run scatter.
    % Drops captures more than the entered dB below their run's median or max
    % SNR; the reference is taken over the run's captures after the overflow
    % exclusion and before the absolute cutoff above.
    snrrel_row = uigridlayout(info_gl, [1 4]);
    snrrel_row.ColumnWidth = {'fit', 48, 'fit', '1x'};
    snrrel_row.Padding = [0 0 0 0];
    snrrel_row.ColumnSpacing = 4;
    snrrel_tip = ['Drop captures whose SNR is more than this many dB below ' ...
                  'their run''s median or max SNR (5 dB = 32% of the ' ...
                  'reference power). The reference uses the run''s captures ' ...
                  'after overflow exclusion, before the SNR cutoff. ' ...
                  'Disabled = the loaded product has no snr_db column.'];
    S.cb_snrrel = uicheckbox(snrrel_row, 'Text', 'Drop >', 'Value', false, ...
        'Tooltip', snrrel_tip, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.sp_snrrel_db = uispinner(snrrel_row, 'Limits', [0 30], 'Step', 0.5, ...
        'Value', SoopViewerState.SNRREL_DROP_DB, 'ValueDisplayFormat', '%g', ...
        'Tooltip', snrrel_tip, 'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    uilabel(snrrel_row, 'Text', 'dB below', 'FontWeight', 'bold');
    S.dd_snrrel_ref = uidropdown(snrrel_row, 'Items', {'median', 'max'}, ...
        'Value', 'median', 'Tooltip', snrrel_tip, ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.snrrel_row = snrrel_row;
    S.snrrel_row.Visible = 'off';

    % Overflow display filter — shown only on the candidates-family views.
    % Checked: overflow-flagged captures (base_name in the find_overflows
    % list) are removed from the display selection BEFORE the date/daily
    % pick, so a day's representative swaps to the nearest clean capture.
    % Unchecked: they stay in the calculation and are marked as red
    % 'Overflow' points (Raw captures aggregation; aggregated modes note
    % the included count in the title). render_now appends the resolved
    % list path to this tooltip and disables the box when no list was
    % found or the product has no base_name column.
    ovf_row = uigridlayout(info_gl, [1 1]);
    ovf_row.Padding = [0 0 0 0];
    S.cb_ovf = uicheckbox(ovf_row, 'Text', 'Exclude overflow captures', ...
        'Value', false, ...
        'Tooltip', ['Drop overflow-flagged captures (find_overflows list) ' ...
                    'from the candidate selection before the daily pick; ' ...
                    'unchecked leaves them in and marks them as red ' ...
                    '''Overflow'' points. Disabled = no overflow list found ' ...
                    'or no base_name column.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.ovf_row = ovf_row;
    S.ovf_row.Visible = 'off';

    % Minimum captures per run, shared by two views: the within-run scatter
    % (passing captures, for the run's circular std) and the candidates daily
    % run median (passing captures with a displayable phase).
    minrun_row = uigridlayout(info_gl, [1 2]);
    minrun_row.ColumnWidth = {'fit', 60};
    minrun_row.Padding = [0 0 0 0];
    minrun_row.ColumnSpacing = 4;
    uilabel(minrun_row, 'Text', 'Min captures/run', 'FontWeight', 'bold');
    S.sp_minrun = uispinner(minrun_row, 'Limits', [1 30], 'Step', 1, ...
        'Value', SoopViewerState.WRSCATTER_MIN_CAPTURES, ...
        'ValueDisplayFormat', '%d', ...
        'Tooltip', ['Within-run scatter: runs keeping fewer captures after ' ...
                    'the SNR and overflow filters are not plotted (a ' ...
                    '1-capture run has a std of 0). Daily capture nearest: ' ...
                    'runs with fewer passing captures that have a ' ...
                    'displayable phase cannot serve as a day''s point. ' ...
                    'Enabled on the candidates views only while the daily ' ...
                    'filter is on.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.minrun_row = minrun_row;
    S.minrun_row.Visible = 'off';

    % Within-run snowfall shading (rule and thresholds: the SNOWFALL_*
    % constants in SoopViewerState), disabled while AboveFreezing is ticked.
    snowfall_row = uigridlayout(info_gl, [1 2]);
    snowfall_row.ColumnWidth = {'fit', 'fit'};
    snowfall_row.Padding = [0 0 0 0];
    S.cb_wetsnow = uicheckbox(snowfall_row, 'Text', 'Wet snowfall', 'Value', false, ...
        'Tooltip', sprintf(['Shade times SWE AND snow depth are both rising and ' ...
                    '|AirTC| <= %g %sC.'], SoopViewerState.SNOWFALL_WET_ABS_C, char(176)), ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_coldsnow = uicheckbox(snowfall_row, 'Text', 'Cold snowfall', 'Value', false, ...
        'Tooltip', sprintf(['Shade times SWE AND snow depth are both rising and ' ...
                    'AirTC < -%g %sC.'], SoopViewerState.SNOWFALL_WET_ABS_C, char(176)), ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.snowfall_row = snowfall_row;
    S.snowfall_row.Visible = 'off';

    % Within-run AboveFreezing warm-run rings (own row: a third checkbox does
    % not fit beside the snowfall pair in the side-panel width).
    warmring_row = uigridlayout(info_gl, [1 1]);
    warmring_row.Padding = [0 0 0 0];
    S.cb_warmring = uicheckbox(warmring_row, 'Text', 'AboveFreezing - Warm-run rings', ...
        'Value', false, 'Enable', 'off', ...
        'Tooltip', sprintf(['With AboveFreezing and a temperature box ticked, ring ' ...
            'each plotted run whose nearest finite reading of a ticked sensor ' ...
            'within %c%d min of the run time is > %g %sC.'], char(177), ...
            SoopViewerState.ABOVE_FREEZING_NEAREST_WINDOW_MIN, ...
            SoopViewerState.ABOVE_FREEZING_THRESHOLD_C, char(176)), ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.warmring_row = warmring_row;
    S.warmring_row.Visible = 'off';

    % Wind-speed panel toggle; the power-ratio view's IQR checkbox shares
    % the row (shown only on that view).
    wind_row = uigridlayout(info_gl, [1 2]);
    wind_row.ColumnWidth = {'fit', 'fit'};
    wind_row.Padding = [0 0 0 0];
    S.cb_wind = uicheckbox(wind_row, 'Text', 'Wind speed', 'Value', false, ...
        'Tooltip', ['Mean wind speed panel (m/s). A flat 0 during a storm ' ...
                    'usually means an iced anemometer, not calm air.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_runsd = uicheckbox(wind_row, 'Text', 'IQR per run', ...
        'Value', false, 'Visible', 'off', ...
        'Tooltip', ['Error bars: interquartile range (25th-75th percentile) ' ...
                    'of the run''s linear capture ratios, shown in dB — the ' ...
                    'within-run spread, not the uncertainty of the median.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.wind_row = wind_row;
    S.wind_row.Visible = 'off';

    % Power-ratio view: ratio mode (raw total power, gain-corrected,
    % calibrated, or all three stacked), the separate P_D / P_R panels
    % option, the calibrated minimum direct excess SNR, and which run-start
    % hours to plot: one checkbox per hour of the day (capture clock) in a
    % 3-column grid, labelled and enabled by render_now from the loaded L1;
    % All / None set every box, On-schedule ticks only the regular hours
    % (U.on_schedule_hours).
    hrsel_row = uigridlayout(info_gl, [6 4]);
    hrsel_row.RowHeight = {22, 22, 22, 22, 22, 190};
    hrsel_row.ColumnWidth = repmat({'1x'}, 1, 4);
    hrsel_row.RowSpacing = 2;  hrsel_row.ColumnSpacing = 2;
    hrsel_row.Padding = [0 0 0 0];
    lbl = uilabel(hrsel_row, 'Text', 'Ratio', 'FontWeight', 'bold');
    lbl.Layout.Row = 1;  lbl.Layout.Column = 1;
    S.dd_prmode = uidropdown(hrsel_row, ...
        'Items', {'Raw P_R/P_D', 'Gain-corrected', 'Calibrated S_R/S_D', 'All'}, ...
        'ItemsData', {'raw', 'gain', 'cal', 'all'}, 'Value', 'raw', ...
        'Tooltip', ['Raw: total processed channel power ratio (receiver noise ' ...
                    'and chain gains included). Gain-corrected: raw ratio times ' ...
                    'GPL_De/GPL_Re (chain gain ratio removed, receiver noise kept). ' ...
                    'Calibrated: receiver noise subtracted and gains corrected. ' ...
                    'All three use the run''s band-matched NL/L calibration where ' ...
                    'needed. All: stacked panels.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_prmode.Layout.Row = 1;  S.dd_prmode.Layout.Column = [2 4];
    % Separate panels replace each ratio panel with its direct and reflected
    % terms; disabled under 'All' (render_now), which would stack six panels.
    S.cb_prsplit = uicheckbox(hrsel_row, 'Text', 'Separate P_D and P_R panels', ...
        'Value', false, ...
        'Tooltip', ['Plot the run medians of the direct (P_D) and reflected (P_R) ' ...
                    'terms of the selected ratio as two stacked panels, from the ' ...
                    'same captures the ratio uses. Raw: channel power in dBFS. ' ...
                    'Gain-corrected: P / GPL. Calibrated: (P - P_N) / GPL. ' ...
                    'Unavailable with All.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_prsplit.Layout.Row = 2;  S.cb_prsplit.Layout.Column = [1 4];
    lbl = uilabel(hrsel_row, 'Text', 'Min direct SNR (dB)');
    lbl.Layout.Row = 3;  lbl.Layout.Column = [1 3];
    S.sp_dsnr = uispinner(hrsel_row, 'Limits', [-20 20], 'Step', 0.5, ...
        'Value', SoopViewerState.POWRATIO_MIN_DSNR_DB, 'ValueDisplayFormat', '%g', ...
        'Tooltip', ['Calibrated only: minimum direct excess SNR ' ...
                    '10*log10((P_D - P_DN)/P_DN) a capture needs (dB). Below it the ' ...
                    'small direct excess makes S_R/S_D unstable; such captures are ' ...
                    'dropped from the Calibrated panel and counted in its note.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.sp_dsnr.Layout.Row = 3;  S.sp_dsnr.Layout.Column = 4;
    lbl = uilabel(hrsel_row, 'Text', 'Run hours (days)', 'FontWeight', 'bold', ...
        'Tooltip', 'Number of days of the loaded L1 product with a run at that hour.');
    lbl.Layout.Row = 4;  lbl.Layout.Column = [1 4];
    btn_gl = uigridlayout(hrsel_row, [1 3]);
    btn_gl.Layout.Row = 5;  btn_gl.Layout.Column = [1 4];
    btn_gl.ColumnWidth = {'1x', '1.6x', '1x'};
    btn_gl.ColumnSpacing = 2;  btn_gl.Padding = [0 0 0 0];
    S.btn_hrsel_all = uibutton(btn_gl, 'Text', 'All', ...
        'ButtonPushedFcn', @(~,~) hrsel_set(V, true));
    S.btn_hrsel_sched = uibutton(btn_gl, 'Text', 'On-schedule', ...
        'Tooltip', sprintf(['Tick only the hours with runs on at least %g%% of ' ...
                            'the days of the busiest hour; untick the rest.'], ...
                           100 * SoopViewerState.POWRATIO_ON_SCHEDULE_FRAC), ...
        'ButtonPushedFcn', @(~,~) hrsel_on_schedule(V));
    S.btn_hrsel_none = uibutton(btn_gl, 'Text', 'None', ...
        'ButtonPushedFcn', @(~,~) hrsel_set(V, false));
    hrs = SoopViewerState.POWRATIO_HOURS;
    hr_gl = uigridlayout(hrsel_row, [8 3]);
    hr_gl.Layout.Row = 6;  hr_gl.Layout.Column = [1 4];
    hr_gl.RowHeight = repmat({22}, 1, 8);
    hr_gl.ColumnWidth = repmat({'1x'}, 1, 3);
    hr_gl.RowSpacing = 2;  hr_gl.ColumnSpacing = 2;
    hr_gl.Padding = [0 0 0 0];
    cbs = gobjects(1, numel(hrs));
    for k = 1:numel(hrs)
        cbs(k) = uicheckbox(hr_gl, 'Text', sprintf('%02d:00 (0)', hrs(k)), ...
            'Value', true, 'UserData', hrs(k), 'Enable', 'off', ...
            'ValueChangedFcn', @(~,~) V.CB.refresh(V));
        cbs(k).Layout.Row = floor((k - 1) / 3) + 1;
        cbs(k).Layout.Column = mod(k - 1, 3) + 1;
    end
    S.cb_hrsel = cbs;
    S.hrsel_row = hrsel_row;
    S.hrsel_row.Visible = 'off';

    % Theoretical phase-from-SWE overlay (candidate control block, directly
    % after the SNR cutoff — NOT the calibration snr_row above). Checkbox
    % draws the snow-scale SWE record converted to differential phase (the
    % coherent-reflection paper's Eq. 6 fringe rate, paper-positive sign) on
    % the phase axis, anchored per the dropdown; drawn only while the SWE
    % overlay is shown.
    theory_row = uigridlayout(info_gl, [1 2]);
    theory_row.ColumnWidth = {'fit', '1x'};
    theory_row.Padding = [0 0 0 0];
    theory_row.ColumnSpacing = 4;
    S.cb_theory = uicheckbox(theory_row, 'Text', 'theoretical', 'Value', false, ...
        'Tooltip', ['Overlay the theoretical differential phase computed from ' ...
                    'the snow-scale SWE (paper sign convention). Needs the SWE ' ...
                    'overlay on, SWE data, and satellite geometry.'], ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_thanchor = uidropdown(theory_row, ...
        'Items', {'SWE = 0 start', 'First shown'}, 'Value', 'SWE = 0 start', ...
        'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.theory_row = theory_row;
    S.theory_row.Visible = 'off';

    % Manual SWE-per-fringe override for the theoretical overlay (empty =
    % auto from geometry via swe_per_fringe_mm; any positive number of mm
    % per 360° wins). The legend always shows the active rate.
    fringe_row = uigridlayout(info_gl, [1 3]);
    fringe_row.ColumnWidth = {'fit', '1x', 36};
    fringe_row.Padding = [0 0 0 0];
    fringe_row.ColumnSpacing = 4;
    uilabel(fringe_row, 'Text', ['mm/2' char(960)], 'FontWeight', 'bold', ...
            'Tooltip', 'SWE change per full fringe (360°) for the theoretical overlay');
    S.ef_fringe = uieditfield(fringe_row, 'text', 'Placeholder', '(auto)', ...
        'Tooltip', ['SWE-per-fringe rate (mm per 360°). Auto-populates with ' ...
                    'the geometry-computed value; type a positive number to ' ...
                    'override, clear the field to return to auto.'], ...
        'ValueChangedFcn', @(~,~) V.CB.on_fringe_edit(V));
    uibutton(fringe_row, 'Text', 'Set', 'ButtonPushedFcn', @(~,~) V.CB.refresh(V));
    S.fringe_row = fringe_row;
    S.fringe_row.Visible = 'off';

    % Hour-of-day point coloring — shown on the satellite-candidates family
    % and on L2: Satellite elevation. Active only where the aggregation keeps
    % hour identity (Raw captures / Per-run mean), and, on the candidates
    % family only, while the daily filter is OFF; the render checks the same
    % predicate, so a checked-but-disabled box draws nothing.
    hour_row = uigridlayout(info_gl, [1 1]);
    hour_row.Padding = [0 0 0 0];
    S.cb_hourcolor = uicheckbox(hour_row, 'Text', 'Color by hour', 'Value', false, ...
        'Tooltip', ['Color each displayed point by its nearest hour of day ' ...
                    '(capture timebase; cyclic colormap). Available when ' ...
                    'aggregation is Raw captures or Per-run mean (always on the ' ...
                    'within-run scatter); on the ' ...
                    'candidates views the daily filter must also be off.'], ...
        'ValueChangedFcn', @(~,~) V.CB.on_pointcolor(V, 'hour'));
    S.hour_row = hour_row;
    S.hour_row.Visible = 'off';

    % SNR point coloring — candidates family only (needs the product's
    % snr_db column). Shares the one reserved colorbar strip with hour
    % coloring, so on_pointcolor keeps the two mutually exclusive.
    snrcolor_row = uigridlayout(info_gl, [1 1]);
    snrcolor_row.Padding = [0 0 0 0];
    S.cb_snrcolor = uicheckbox(snrcolor_row, 'Text', 'Color by SNR', 'Value', false, ...
        'Tooltip', ['Color each displayed point by its correlation SNR (dB). ' ...
                    'The color floor is pinned to the SNR cutoff actually ' ...
                    'applied, so the darkest points sit at threshold. ' ...
                    'Mutually exclusive with Color by hour.'], ...
        'ValueChangedFcn', @(~,~) V.CB.on_pointcolor(V, 'snr'));
    S.snrcolor_row = snrcolor_row;
    S.snrcolor_row.Visible = 'off';

    % Geometry-series toggles — shown only for 'Radar Cal: geometry (r2c / r1mc /
    % A_eff)'. Each checkbox draws one geometry series: r_2c (= r_d_m) and r_1mc
    % on a shared log-scale left axis (m), A_eff on the linear right axis (m^2);
    % the legend lists only the checked series. The h dropdown selects the
    % reflector-height variant for r_1mc / A_eff: snow-corrected (default),
    % fixed tower height, or both overlaid (fixed solid, snow dashed).
    % Defaults show only A_eff.
    % Two-line sub-grid (the four controls overflow the side panel on one
    % line): checkboxes on top, the h dropdown below. 'fixed h' is the default
    % so the view renders even without weather-station data.
    geom_row = uigridlayout(info_gl, [2 3]);
    geom_row.ColumnWidth = {'fit', 'fit', 'fit'};
    geom_row.RowHeight   = {'fit', 'fit'};
    geom_row.RowSpacing  = 2;
    geom_row.Padding = [0 0 0 0];
    S.cb_geom_r2   = uicheckbox(geom_row, 'Text', 'r_2c range', 'Value', false, ...
                                'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_geom_r1   = uicheckbox(geom_row, 'Text', 'r_1mc range', 'Value', false, ...
                                'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.cb_geom_aeff = uicheckbox(geom_row, 'Text', 'A_eff footprint', 'Value', true, ...
                                'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_geom_h    = uidropdown(geom_row, 'Items', {'snow h', 'fixed h', 'both'}, ...
                                'Value', 'fixed h', ...
                                'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_geom_h.Layout.Row = 2;
    S.dd_geom_h.Layout.Column = [1 2];
    S.geom_row = geom_row;
    S.geom_row.Visible = 'off';

    % Footprint-map controls — shown only for 'Radar Cal: footprint map'. The
    % satellite dropdown lists every muos_elevation_<norad>.csv found in
    % cfg.elev_dir (the MATLAB-side notion of "TLE available"; generate more
    % with make_muos_elevation.py); the h dropdown picks the reflector-height
    % variant(s) for the drawn Fresnel ellipse.
    % The date picker selects WHICH DAY the footprint is drawn for (that day's
    % mean elevation/azimuth and mean SNOdar depth — the snow-corrected h moves
    % with snow depth). Cleared (empty) = mean over the top date range.
    map_row = uigridlayout(info_gl, [2 2]);
    map_row.ColumnWidth = {'fit', '1x'};
    map_row.RowHeight   = {'fit', 'fit'};
    map_row.RowSpacing  = 2;
    map_row.Padding = [0 0 0 0];
    sat_names = {'(no elevation tables)'};
    sat_ids   = {[]};
    if isfield(V.cfg, 'elev_dir')
        cand = dir(fullfile(V.cfg.elev_dir, 'muos_elevation_*.csv'));
        if ~isempty(cand)
            known = containers.Map({'38093', '39206', '41622'}, ...
                                   {'MUOS-1', 'MUOS-2', 'MUOS-5'});
            sat_names = {};  sat_ids = {};
            for ci = 1:numel(cand)
                tok = regexp(cand(ci).name, 'muos_elevation_(\d+)\.csv', 'tokens', 'once');
                if isempty(tok), continue; end
                if isKey(known, tok{1}), nm = known(tok{1});
                else,                    nm = ['NORAD ' tok{1}];
                end
                sat_names{end+1} = sprintf('%s (%s)', nm, tok{1});  %#ok<AGROW>
                sat_ids{end+1}   = str2double(tok{1});              %#ok<AGROW>
            end
        end
    end
    % Two-line sub-grid: satellite selector on top (full width), h variant +
    % footprint date below. 'fixed h' default so the map renders without
    % weather-station data.
    S.dd_map_sat = uidropdown(map_row, 'Items', sat_names, 'ItemsData', sat_ids, ...
                              'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_map_sat.Layout.Row = 1;
    S.dd_map_sat.Layout.Column = [1 2];
    S.dd_map_h   = uidropdown(map_row, 'Items', {'snow h', 'fixed h', 'both'}, ...
                              'Value', 'fixed h', ...
                              'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dd_map_h.Layout.Row = 2;
    S.dd_map_h.Layout.Column = 1;
    S.dp_map     = uidatepicker(map_row, 'Value', NaT, ...
                              'Tooltip', ['Footprint date (day mean el/az + ' ...
                              'snow depth); empty = mean over the date range'], ...
                              'ValueChangedFcn', @(~,~) V.CB.refresh(V));
    S.dp_map.Layout.Row = 2;
    S.dp_map.Layout.Column = 2;
    S.map_row = map_row;
    S.map_row.Visible = 'off';

    uilabel(info_gl, 'Text', 'Now showing', 'FontWeight', 'bold');
    S.lbl_settings = uitextarea(info_gl, 'Value', '', 'Editable', 'off');
    uilabel(info_gl, 'Text', 'How to read this', 'FontWeight', 'bold');
    S.lbl_expl = uitextarea(info_gl, 'Value', '', 'Editable', 'off');
    % Core formula for this plot.
    uilabel(info_gl, 'Text', 'Math', 'FontWeight', 'bold');
    S.lbl_math = uitextarea(info_gl, 'Value', '', 'Editable', 'off');
    % Link(s) to the function(s) in BrundageSoOp_fun.m (filled per plot).
    uilabel(info_gl, 'Text', 'Source (BrundageSoOp_fun.m)', 'FontWeight', 'bold');
    S.src_box = uigridlayout(info_gl, [1 1]);
    S.src_box.Padding = [0 0 0 0];
    S.src_box.RowSpacing = 2;
end


function hrsel_set(V, tf)
% Set every power-ratio hour-selection checkbox to tf and redraw.
    set(V.cb_hrsel, 'Value', tf);
    V.CB.refresh(V);
end


function hrsel_on_schedule(V)
% Tick the on-schedule hours of the loaded L1 (U.on_schedule_hours), untick
% every other hour, and redraw.
    on = V.U.on_schedule_hours(V.U.l1_hour_days(V), ...
                               SoopViewerState.POWRATIO_ON_SCHEDULE_FRAC);
    for k = 1:numel(V.cb_hrsel)
        V.cb_hrsel(k).Value = on(V.cb_hrsel(k).UserData + 1);
    end
    V.CB.refresh(V);
end
