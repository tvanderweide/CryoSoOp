function tests = viewer_test_fixture_test
% Tests for viewer_test_fixture: after renders and control edits, reset must
% return a shared viewer to the observable state of a freshly built one, and
% must reject scaffold changes it cannot undo.
% Run: matlab -batch "soop_setup_paths; addpath('tests'); runtests('viewer_test_fixture_test')"
    tests = functiontests(localfunctions);
end


function setupOnce(tc)
    tc.TestData.t0 = datetime(2026, 1, 1);
    f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    tc.TestData.dir = f.Folder;
    tc.TestData.F = viewer_test_fixture();
    tc.TestData.V = build_viewer(tc);
    tc.addTeardown(@() tc.TestData.F.teardown(tc.TestData.V));
    tc.TestData.snap = tc.TestData.F.snapshot(tc.TestData.V);
    tc.TestData.fresh = build_viewer(tc);
    tc.addTeardown(@() tc.TestData.F.teardown(tc.TestData.fresh));
end


function V = build_viewer(tc)
    cfg = struct('freq_hz', 370e6, 'fs', 20e6, 'num_segs', 2, 'Ti', 0.9, ...
                 'peak_lag', -0.575, 'T_load_K', 290, ...
                 'out_dir', tc.TestData.dir, 'data_dir', tc.TestData.dir);
    V = SoopViewerState();
    V.cfg = cfg;
    V.M   = BrundageSoOp_fun();
    V.npts = floor(cfg.fs * cfg.Ti);  V.n_want = V.npts * cfg.num_segs;
    V.calib_N_looks = cfg.fs * 2;
    V.Erfi = rfi_excise();
    V.L1 = table();  V.CAL = table();
    V.cache = struct('key', "", 'data', []);
    V.calib_base_cache  = struct('dir', "", 'T', table());
    V.calib_notch_cache = struct('dir', "", 'T', table());
    V.busy = false;  V.pending = false;  V.last_n = 0;
    V.OVF = strings(0, 1);  V.OVF_ok = false;  V.OVF_src = "";
    V.cap_folders = containers.Map('KeyType', 'char', 'ValueType', 'char');
    V.ov_title = '';  V.ov_xlabel = '';  V.ov_ylabel = '';
    V.ov_plot_kind = '';
    V.U = soop_viewer_util();  V.D = soop_viewer_data();
    V.CB = soop_viewer_callbacks();
    [V.PLOT_INFO, V.CAP_PATTERNS] = soop_viewer_catalog(cfg);
    soop_viewer_layout(V);
    V.L2 = table();  V.WX = table();  V.CAND = table();
end


function T = l1_table(tc)
% Two runs of four captures with phases, SNR and channel powers.
    t = [tc.TestData.t0 + hours(6) + seconds(10 * (0:3)'); ...
         tc.TestData.t0 + hours(8) + seconds(10 * (0:3)')];
    n = numel(t);
    T = table(t, "cap_" + string((1:n)'), 20 + (1:n)', 10 * (1:n)', ...
              ones(n, 1), 2 * ones(n, 1), 0.1 * ones(n, 1), 0.5 * ones(n, 1), ...
              'VariableNames', {'timestamp', 'base_name', 'snr_db', 'peak_phase_deg', ...
              'pow_ch0_fd', 'pow_ch1_fd', 'pow_ch0_fd_muos', 'pow_ch1_fd_muos'});
end


function seed(tc, V)
% Drawable L1, candidates, weather, L2 geometry and calibration rows.
    t0 = tc.TestData.t0;
    V.L1 = l1_table(tc);
    tcap = t0 + hours(6) + minutes(15 * (0:5)');
    V.CAND = table(tcap, "cap_" + string((1:6)'), 20 * ones(6, 1), (10:10:60)', ...
        'VariableNames', {'timestamp', 'base_name', 'snr_db', 'corr_41622'});
    tw = (t0 : minutes(15) : t0 + hours(23.75))';
    nw = numel(tw);
    V.WX = table(tw, 0.5 + 0.001 * (1:nw)', -4 * ones(nw, 1), -3 * ones(nw, 1), ...
        100 + 0.1 * (1:nw)', 2 * ones(nw, 1), ...
        'VariableNames', {'timestamp', 'depth_m', 'airtc_c', 'temp_c', 'swe_mm', 'wind_ms'});
    V.L2 = table(tcap, "cap_" + string((1:6)'), 40 * ones(6, 1), ...
        'VariableNames', {'timestamp', 'base_name', 'theta_deg'});
    tcal = t0 + hours(5) + minutes(10 * (0:5)');
    V.CAL = table(tcal, "UHF__NL_" + string((1:6)'), zeros(6, 1, 'uint8'), ...
        2 * ones(6, 1), 3 * ones(6, 1), ...
        'VariableNames', {'timestamp', 'nl_base', 'overflow_flag', 'P_DN', 'P_RN'});
    V.dp1.Value = t0;
    V.dp2.Value = t0 + days(1);
    % Within-run filters off so the 4-capture runs draw.
    V.cb_ovf.Value = false;  V.cb_snrrel.Value = false;
    V.sp_snrcut.Value = 0;   V.sp_minrun.Value = 1;
end


function drew(tc, V, what)
% The render produced data axes, not just a message.
    axs = findobj(V.panel, 'Type', 'axes', 'Visible', 'on');
    verifyNotEmpty(tc, axs, [what ': no visible axes']);
    data = findobj(V.panel, 'Type', 'line', '-or', 'Type', 'scatter', '-or', ...
                   'Type', 'errorbar', '-or', 'Type', 'surface');
    verifyNotEmpty(tc, data, [what ': nothing drawn']);
end


function mutate(tc, V)
% Production renders through render_now and directly, the fringe field's
% auto/manual sequence through its own callback, and control/state edits.
    seed(tc, V);
    kinds = {'L1: Reflected/direct power ratio', 'L1: Within-run phase scatter', ...
             'L2: Candidates — MUOS-5 (41622)', 'Calib: Receiver noise powers (P_DN, P_RN)', ...
             'L1: Phase time series'};
    for k = 1:numel(kinds)
        V.dd_plot.Value = kinds{k};
        V.CB.render_now(V);
        drew(tc, V, kinds{k});
    end
    V.cb_swe.Value = true;
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    V.CB.render_now(V);                          % auto latch fills the field
    verifyNotEmpty(tc, V.ef_fringe.Value, 'auto fringe rate populated');
    V.ef_fringe.Value = '12.5';
    V.CB.on_fringe_edit(V);                      % manual override + redraw
    verifyFalse(tc, V.ef_fringe.UserData.is_auto);
    delete(allchild(V.panel));
    soop_viewer_render_l1(V, 'L1: Within-run phase scatter');
    drew(tc, V, 'direct render_l1');
    delete(allchild(V.panel));
    soop_viewer_render_l2(V, 'L2: Candidates — MUOS-5 (41622)');
    drew(tc, V, 'direct render_l2');
    V.cb_depth.Value = ~V.cb_depth.Value;
    V.ef_title.Value = 'edited';
    V.cfg.out_dir = 'elsewhere';
    V.cfg.extra_field = 1;
    V.busy = true;  V.pending = true;
    V.cap_folders('k') = 'v';
    V.ov_plot_kind = 'L1: Phase time series';
    V.dp_map.Value = tc.TestData.t0;
end


function S = observable(V)
% Independent state readout over every object outside the plot panel and
% source box: class plus a property list chosen per component type.
    h = findall(V.fig);
    S = {};
    for k = 1:numel(h)
        if under(h(k), V.panel) || under(h(k), V.src_box), continue, end
        S{end+1} = readout(h(k)); %#ok<AGROW>
    end
end


function r = readout(h)
    r = struct('cls', class(h), 'Visible', get_or(h, 'Visible'), ...
               'Enable', get_or(h, 'Enable'));
    switch class(h)
        case {'matlab.ui.control.DropDown', 'matlab.ui.control.ListBox'}
            r.Items = h.Items;  r.ItemsData = h.ItemsData;  r.Value = h.Value;
        case {'matlab.ui.control.Spinner', 'matlab.ui.control.NumericEditField'}
            r.Limits = h.Limits;  r.Value = h.Value;
        case 'matlab.ui.control.DatePicker'
            r.Value = h.Value;  r.isnat = isnat(h.Value);
        case {'matlab.ui.control.CheckBox', 'matlab.ui.control.StateButton', ...
              'matlab.ui.control.Switch', 'matlab.ui.control.ToggleSwitch'}
            r.Value = h.Value;  r.Text = get_or(h, 'Text');
        case {'matlab.ui.control.EditField', 'matlab.ui.control.TextArea'}
            r.Value = h.Value;  r.UserData = h.UserData;
        case {'matlab.ui.control.Label', 'matlab.ui.control.Button'}
            r.Text = h.Text;
        case 'matlab.ui.container.GridLayout'
            r.RowHeight = h.RowHeight;  r.ColumnWidth = h.ColumnWidth;
    end
    r.Tooltip = get_or(h, 'Tooltip');
end


function v = get_or(h, p)
    v = [];
    if isprop(h, p), v = h.(p); end
end


function tf = under(h, container)
    tf = false;
    p = h.Parent;
    while ~isempty(p) && isprop(p, 'Parent')
        if p == container, tf = true; return, end
        p = p.Parent;
    end
end


% ----------------------------------------------------------------------

function test_reset_matches_fresh_viewer_after_renders(tc)
    F = tc.TestData.F;  V = tc.TestData.V;
    mutate(tc, V);
    verifyNotEqual(tc, observable(V), observable(tc.TestData.fresh));
    F.reset(V, tc.TestData.snap);
    verifyEqual(tc, observable(V), observable(tc.TestData.fresh));
    verifyEmpty(tc, V.panel.Children);
    verifyEmpty(tc, V.src_box.Children);
end

function test_reset_restores_viewer_properties(tc)
    F = tc.TestData.F;  V = tc.TestData.V;
    mutate(tc, V);
    F.reset(V, tc.TestData.snap);
    verifyEqual(tc, V.cfg, tc.TestData.fresh.cfg);
    verifyFalse(tc, V.busy);
    verifyFalse(tc, V.pending);
    verifyEqual(tc, V.ov_plot_kind, '');
    verifyEqual(tc, height(V.L1), 0);
    verifyEqual(tc, V.cap_folders.Count, uint64(0));
end

function test_reset_twice_and_map_independence(tc)
    F = tc.TestData.F;  V = tc.TestData.V;
    F.reset(V, tc.TestData.snap);
    m1 = V.cap_folders;
    m1('a') = 'b';   %#ok<NASGU> containers.Map is a handle: this writes V.cap_folders
    F.reset(V, tc.TestData.snap);
    verifyEqual(tc, V.cap_folders.Count, uint64(0));
    verifyEqual(tc, observable(V), observable(tc.TestData.fresh));
end

function test_failed_test_then_clean_test(tc)
% A test that dies mid-render (busy flag set, panel drawn, controls edited)
% leaves nothing for the next test after reset.
    F = tc.TestData.F;  V = tc.TestData.V;
    seed(tc, V);
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    try
        V.busy = true;
        V.CB.render_now(V);
        V.sp_linew.Value = 4;
        error('fixture:simulated', 'simulated test failure');
    catch
    end
    F.reset(V, tc.TestData.snap);
    verifyEqual(tc, observable(V), observable(tc.TestData.fresh));
    verifyFalse(tc, V.busy);
    V.dd_plot.Value = 'L1: Phase time series';
    V.L1 = l1_table(tc);
    V.dp1.Value = tc.TestData.t0;  V.dp2.Value = tc.TestData.t0 + days(1);
    V.CB.render_now(V);
    drew(tc, V, 'clean test after a failed one');
end

function test_added_scaffold_widget_is_rejected(tc)
    F = tc.TestData.F;  V = tc.TestData.V;
    extra = uilabel(V.gl);
    cleanup = onCleanup(@() delete(extra));
    verifyError(tc, @() F.reset(V, tc.TestData.snap), 'viewer_test_fixture:scaffold');
    delete(extra);
    F.reset(V, tc.TestData.snap);
end

function test_deleted_persistent_widget_is_rejected(tc)
% Uses a private viewer: the deletion cannot be undone.
    F = tc.TestData.F;
    V = build_viewer(tc);
    cleanup = onCleanup(@() F.teardown(V));
    snap = F.snapshot(V);
    delete(V.btn_prev);
    verifyError(tc, @() F.reset(V, snap), 'viewer_test_fixture:scaffold');
end

function test_reassigned_viewer_handle_is_rejected(tc)
    F = tc.TestData.F;  V = tc.TestData.V;
    orig = V.lbl_cap;
    V.lbl_cap = V.lbl_rfi;
    restore = onCleanup(@() set_prop(V, 'lbl_cap', orig));
    verifyError(tc, @() F.reset(V, tc.TestData.snap), 'viewer_test_fixture:handle');
end


function set_prop(V, nm, v)
    V.(nm) = v;
end
