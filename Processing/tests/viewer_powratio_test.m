function tests = viewer_powratio_test
% Unit tests for the 'L1: Reflected/direct power ratio' view: per-run
% linear-ratio median / IQR over valid contributors, the raw / calibrated /
% both ratio modes and their band-matched calibration join, band selection,
% hour series, shared within-run filters, weather panels, the interactive
% legend, and
% CB.render_now row visibility / domain pinning / view transitions.
% Run: matlab -batch "soop_setup_paths; addpath('tests'); runtests('viewer_powratio_test')"
    tests = functiontests(localfunctions);
end


function setupOnce(tc)
    tc.TestData.t0  = datetime(2026, 1, 1);
    tc.TestData.kind = 'L1: Reflected/direct power ratio';
    f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    tc.TestData.dir = f.Folder;
    % One viewer per suite; seeded_viewer resets it to this snapshot.
    tc.TestData.F = viewer_test_fixture();
    tc.TestData.V = build_viewer_once(tc);
    tc.addTeardown(@() tc.TestData.F.teardown(tc.TestData.V));
    tc.TestData.snap = tc.TestData.F.snapshot(tc.TestData.V);
end


function V = seeded_viewer(tc)
% The suite's shared viewer, reset to its freshly built state.
    V = tc.TestData.F.reset(tc.TestData.V, tc.TestData.snap);
end


function V = build_viewer_once(tc)
    % Real viewer state + layout (headless), mirroring viewer_wrscatter_test.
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
    V.dd_domain.Value = 'fd';
    V.dd_agg.Value = 'Raw captures';
    V.L2 = table();  V.WX = table();  V.CAND = table();
end


function T = pr_table(t, p0, p1, snr, p0m, p1m)
% L1 rows at times t with full-band powers p0 (direct) / p1 (reflected),
% SNR snr and MUOS-band powers p0m / p1m (default: full band x 0.1 / x 0.5,
% i.e. a MUOS ratio 5x the full-band ratio).
    n = numel(t);
    if nargin < 4 || isempty(snr), snr = 20 * ones(n, 1); end
    if nargin < 5, p0m = 0.1 * p0(:);  p1m = 0.5 * p1(:); end
    T = table(t(:), "cap_" + string((1:n)'), snr(:), zeros(n, 1), ...
              p0(:), p1(:), p0m(:), p1m(:), 'VariableNames', ...
              {'timestamp', 'base_name', 'snr_db', 'peak_phase_deg', ...
               'pow_ch0_fd', 'pow_ch1_fd', 'pow_ch0_fd_muos', 'pow_ch1_fd_muos'});
end

function t = run_times(t_start, n)
% n captures 10 s apart from t_start (one collection run).
    t = t_start + seconds(10 * (0:n-1)');
end

function V = pr_viewer(tc, T)
    V = seeded_viewer(tc);
    V.L1 = T;
    V.dp1.Value = tc.TestData.t0;
    V.dp2.Value = tc.TestData.t0 + days(2);
    V.cb_ovf.Value = false;
    V.cb_snrrel.Value = false;
    V.sp_snrcut.Value = 0;
    V.sp_minrun.Value = 1;
end

function render(V, tc)
    delete(allchild(V.panel));
    soop_viewer_render_l1(V, tc.TestData.kind);
end

function ax = main_ax(V)
    axs = findobj(V.panel, 'Type', 'axes');
    ax = axs(end);                          % first created = top panel
end

function h = series(V)
% Plotted hour series on the top panel (legend proxies excluded), in
% creation order.
    h = findobj(main_ax(V), 'Tag', 'pr_hour');
    h = flipud(h(:));
end

function s = msg_str(V)
    tx = findobj(V.panel, 'Type', 'text');
    if isscalar(tx), s = tx.String; else, s = ''; end
end

function verify_message_only(tc, V, expect)
% show_msg render: the message text, its hidden axes, no data series.
    verifySubstring(tc, msg_str(V), expect);
    axs = findobj(V.panel, 'Type', 'axes');
    verifyNumElements(tc, axs, 1);
    verifyFalse(tc, logical(axs.Visible));
    data = findobj(V.panel, 'Type', 'line', '-or', 'Type', 'errorbar');
    data = data(~arrayfun(@(h) strcmp(h.Tag, 'legendproxy'), data));
    verifyEmpty(tc, data);
end

function WX = wx_day(tc)
    % 15-min weather: snowing 06:00-12:00 (SWE +3 mm/h, depth +1 cm/h),
    % AirTC -0.5 C before 09:00 (wet) and -5 C after (cold); wind 2 m/s.
    t = (tc.TestData.t0 - hours(3) : minutes(15) : tc.TestData.t0 + hours(27))';
    h = hours(t - tc.TestData.t0);
    acc = min(max(h - 6, 0), 6);
    airtc = -0.5 * ones(size(t));  airtc(h >= 9) = -5;
    WX = table(t, 0.5 + 0.01 * acc, airtc, airtc, 100 + 3 * acc, 2 * ones(size(t)), ...
        'VariableNames', {'timestamp', 'depth_m', 'airtc_c', 'temp_c', 'swe_mm', 'wind_ms'});
end


% ------------------------------------------------------------ statistics

function test_run_value_is_linear_median_of_ratios(tc)
    % Even count, unequal denominators: ratios {1, 10} -> linear median 5.5
    % -> 7.4036 dB (not the 9.961 dB ratio of summed powers, nor the 5 dB
    % median of the dB values). IQR bars from quantile([1 10], [.25 .75]) =
    % {1, 10}: asymmetric, 7.4036 dB down and 2.5964 dB up.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    V = pr_viewer(tc, pr_table(t, [1 100], [1 1000]));
    V.cb_runsd.Value = true;
    render(V, tc);
    h = series(V);
    verifyNumElements(tc, h, 1);
    verifyClass(tc, h, 'matlab.graphics.chart.primitive.ErrorBar');
    y = 10 * log10(5.5);
    verifyEqual(tc, h.YData, y, 'AbsTol', 1e-9);
    verifyEqual(tc, h.YNegativeDelta, y - 0, 'AbsTol', 1e-9);
    verifyEqual(tc, h.YPositiveDelta, 10 - y, 'AbsTol', 1e-9);
end

function test_odd_count_median_and_quartiles(tc)
    % Odd count: ratios {1, 2, 4, 8, 100} -> median 4 (6.0206 dB; the mean
    % 23 would give 13.6 dB); IQR bars at quantile 25 / 75 % of the linear
    % ratios, shown in dB.
    t = run_times(tc.TestData.t0 + hours(6), 5);
    r = [1 2 4 8 100];
    V = pr_viewer(tc, pr_table(t, ones(1, 5), r));
    V.cb_runsd.Value = true;
    render(V, tc);
    h = series(V);
    q = quantile(r, [0.25 0.5 0.75]);
    verifyEqual(tc, h.YData, 10 * log10(4), 'AbsTol', 1e-9);
    verifyEqual(tc, h.YNegativeDelta, 10 * log10(4) - 10 * log10(q(1)), 'AbsTol', 1e-9);
    verifyEqual(tc, h.YPositiveDelta, 10 * log10(q(3)) - 10 * log10(4), 'AbsTol', 1e-9);
    % IQR off -> plain line, same median.
    V.cb_runsd.Value = false;
    render(V, tc);
    h = series(V);
    verifyClass(tc, h, 'matlab.graphics.chart.primitive.Line');
    verifyEqual(tc, h.YData, 10 * log10(4), 'AbsTol', 1e-9);
end

function test_single_contributor_zero_spread(tc)
    t = run_times(tc.TestData.t0 + hours(6), 1);
    V = pr_viewer(tc, pr_table(t, 4, 2));
    V.cb_runsd.Value = true;
    render(V, tc);
    h = series(V);
    verifyEqual(tc, h.YData, 10 * log10(0.5), 'AbsTol', 1e-9);
    verifyEqual(tc, h.YNegativeDelta, 0);
end

function test_min_captures_counts_valid_contributors(tc)
    % A 15-row run with ONE valid ratio (others NaN / Inf / zero / one
    % negative / both negative): Min captures 10 hides it with a usable-power
    % message; Min captures 1 plots that capture's ratio.
    t = run_times(tc.TestData.t0 + hours(6), 15);
    p0 = [2, NaN, Inf, 0, -1, -2, 1, 1, 1, 1, 1, 1, 1, 1, 1];
    p1 = [1, 1,   1,   1, 1,  -4, NaN, Inf, 0, -1, NaN, NaN, NaN, NaN, NaN];
    V = pr_viewer(tc, pr_table(t, p0, p1));
    V.sp_minrun.Value = 10;
    render(V, tc);
    verify_message_only(tc, V, 'No run keeps >= 10 captures with usable full-band');
    V.sp_minrun.Value = 1;
    render(V, tc);
    h = series(V);
    verifyEqual(tc, h.YData, 10 * log10(0.5), 'AbsTol', 1e-9);
end

function test_invalid_run_does_not_contaminate_other(tc)
    % Run A all-invalid, run B valid: only run B plots.
    tA = run_times(tc.TestData.t0 + hours(6), 3);
    tB = run_times(tc.TestData.t0 + hours(8), 3);
    V = pr_viewer(tc, pr_table([tA; tB], [NaN NaN NaN 1 1 1], [1 1 1 2 2 2]));
    render(V, tc);
    h = series(V);
    verifyNumElements(tc, h, 1);
    verifyEqual(tc, h.XData, tB(1));
    verifyEqual(tc, h.YData, 10 * log10(2), 'AbsTol', 1e-9);
end

function test_all_invalid_message(tc)
    t = run_times(tc.TestData.t0 + hours(6), 3);
    V = pr_viewer(tc, pr_table(t, [0 0 0], [1 1 1]));
    render(V, tc);
    verify_message_only(tc, V, 'No usable full-band channel powers');
end


% ------------------------------------------------------------ band selection

function test_band_selection(tc)
    % Full band reads pow_*_fd (ratio 2); MUOS reads pow_*_fd_muos (ratio 10).
    t = run_times(tc.TestData.t0 + hours(6), 2);
    V = pr_viewer(tc, pr_table(t, [1 1], [2 2]));
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(2), 'AbsTol', 1e-9);
    verifySubstring(tc, main_ax(V).Title.String, 'full-band');
    V.dd_domain.Value = 'fd_muos';
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(10), 'AbsTol', 1e-9);
    verifySubstring(tc, main_ax(V).Title.String, 'MUOS-band');
end

function test_full_band_needs_only_power_columns(tc)
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = table(t, [1; 1], [3; 3], 'VariableNames', {'timestamp', 'pow_ch0_fd', 'pow_ch1_fd'});
    V = pr_viewer(tc, T);
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(3), 'AbsTol', 1e-9);
end

function test_missing_vs_all_nan_muos(tc)
    % MUOS columns absent -> re-run message; present but all NaN -> no
    % usable MUOS powers. Neither falls back to the full band.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = pr_table(t, [1 1], [2 2], [], [NaN NaN], [NaN NaN]);
    V = pr_viewer(tc, T);
    V.dd_domain.Value = 'fd_muos';
    render(V, tc);
    verify_message_only(tc, V, 'No usable MUOS-band channel powers');
    V.L1 = removevars(T, {'pow_ch0_fd_muos', 'pow_ch1_fd_muos'});
    render(V, tc);
    verify_message_only(tc, V, 'lacks pow_ch0_fd_muos / pow_ch1_fd_muos');
end

function test_missing_columns_message(tc)
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = removevars(pr_table(t, [1 1], [2 2]), {'pow_ch0_fd', 'pow_ch1_fd'});
    V = pr_viewer(tc, T);
    render(V, tc);
    verify_message_only(tc, V, 'lacks pow_ch0_fd / pow_ch1_fd');
end


% ------------------------------------------------------------ hour series

function test_one_series_per_populated_hour(tc)
    % Runs at 04:00 day 2, 02:00 day 1, 04:00 day 1, 02:00 day 2 (rows
    % shuffled): two series 02:00 / 04:00, ascending, each time-sorted and
    % colored hsv(24) at its hour.
    t0 = tc.TestData.t0;
    starts = t0 + [days(1) + hours(4), hours(2), hours(4), days(1) + hours(2)];
    t = [];  p1 = [];
    for k = 1:numel(starts)
        t = [t; run_times(starts(k), 2)];   %#ok<AGROW>
        p1 = [p1; k; k];                    %#ok<AGROW>
    end
    V = pr_viewer(tc, pr_table(t, ones(size(p1)), p1));
    render(V, tc);
    h = series(V);
    verifyNumElements(tc, h, 2);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'02:00', '04:00'});
    cmap = hsv(24);
    verifyEqual(tc, h(1).Color, cmap(3, :), 'AbsTol', 1e-12);
    verifyEqual(tc, h(2).Color, cmap(5, :), 'AbsTol', 1e-12);
    verifyEqual(tc, h(1).XData(:), [starts(2); starts(4)]);
    verifyEqual(tc, h(1).YData(:), 10 * log10([2; 4]), 'AbsTol', 1e-9);
    verifyEqual(tc, h(2).XData(:), [starts(3); starts(1)]);
end

function test_midnight_wrap_keeps_date(tc)
    % A run starting 23:50 joins the 00:00 series at its own date.
    ts = tc.TestData.t0 + hours(23) + minutes(50);
    V = pr_viewer(tc, pr_table(run_times(ts, 2), [1 1], [2 2]));
    render(V, tc);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'00:00'});
    verifyEqual(tc, series(V).XData, ts);
end

function test_filtered_first_capture_keeps_hour(tc)
    % Run 01:29:50 .. 01:30:30: the first capture fails the SNR cutoff. The
    % run stays in the 01:00 series at its full-record start (the first kept
    % capture, 01:30:00, would round to 02:00).
    ts = tc.TestData.t0 + hours(1) + minutes(29) + seconds(50);
    t = run_times(ts, 5);
    V = pr_viewer(tc, pr_table(t, ones(5, 1), [9 1 1 1 1], [5 20 20 20 20]));
    V.sp_snrcut.Value = 10;
    render(V, tc);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'01:00'});
    verifyEqual(tc, series(V).XData, ts);
    verifyEqual(tc, series(V).YData, 0, 'AbsTol', 1e-9);
end


function test_run_across_range_start(tc)
    % A run 23:59:30 .. 00:00:10 crosses the range start (00:00): only the
    % two in-range captures (ratios 1 and 4) feed the median, IQR and count;
    % the out-of-range ratio-9 captures do not. The point stays at the
    % full-record start (previous day, 00:00 series) and the axes keep the
    % selected limits.
    t0 = tc.TestData.t0;
    t = t0 + seconds([-30 -20 -10 0 10])';
    V = pr_viewer(tc, pr_table(t, ones(5, 1), [9 9 9 1 4]));
    V.cb_runsd.Value = true;
    V.sp_minrun.Value = 3;
    render(V, tc);
    verify_message_only(tc, V, 'No run keeps >= 3 captures');
    V.sp_minrun.Value = 2;
    render(V, tc);
    h = series(V);
    verifyEqual(tc, h.YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    verifyEqual(tc, h.YNegativeDelta, 10 * log10(2.5), 'AbsTol', 1e-9);   % q25 = 1
    verifyEqual(tc, h.YPositiveDelta, 10 * log10(4 / 2.5), 'AbsTol', 1e-9);
    verifyEqual(tc, h.XData, t(1));
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'00:00'});
    verifyEqual(tc, main_ax(V).XLim(1), t0);
end


% ------------------------------------------------------------ hour selection

function T = sched_and_off_runs(tc)
% Runs at 02:00, 04:00 and 03:10 (an odd hour), 2 captures each, ratios
% 2 / 4 / 8.
    t0 = tc.TestData.t0;
    t = [run_times(t0 + hours(2), 2); run_times(t0 + hours(4), 2); ...
         run_times(t0 + hours(3) + minutes(10), 2)];
    T = pr_table(t, ones(6, 1), [2 2 4 4 8 8]');
end

function hc = hour_box(V, h)
    hc = V.cb_hrsel([V.cb_hrsel.UserData] == h);
end

function test_hour_checkboxes_select_series(tc)
    % One box per hour, all on: 02:00, 03:00, 04:00 drawn. Unticking 04:00
    % drops that series; unticking 03:00 leaves 02:00 alone.
    V = pr_viewer(tc, sched_and_off_runs(tc));
    verifyEqual(tc, [V.cb_hrsel.UserData], 0:23);
    verifyTrue(tc, all([V.cb_hrsel.Value]));
    render(V, tc);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'02:00', '03:00', '04:00'});
    set(hour_box(V, 4), 'Value', false);
    render(V, tc);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'02:00', '03:00'});
    set(hour_box(V, 3), 'Value', false);
    render(V, tc);
    h = series(V);
    verifyNumElements(tc, h, 1);
    verifyEqual(tc, h.YData, 10 * log10(2), 'AbsTol', 1e-9);
end

function test_hour_selection_none_message(tc)
    V = pr_viewer(tc, sched_and_off_runs(tc));
    set(V.cb_hrsel, 'Value', false);
    set(hour_box(V, 6), 'Value', true);          % an hour with no runs
    render(V, tc);
    verify_message_only(tc, V, 'No runs at the selected run-start hours');
end

function test_hour_selection_after_min_captures(tc)
    % The hour filter acts on runs that already pass Min captures/run: the
    % 3-capture 04:00 run passes Min 3, the 2-capture 02:00 run does not.
    t0 = tc.TestData.t0;
    t = [run_times(t0 + hours(2), 2); run_times(t0 + hours(4), 3)];
    V = pr_viewer(tc, pr_table(t, ones(5, 1), [2 2 4 4 4]'));
    V.sp_minrun.Value = 3;
    set(hour_box(V, 4), 'Value', false);
    render(V, tc);
    verify_message_only(tc, V, 'No runs at the selected run-start hours');
end

function test_all_none_buttons(tc)
    % Each button sets every hour box and redraws the view itself.
    V = pr_viewer(tc, sched_and_off_runs(tc));
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    V.btn_hrsel_none.ButtonPushedFcn(V.btn_hrsel_none, []);
    verifyFalse(tc, any([V.cb_hrsel.Value]));
    verifySubstring(tc, msg_str(V), 'No runs at the selected run-start hours');
    V.btn_hrsel_all.ButtonPushedFcn(V.btn_hrsel_all, []);
    verifyTrue(tc, all([V.cb_hrsel.Value]));
    verifyNumElements(tc, series(V), 3);
end

function test_hour_boxes_count_days_and_grey_empty_hours(tc)
    % Runs at 02:00 on two days and 03:10 on one day (whole L1, outside the
    % one-day range too): 02:00 reads (2) and 03:00 (1), both enabled; every
    % other hour reads (0) and is disabled with its tick kept.
    t0 = tc.TestData.t0;
    t = [run_times(t0 + hours(2), 2); run_times(t0 + days(3) + hours(2), 2); ...
         run_times(t0 + hours(3) + minutes(10), 2)];
    V = pr_viewer(tc, pr_table(t, ones(6, 1), 2 * ones(6, 1)));
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, hour_box(V, 2).Text, '02:00 (2)');
    verifyEqual(tc, hour_box(V, 3).Text, '03:00 (1)');
    verifyEqual(tc, hour_box(V, 17).Text, '17:00 (0)');
    en = logical([V.cb_hrsel.Enable]);
    verifyEqual(tc, find(en) - 1, [2 3]);
    verifyTrue(tc, all([V.cb_hrsel.Value]));
end

function test_on_schedule_button(tc)
    % 02:00 runs on 4 days, 04:00 on 2, 03:10 on 1 (busiest 4, threshold 2):
    % On-schedule ticks 02:00 and 04:00 only and redraws without 03:00. The
    % button sits between All and None.
    t0 = tc.TestData.t0;
    t = [];
    for d = 0:3, t = [t; run_times(t0 + days(d) + hours(2), 2)]; end %#ok<AGROW>
    for d = 0:1, t = [t; run_times(t0 + days(d) + hours(4), 2)]; end %#ok<AGROW>
    t = [t; run_times(t0 + hours(3) + minutes(10), 2)];
    V = pr_viewer(tc, pr_table(t, ones(14, 1), 2 * ones(14, 1)));
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    btns = V.btn_hrsel_sched.Parent.Children;
    verifyEqual(tc, sort([V.btn_hrsel_all.Layout.Column, V.btn_hrsel_sched.Layout.Column, ...
                          V.btn_hrsel_none.Layout.Column]), [1 2 3]);
    verifyEqual(tc, V.btn_hrsel_sched.Layout.Column, 2);
    verifyNumElements(tc, btns, 3);
    V.btn_hrsel_sched.ButtonPushedFcn(V.btn_hrsel_sched, []);
    verifyEqual(tc, find([V.cb_hrsel.Value]) - 1, [2 4]);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'02:00', '04:00'});
end

function test_on_schedule_hours_helper(tc)
    % Threshold is a fraction of the busiest hour; no runs selects nothing.
    U = soop_viewer_util();
    nd = zeros(1, 24);  nd([1 3 4]) = [10 5 4];
    verifyEqual(tc, find(U.on_schedule_hours(nd, 0.5)), [1 3]);
    verifyFalse(tc, any(U.on_schedule_hours(zeros(1, 24), 0.5)));
end

function test_run_hour_days_helper(tc)
    % Two runs on one day at 02:00 count once; a 23:50 start rounds to hour 0;
    % NaT captures are ignored.
    U = soop_viewer_util();
    d = datetime(2026, 1, 1);
    t = [d + hours(2); d + hours(2) + minutes(10); d + hours(23) + minutes(50); NaT];
    n = U.run_hour_days(t, [1; 2; 3; 4]);
    verifyEqual(tc, n([1 3]), [1 1]);
    verifyEqual(tc, sum(n), 2);
end

function test_hour_block_row_visibility_and_height(tc)
    % The block is visible and expanded only on the ratio
    % view, and its selection persists after leaving and re-entering. The
    % ratio-mode dropdown sits in the block's first row and defaults to Raw.
    V = pr_viewer(tc, sched_and_off_runs(tc));
    verifyEqual(tc, V.dd_prmode.Parent, V.hrsel_row);
    verifyEqual(tc, V.dd_prmode.Layout.Row, 1);
    verifyEqual(tc, char(V.dd_prmode.Value), 'raw');
    verifyEqual(tc, V.dd_prmode.ItemsData, {'raw', 'gain', 'cal', 'all'});
    verifyEqual(tc, numel(V.hrsel_row.RowHeight), 6);
    g = V.hrsel_row.Parent;
    r = V.hrsel_row.Layout.Row;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.hrsel_row.Visible));
    verifyEqual(tc, g.RowHeight{r}, SoopViewerState.POWRATIO_HRSEL_PX);
    set(hour_box(V, 4), 'Value', false);
    V.dd_plot.Value = 'L1: Within-run phase scatter';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.hrsel_row.Visible));
    verifyEqual(tc, g.RowHeight{r}, 0);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyFalse(tc, hour_box(V, 4).Value);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyEqual(tc, cellstr(lg.String), {'02:00', '03:00'});
end


% ------------------------------------------------------------ filters

function test_snr_cutoff_before_median(tc)
    % The 5 dB capture (ratio 9) drops at a 10 dB cutoff, leaving ratios
    % {1, 4}: the median moves from 4 to 2.5.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    V = pr_viewer(tc, pr_table(t, [1 1 1], [1 4 9], [20 20 5]));
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(4), 'AbsTol', 1e-9);
    V.sp_snrcut.Value = 10;
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(2.5), 'AbsTol', 1e-9);
end

function test_relative_snr_and_overflow_order(tc)
    % Overflow-flagged cap_1 (SNR 60, ratio 16) is excluded before the
    % run-relative max reference, so the reference is 40 and cap_4 (SNR 34,
    % ratio 9) drops at 5 dB; cap_2/cap_3 (ratio 1) remain -> 0 dB. With the
    % overflow box off the reference is 60 and only cap_1 remains -> 12.04 dB.
    t = run_times(tc.TestData.t0 + hours(6), 4);
    V = pr_viewer(tc, pr_table(t, [1 1 1 1], [16 1 1 9], [60 40 40 34]));
    V.OVF = "cap_1";  V.OVF_ok = true;  V.cb_ovf.Value = true;
    V.cb_snrrel.Value = true;  V.sp_snrrel_db.Value = 5;
    V.dd_snrrel_ref.Value = 'max';
    render(V, tc);
    verifyEqual(tc, series(V).YData, 0, 'AbsTol', 1e-9);
    V.cb_ovf.Value = false;   % reference 60: cap_2..cap_4 all drop
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(16), 'AbsTol', 1e-9);
    verifyEqual(tc, series(V).XData, t(1));
end

function test_unusable_snr_schema(tc)
    % No snr_db column: the checked relative filter is inert and the cutoff
    % keeps every capture.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = removevars(pr_table(t, [1 1], [1 3]), 'snr_db');
    V = pr_viewer(tc, T);
    V.cb_snrrel.Value = true;  V.sp_snrcut.Value = 10;
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(2), 'AbsTol', 1e-9);
end

function test_filtered_bridge_keeps_run_identity(tc)
    % Captures at 0 / 20 / 40 min form one run; removing the 20-min bridge
    % leaves one 2-capture run, not two 1-capture runs.
    t = tc.TestData.t0 + hours(6) + minutes([0 20 40])';
    V = pr_viewer(tc, pr_table(t, [1 1 1], [2 9 2], [20 5 20]));
    V.sp_minrun.Value = 2;  V.sp_snrcut.Value = 10;
    render(V, tc);
    h = series(V);
    verifyNumElements(tc, h.YData, 1);
    verifyEqual(tc, h.YData, 10 * log10(2), 'AbsTol', 1e-9);
end


% ------------------------------------------------------------ weather / style

function test_weather_panels_shading_and_style(tc)
    % Snow (depth + SWE), temperature and wind panels stack under the ratio
    % panel, each shaded wet + cold, with linked x limits. Line x / Pt x
    % scale the series with and without error bars.
    t = [run_times(tc.TestData.t0 + hours(6), 2); run_times(tc.TestData.t0 + hours(8), 2)];
    V = pr_viewer(tc, pr_table(t, ones(4, 1), [1 2 3 4]'));
    V.dp2.Value = tc.TestData.t0;
    V.WX = wx_day(tc);
    V.cb_depth.Value = true;  V.cb_swe.Value = true;
    V.cb_airtc.Value = true;  V.cb_wind.Value = true;
    V.cb_wetsnow.Value = true;  V.cb_coldsnow.Value = true;
    render(V, tc);
    axs = findobj(V.panel, 'Type', 'axes');
    verifyNumElements(tc, axs, 4);
    for k = 1:numel(axs)
        verifyNumElements(tc, findobj(axs(k), 'Type', 'constantregion'), 2);
        verifyEqual(tc, axs(k).XLim, axs(end).XLim);
    end
    base = series(V);
    lw0 = base(1).LineWidth;  ms0 = base(1).MarkerSize;
    V.sp_linew.Value = 2;  V.sp_ptsz.Value = 3;
    render(V, tc);
    h = series(V);
    verifyEqual(tc, h(1).LineWidth, 2 * lw0, 'AbsTol', 1e-12);
    verifyEqual(tc, h(1).MarkerSize, 3 * ms0, 'AbsTol', 1e-12);
    V.cb_runsd.Value = true;
    render(V, tc);
    h = series(V);
    verifyClass(tc, h(1), 'matlab.graphics.chart.primitive.ErrorBar');
    verifyEqual(tc, h(1).LineWidth, 2 * lw0, 'AbsTol', 1e-12);
    verifyEqual(tc, h(1).MarkerSize, 3 * ms0, 'AbsTol', 1e-12);
end


% ------------------------------------------------------------ legend toggle

function V = two_hour_viewer(tc)
    t = [run_times(tc.TestData.t0 + hours(6), 2); run_times(tc.TestData.t0 + hours(8), 2)];
    V = pr_viewer(tc, pr_table(t, ones(4, 1), [1 1 2 2]'));
    V.dp2.Value = tc.TestData.t0;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
end

function click(lg, peer)
    lg.ItemHitFcn(lg, struct('Peer', peer));
end

function test_legend_toggle_and_restyle(tc)
    % After render_now the legend lists styled proxies; clicking an entry
    % hides the real series and dims the proxy; a redraw shows it again.
    % A hidden hour then survives repeated legend restyles without a redraw:
    % the proxy count stays one per entry, the dimmed entry still targets the
    % hidden series, and clicking the rebuilt entry shows it again.
    V = two_hour_viewer(tc);
    for sd_on = [false true]
        V.cb_runsd.Value = sd_on;
        V.CB.render_now(V);
        lg = findobj(V.fig, 'Type', 'legend');
        peers = lg.PlotChildren;
        verifyTrue(tc, all(strcmp({peers.Tag}, 'legendproxy')));
        h = series(V);
        click(lg, peers(1));
        verifyEqual(tc, char(h(1).Visible), 'off');
        verifyEqual(tc, char(peers(1).Visible), 'off');
        verifyEqual(tc, char(h(2).Visible), 'on');
        click(lg, peers(1));
        verifyEqual(tc, char(h(1).Visible), 'on');
        click(lg, peers(2));
        V.CB.render_now(V);
        verifyTrue(tc, all(strcmp({series(V).Visible}, 'on')));

        h = series(V);
        lg = findobj(V.fig, 'Type', 'legend');
        click(lg, lg.PlotChildren(1));
        for fs = [14 18 10]
            V.sp_fs_legend.Value = fs;
            V.U.apply_overrides(V);
            verifyNumElements(tc, findall(main_ax(V), 'Tag', 'legendproxy'), 2);
        end
        lg = findobj(V.fig, 'Type', 'legend');
        peers = lg.PlotChildren;
        verifyEqual(tc, peers(1).UserData, h(1));
        verifyEqual(tc, char(peers(1).Visible), 'off');
        verifyEqual(tc, char(h(1).Visible), 'off');
        click(lg, peers(1));
        verifyEqual(tc, char(h(1).Visible), 'on');
        verifyEqual(tc, char(peers(1).Visible), 'on');
    end
end

function test_legend_columns_survive_restyle(tc)
    % Six hour series -> a 2-column legend, kept through the render_now
    % proxy rebuild and a further restyle.
    t = [];
    for k = 0:5
        t = [t; run_times(tc.TestData.t0 + hours(2 * k), 2)];   %#ok<AGROW>
    end
    V = pr_viewer(tc, pr_table(t, ones(12, 1), 2 * ones(12, 1)));
    V.dp2.Value = tc.TestData.t0;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyTrue(tc, all(strcmp({lg.PlotChildren.Tag}, 'legendproxy')));
    verifyEqual(tc, lg.NumColumns, 2);
    V.U.apply_overrides(V);
    verifyEqual(tc, findobj(V.fig, 'Type', 'legend').NumColumns, 2);
end

function test_legend_toggle_with_shading(tc)
    % With snowfall shading the legend keeps the real series (not line-like);
    % an hour entry toggles its series, a shading entry does nothing.
    V = two_hour_viewer(tc);
    V.WX = wx_day(tc);
    V.cb_wetsnow.Value = true;
    V.CB.render_now(V);
    lg = findobj(V.fig, 'Type', 'legend');
    lg = lg(arrayfun(@(l) l.Axes == main_ax(V), lg));
    peers = lg.PlotChildren;
    h = series(V);
    verifyEqual(tc, peers(1), h(1));
    click(lg, peers(1));
    verifyEqual(tc, char(h(1).Visible), 'off');
    reg = peers(end);
    verifyEqual(tc, reg.Type, 'constantregion');
    click(lg, reg);
    verifyEqual(tc, char(reg.Visible), 'on');
end


% ------------------------------------------------------------ render_now

function test_render_now_rows_and_entry(tc)
    % Ratio view: shared within-run rows plus the std box; the point-color
    % rows hidden; weather boxes reset and Pt x 1 on entry, kept on refresh.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    V = pr_viewer(tc, pr_table(t, [1 1], [2 2]));
    V.cb_depth.Value = true;  V.cb_wind.Value = true;  V.sp_ptsz.Value = 3;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyFalse(tc, V.cb_depth.Value || V.cb_wind.Value);
    verifyEqual(tc, V.sp_ptsz.Value, 1);
    verifyTrue(tc, logical(V.cb_runsd.Visible));
    verifyFalse(tc, V.cb_runsd.Value);
    verifyFalse(tc, logical(V.hour_row.Visible));
    verifyFalse(tc, logical(V.snrcolor_row.Visible));
    for r = {'minrun_row', 'snowfall_row', 'warmring_row', 'wind_row', 'snrcut_row', ...
             'snrrel_row', 'ovf_row', 'style_row'}
        verifyTrue(tc, logical(V.(r{1}).Visible), r{1});
    end
    verifyTrue(tc, logical(V.cb_swe.Visible));
    verifyFalse(tc, logical(V.dd_agg.Enable));
    V.sp_ptsz.Value = 2;  V.cb_depth.Value = true;
    V.CB.render_now(V);
    verifyEqual(tc, V.sp_ptsz.Value, 2);
    verifyTrue(tc, V.cb_depth.Value);
end

function test_domain_pinned_every_render(tc)
    V = two_hour_viewer(tc);
    for dm = {'sinc', 'compare'}
        V.dd_domain.Value = dm{1};
        V.CB.render_now(V);
        verifyEqual(tc, char(V.dd_domain.Value), 'fd');
        verifySubstring(tc, main_ax(V).Title.String, 'full-band');
    end
    V.dd_domain.Value = 'fd_muos';
    V.CB.render_now(V);
    verifyEqual(tc, char(V.dd_domain.Value), 'fd_muos');
    verifySubstring(tc, main_ax(V).Title.String, 'MUOS-band');
end

function test_view_transitions(tc)
    % Candidates -> ratio -> phase scatter -> SNR series -> ratio with the
    % color boxes checked: no colorbar on the ratio view; the std box shows
    % only on the ratio view; entry Pt x is 1 (ratio) / 3 (phase scatter).
    V = two_hour_viewer(tc);
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_runsd.Visible));
    V.cb_hourcolor.Value = true;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEmpty(tc, findobj(V.fig, 'Type', 'colorbar'));
    verifyNotEmpty(tc, series(V));
    V.dd_plot.Value = 'L1: Within-run phase scatter';
    V.CB.render_now(V);
    verifyEqual(tc, V.sp_ptsz.Value, 3);
    verifyFalse(tc, logical(V.cb_runsd.Visible));
    verifyTrue(tc, logical(V.hour_row.Visible));
    verifyNotEmpty(tc, findobj(V.fig, 'Type', 'colorbar'));
    V.dd_plot.Value = 'L1: SNR time series';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_runsd.Visible));
    verifyFalse(tc, logical(V.wind_row.Visible));
    V.cb_snrcolor.Value = true;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, V.sp_ptsz.Value, 1);
    verifyEmpty(tc, findobj(V.fig, 'Type', 'colorbar'));
    verifyTrue(tc, logical(V.cb_runsd.Visible));
end

function test_render_now_missing_columns(tc)
    % Opening the view selects the MUOS band, whose power columns are absent.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    V = pr_viewer(tc, table(t, [20; 20], 'VariableNames', {'timestamp', 'snr_db'}));
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, V.dd_domain.Value, 'fd_muos');
    verify_message_only(tc, V, 'lacks pow_ch0_fd_muos / pow_ch1_fd_muos');
end


% ------------------------------------------------------------ catalog

function test_catalog_entry(tc)
    V = seeded_viewer(tc);
    names = {V.PLOT_INFO.name};
    i = find(strcmp(names, tc.TestData.kind));
    verifyNumElements(tc, i, 1);
    verifyEqual(tc, names{i - 1}, 'L1: Within-run phase scatter');
    verifyFalse(tc, V.PLOT_INFO(i).uses_agg || V.PLOT_INFO(i).uses_cap);
    verifyTrue(tc, V.U.is_wr_kind(tc.TestData.kind));
    verifyTrue(tc, V.U.plot_uses_domain(tc.TestData.kind));
end


% ------------------------------------------------------------ calibrated S_R/S_D
%
% Calibration fixture values: GPL_De = 4, GPL_Re = 1, P_DN = 2, P_RN = 1
% (ADC^2, both bands). A capture with P_D = 10, P_R = 6 then has
% S_R/S_D = ((6 - 1)/1) / ((10 - 2)/4) = 2.5 and direct excess SNR
% 10*log10(8/2) = 6.02 dB.

function T = cal_l1(t, pd, pr, sid)
% L1 rows at times t with full-band and MUOS powers pd / pr and session_id
% sid (string, scalar or per row).
    n = numel(t);
    T = pr_table(t, pd, pr, [], pd(:), pr(:));
    if isscalar(sid), sid = repmat(string(sid), n, 1); end
    T.session_id = string(sid(:));
end

function C = cal_rows(t, sid, vals, ovf)
% Calib rows at times t, session sid; vals = [GPL_De GPL_Re P_DN P_RN]
% (one row per t, or one row for all) written to both band suffixes.
    n = numel(t);
    if size(vals, 1) == 1, vals = repmat(vals, n, 1); end
    if nargin < 4, ovf = zeros(n, 1); end
    if isscalar(sid), sid = repmat(string(sid), n, 1); end
    C = table(t(:), "UHF__NL_" + string((1:n)'), uint8(ovf(:)), string(sid(:)), ...
              'VariableNames', {'timestamp', 'nl_base', 'overflow_flag', 'session_id'});
    for b = {'_fd', '_fd_muos'}
        C.(['GPL_De' b{1}]) = vals(:, 1);
        C.(['GPL_Re' b{1}]) = vals(:, 2);
        C.(['P_DN'   b{1}]) = vals(:, 3);
        C.(['P_RN'   b{1}]) = vals(:, 4);
    end
end

function V = cal_viewer(tc, T, CAL, mode, l1_manifest)
% Ratio view with L1 T, calib CAL and ratio mode mode; writes the calib
% operator manifest and, unless l1_manifest is false, a matching attested L1
% manifest in the (shared) product dir.
    if nargin < 5, l1_manifest = true; end
    V = pr_viewer(tc, T);
    V.CAL = CAL;
    V.dd_prmode.Value = mode;
    O = operator_manifest();
    clear_manifests(tc);
    m = O.build(V.cfg, 'none', 'compute_calib');
    m.calib_schema = 'v7';  m.bandmatch_valid = true;
    O.write(fullfile(V.cfg.out_dir, O.CALIB_NAME), m);
    if l1_manifest
        O.write(fullfile(V.cfg.out_dir, O.L1_NAME), O.build(V.cfg, 'none', 'attested'));
    end
    tc.addTeardown(@() clear_manifests(tc));
end

function clear_manifests(tc)
    O = operator_manifest();
    for f = {O.CALIB_NAME, O.L1_NAME}
        p = fullfile(tc.TestData.dir, f{1});
        if isfile(p), delete(p); end
    end
end

function ax = cal_ax(V)
% Calibrated panel: the top panel in Calibrated mode, the third in All.
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    if strcmp(V.dd_prmode.Value, 'all'), ax = axs(3); else, ax = axs(1); end
end

function ax = gain_ax(V)
% Gain-corrected panel: the top panel in Gain-corrected mode, the second in All.
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    if strcmp(V.dd_prmode.Value, 'all'), ax = axs(2); else, ax = axs(1); end
end

function h = gain_series(V)
    h = flipud(findobj(gain_ax(V), 'Tag', 'pr_hour'));
end

function h = cal_series(V)
    h = flipud(findobj(cal_ax(V), 'Tag', 'pr_hour'));
end

function s = note_str(ax)
    tx = findobj(ax, 'Tag', 'pr_note');
    if isempty(tx), s = ''; else, s = strjoin(cellstr(tx.String), ' | '); end
end

function test_cal_value_and_legacy_own_run_join(tc)
    % Legacy-flat run at 06:00 with calibration pairs at 05:59 and 06:03
    % (P_DN 1.5 / 2.5 -> run median 2); a closer pair of the NEXT run (08:00,
    % P_DN 9) is never borrowed. Expected S_R/S_D = 2.5, with no panel note.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 10 10], [6 6 6], "legacy-flat");
    tc6 = tc.TestData.t0 + hours(6) + minutes([-1; 3]);
    CAL = [cal_rows(tc6, "legacy-flat", [4 1 1.5 1; 4 1 2.5 1]); ...
           cal_rows(tc.TestData.t0 + hours(8), "legacy-flat", [4 1 9 1])];
    V = cal_viewer(tc, T, CAL, 'cal');
    render(V, tc);
    h = cal_series(V);
    verifyNumElements(tc, h, 1);
    verifyEqual(tc, h.YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    verifySubstring(tc, cal_ax(V).YLabel.String, 'S_R / S_D');
    verifyEqual(tc, note_str(cal_ax(V)), '');
end

function test_cal_keyed_exact_session_only(tc)
    % Keyed capture session 20260101/060000: its own pair is 20 min away, a
    % different session's pair 1 min away (wrong values) -> own pair used. A
    % keyed capture whose session has no pair stays uncalibrated.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "20260101/060000");
    CAL = [cal_rows(tc.TestData.t0 + hours(6) + minutes(20), "20260101/060000", [4 1 2 1]); ...
           cal_rows(tc.TestData.t0 + hours(6) + minutes(1),  "20260101/060100", [1 1 9 9])];
    V = cal_viewer(tc, T, CAL, 'cal');
    render(V, tc);
    verifyEqual(tc, cal_series(V).YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    V.CAL = CAL(2, :);
    render(V, tc);
    verify_message_only(tc, V, 'No captures with a usable full-band calibration');
end

function test_cal_unknown_and_missing_sessions_uncalibrated(tc)
    % Unknown, malformed or absent session ids never join a calibration,
    % even with a pair in the same minute; the raw panel is unaffected.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    CAL = cal_rows(tc.TestData.t0 + hours(6), "legacy-flat", [4 1 2 1]);
    for sid = ["unknown", "bad/key", " "]
        V = cal_viewer(tc, cal_l1(t, [10 10], [6 6], sid), CAL, 'cal');
        render(V, tc);
        verify_message_only(tc, V, 'No captures with a usable full-band calibration');
    end
    T = removevars(cal_l1(t, [10 10], [6 6], "legacy-flat"), 'session_id');
    V = cal_viewer(tc, T, CAL, 'all');
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(0.6), 'AbsTol', 1e-9);
    verifyNotEmpty(tc, findobj(cal_ax(V), 'Tag', 'pr_panelmsg'));
end

function test_cal_notes_count_selected_hours(tc)
    % P_DN = 2: the 06:00 run has 2 captures below the direct excess SNR
    % guard (P_D 3), the 08:00 run 1 (and 1 kept). With both hours the note
    % counts 3; unticking 06:00 counts only the 08:00 run's 1.
    t6 = run_times(tc.TestData.t0 + hours(6), 2);
    t8 = run_times(tc.TestData.t0 + hours(8), 2);
    T = cal_l1([t6; t8], [3 3 3 10], [6 6 6 6], "legacy-flat");
    CAL = cal_rows([t6(1); t8(1)] - minutes(1), "legacy-flat", [4 1 2 1]);
    V = cal_viewer(tc, T, CAL, 'cal');
    render(V, tc);
    verifySubstring(tc, note_str(cal_ax(V)), '3 capture(s) below direct excess SNR 0 dB');
    set(hour_box(V, 6), 'Value', false);
    render(V, tc);
    verifySubstring(tc, note_str(cal_ax(V)), '1 capture(s) below direct excess SNR 0 dB');
end

function test_cal_rejects_overflow_and_invalid_rows(tc)
    % Pairs with overflow, P_DN <= 0, negative P_RN, non-positive GPL or NaN
    % are dropped before the run median; the clean pair alone sets the value.
    % Dropped pairs are not reported in the panel note.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    tt = tc.TestData.t0 + hours(6) + minutes((-6:0)');
    vals = [4 1 2 1; 4 1 50 1; 4 1 0 1; 4 1 -1 1; 4 1 2 -1; 0 1 2 1; 4 NaN 2 1];
    ovf  = [0; 1; 0; 0; 0; 0; 0];
    V = cal_viewer(tc, T, cal_rows(tt, "legacy-flat", vals, ovf), 'cal');
    render(V, tc);
    verifyEqual(tc, cal_series(V).YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    verifyEqual(tc, note_str(cal_ax(V)), '');
end

function test_cal_direct_snr_guard(tc)
    % P_DN = 2: P_D = 2 (no excess), 3 (-3 dB), 4 (0 dB, kept at the 0 dB
    % default), 10 (6 dB). One-capture runs; only P_D = 4 and 10 plot.
    starts = tc.TestData.t0 + hours([0; 2; 4; 6]);
    T = cal_l1(starts, [2 3 4 10], [6 6 6 6], "legacy-flat");
    CAL = cal_rows(starts + minutes(1), "legacy-flat", [4 1 2 1]);
    V = cal_viewer(tc, T, CAL, 'cal');
    render(V, tc);
    h = cal_series(V);
    x = [h.XData];  y = [h.YData];
    verifyEqual(tc, sort(x(isfinite(y))), starts(3:4)');
    verifyEqual(tc, y(x == starts(3)), 10 * log10((5/1) / (2/4)), 'AbsTol', 1e-9);
    verifySubstring(tc, note_str(cal_ax(V)), '2 capture(s) below direct excess SNR 0 dB');
    % Min direct SNR -4 dB also keeps P_D = 3 (-3.01 dB); the spinner is
    % disabled on Raw.
    V.sp_dsnr.Value = -4;
    render(V, tc);
    h = cal_series(V);
    x = [h.XData];  y = [h.YData];
    verifyEqual(tc, sort(x(isfinite(y))), starts(2:4)');
    verifySubstring(tc, note_str(cal_ax(V)), '1 capture(s) below direct excess SNR -4 dB');
    verifyEqual(tc, V.sp_dsnr.Parent, V.hrsel_row);
    verifyEqual(tc, V.sp_dsnr.Value, -4);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.sp_dsnr.Enable));
    % Under All, the spinner's own callback redraws the Calibrated note.
    V.dd_prmode.Value = 'all';
    V.sp_dsnr.Value = 0;
    V.sp_dsnr.ValueChangedFcn(V.sp_dsnr, []);
    verifySubstring(tc, note_str(cal_ax(V)), '2 capture(s) below direct excess SNR 0 dB');
    V.sp_dsnr.Value = -4;
    V.sp_dsnr.ValueChangedFcn(V.sp_dsnr, []);
    verifySubstring(tc, note_str(cal_ax(V)), '1 capture(s) below direct excess SNR -4 dB');
    V.dd_prmode.Value = 'raw';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.sp_dsnr.Enable));
end

function test_cal_negative_reflected_excess_retained(tc)
    % P_R < P_RN gives a negative linear ratio that still counts: ratios
    % {-0.25, 2.5, 5} -> median 2.5 and 3 contributors (Min captures 3).
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 10 10], [0.5 6 11], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'cal');
    V.sp_minrun.Value = 3;
    render(V, tc);
    verifyEqual(tc, cal_series(V).YData, 10 * log10(2.5), 'AbsTol', 1e-9);
end

function test_cal_nonpositive_median_hidden_with_note(tc)
    % Run A median <= 0 (ratios {-0.25, -0.25, 2.5}) is hidden and counted;
    % run B plots. With only run A selected the panel says so.
    tA = run_times(tc.TestData.t0 + hours(6), 3);
    tB = run_times(tc.TestData.t0 + hours(8), 3);
    T = cal_l1([tA; tB], 10 * ones(6, 1), [0.5 0.5 6 6 6 6], "legacy-flat");
    CAL = cal_rows([tA(1); tB(1)] - minutes(1), "legacy-flat", [4 1 2 1]);
    V = cal_viewer(tc, T, CAL, 'cal');
    render(V, tc);
    h = cal_series(V);
    y = [h.YData];
    verifyEqual(tc, y(isfinite(y)), 10 * log10(2.5), 'AbsTol', 1e-9);
    verifySubstring(tc, note_str(cal_ax(V)), '1 run(s) with median ratio <= 0');
    set(hour_box(V, 8), 'Value', false);
    render(V, tc);
    verifySubstring(tc, findobj(cal_ax(V), 'Tag', 'pr_panelmsg').String, ...
                    'Every selected run has a median ratio <= 0');
end

function test_cal_clipped_lower_quartile_marked(tc)
    % Ratios {-5, -1.25, 2.5, 5, 5}: median 2.5 > 0, q25 = -2.19 <= 0 -> the
    % lower bar runs to the fixed axis floor (finite delta) and a 'v' marker
    % flags it.
    t = run_times(tc.TestData.t0 + hours(6), 5);
    T = cal_l1(t, 10 * ones(5, 1), [-9 -1.5 6 11 11], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'cal');
    V.cb_runsd.Value = true;
    render(V, tc);
    ax = cal_ax(V);
    h = cal_series(V);
    verifyEqual(tc, h.YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    verifyTrue(tc, isfinite(h.YNegativeDelta) && h.YNegativeDelta > 0);
    verifyEqual(tc, h.YData - h.YNegativeDelta, ax.YLim(1), 'AbsTol', 1e-9);
    verifyEqual(tc, char(ax.YLimMode), 'manual');
    mk = findall(ax, 'Tag', 'pr_clip');
    verifyNumElements(tc, mk, 1);
    verifyEqual(tc, mk.YData, ax.YLim(1), 'AbsTol', 1e-9);
end

function test_cal_band_selection(tc)
    % MUOS domain uses the _fd_muos calibration columns.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    CAL = cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]);
    CAL.P_RN_fd_muos(:) = 3;    % MUOS: ((6-3)/1)/((10-2)/4) = 1.5
    V = cal_viewer(tc, T, CAL, 'cal');
    V.dd_domain.Value = 'fd_muos';
    render(V, tc);
    verifyEqual(tc, cal_series(V).YData, 10 * log10(1.5), 'AbsTol', 1e-9);
    verifySubstring(tc, cal_ax(V).Title.String, 'MUOS-band');
end

function test_cal_missing_columns_and_manifests(tc)
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    CAL = cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]);
    O = operator_manifest();
    % Each missing band-matched column -> re-run message.
    for f = {'GPL_De_fd', 'GPL_Re_fd', 'P_DN_fd', 'P_RN_fd'}
        V = cal_viewer(tc, T, removevars(CAL, f{1}), 'cal');
        render(V, tc);
        verify_message_only(tc, V, 'Re-run compute_calib');
    end
    % Empty calib table.
    V = cal_viewer(tc, T, table(), 'cal');
    render(V, tc);
    verify_message_only(tc, V, 'Re-run compute_calib');
    % No calib manifest.
    V = cal_viewer(tc, T, CAL, 'cal');
    delete(fullfile(V.cfg.out_dir, O.CALIB_NAME));
    render(V, tc);
    verify_message_only(tc, V, O.CALIB_NAME);
    % No L1 manifest -> drawn, with no note.
    V = cal_viewer(tc, T, CAL, 'cal', false);
    render(V, tc);
    verifyEqual(tc, cal_series(V).YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    verifyEqual(tc, note_str(cal_ax(V)), '');
    % Operator mismatch (different MUOS bands) -> unavailable, raw kept in Both.
    V = cal_viewer(tc, T, CAL, 'all');
    cfg2 = V.cfg;  cfg2.muos_bands = 1e6 * [369 371];
    O.write(fullfile(V.cfg.out_dir, O.L1_NAME), O.build(cfg2, 'none', 'attested'));
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(0.6), 'AbsTol', 1e-9);
    verifySubstring(tc, findobj(cal_ax(V), 'Tag', 'pr_panelmsg').String, 'muos_bands');
    % Gated L1 -> unavailable.
    V = cal_viewer(tc, T, CAL, 'cal');
    cfg3 = V.cfg;  cfg3.gating_toggle = true;  cfg3.gating_mode = 'quiet';
    cfg3.gating_window_ms = 0.5;  cfg3.gating_transition_ms = 2;
    O.write(fullfile(V.cfg.out_dir, O.L1_NAME), O.build(cfg3, 'none', 'attested'));
    render(V, tc);
    verify_message_only(tc, V, 'time-domain gated');
end

function test_all_panels_independent_minimum(tc)
    % 3 captures, only 1 calibrated (others lack DSNR): Min captures 2 keeps
    % the raw panel, the calibrated panel shows its own message; the legend
    % lives on the top (raw) panel and toggles the hour on both panels.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 2 2], [6 6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'all');
    V.sp_minrun.Value = 2;
    V.dp2.Value = tc.TestData.t0;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    axs = findobj(V.panel, 'Type', 'axes');
    verifyNumElements(tc, axs, 3);
    verifyNotEmpty(tc, series(V));
    verifyTrue(tc, isfinite(series(V).YData));
    verifySubstring(tc, findobj(cal_ax(V), 'Tag', 'pr_panelmsg').String, ...
                    'No run keeps >= 2 captures with usable MUOS-band calibrated ratios');
    V.sp_minrun.Value = 1;
    V.CB.render_now(V);
    hr = series(V);  hc = cal_series(V);
    verifyEqual(tc, hc.YData, 10 * log10(2.5), 'AbsTol', 1e-9);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyNumElements(tc, lg, 1);
    verifyEqual(tc, lg.Axes, main_ax(V));
    click(lg, lg.PlotChildren(1));
    verifyEqual(tc, char(hr.Visible), 'off');
    verifyEqual(tc, char(hc.Visible), 'off');
    click(lg, lg.PlotChildren(1));
    verifyEqual(tc, char(hc.Visible), 'on');
    axs = findobj(V.panel, 'Type', 'axes');
    verifyEqual(tc, axs(1).XLim, axs(2).XLim);
    verifyEqual(tc, axs(1).XLim, axs(3).XLim);
end

function test_all_with_weather_tiles(tc)
    % All + a weather tile: four linked axes, shading on the three ratio panels.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'all');
    V.WX = wx_day(tc);
    set([V.cb_depth, V.cb_swe, V.cb_airtc, V.cb_tempc], 'Value', false);
    V.cb_wind.Value = true;  V.cb_wetsnow.Value = true;
    render(V, tc);
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    verifyNumElements(tc, axs, 4);
    for k = 1:3
        verifyNotEmpty(tc, findobj(axs(k), 'Type', 'constantregion'));
    end
    verifyEqual(tc, axs(4).YLabel.String, 'Wind (m/s)');
end

% ------------------------------------------------------------ gain-corrected

function test_gain_corrected_value(tc)
    % Gain-corrected r = (P_R/P_D) * (GPL_De/GPL_Re) = (6/10) * (4/1) = 2.4;
    % receiver noise is not subtracted (S_R/S_D would be 2.5).
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 10 10], [6 6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'gain');
    render(V, tc);
    h = gain_series(V);
    verifyNumElements(tc, h, 1);
    verifyEqual(tc, h.YData, 10 * log10(2.4), 'AbsTol', 1e-9);
    verifySubstring(tc, gain_ax(V).Title.String, 'Gain-corrected');
    verifyNumElements(tc, findobj(V.panel, 'Type', 'axes'), 1);
end

function test_gain_corrected_ignores_dsnr_guard(tc)
    % P_D = 3 is below the 0 dB direct excess SNR (P_DN = 2), so it drops
    % from Calibrated but stays in Gain-corrected: (6/3) * 4 = 8.
    t = run_times(tc.TestData.t0 + hours(6), 1);
    T = cal_l1(t, 3, 6, "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'all');
    render(V, tc);
    verifyEqual(tc, gain_series(V).YData, 10 * log10(8), 'AbsTol', 1e-9);
    verifyNotEmpty(tc, findobj(cal_ax(V), 'Tag', 'pr_panelmsg'));
    verifyEqual(tc, note_str(gain_ax(V)), '');
end

function test_gain_corrected_needs_own_run_calibration(tc)
    % Unknown session: no calibration -> the gain panel shows its message;
    % the raw panel (top) still draws. Missing GPL column -> re-run message.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    CAL = cal_rows(tc.TestData.t0 + hours(6), "legacy-flat", [4 1 2 1]);
    V = cal_viewer(tc, cal_l1(t, [10 10], [6 6], "unknown"), CAL, 'all');
    render(V, tc);
    verifyEqual(tc, series(V).YData, 10 * log10(0.6), 'AbsTol', 1e-9);
    verifySubstring(tc, findobj(gain_ax(V), 'Tag', 'pr_panelmsg').String, ...
                    'No captures with usable full-band channel powers and a usable calibration');
    V = cal_viewer(tc, cal_l1(t, [10 10], [6 6], "legacy-flat"), removevars(CAL, 'GPL_Re_fd'), 'gain');
    render(V, tc);
    verify_message_only(tc, V, 'Gain-corrected: the calib product lacks');
end

function test_cal_note_counts_runs_without_calibration(tc)
    % Runs at 06:00 (2 captures, own pair), 08:00 (3 captures) and 10:00
    % (2 captures), the last two with only overflow-flagged pairs: both the
    % calibrated and gain-corrected notes report 2 runs (5 captures) not
    % drawn; unticking 10:00 leaves 1 run (3 captures).
    t6 = run_times(tc.TestData.t0 + hours(6), 2);
    t8 = run_times(tc.TestData.t0 + hours(8), 3);
    t10 = run_times(tc.TestData.t0 + hours(10), 2);
    T = cal_l1([t6; t8; t10], 10 * ones(7, 1), 6 * ones(7, 1), "legacy-flat");
    CAL = cal_rows([t6(1); t8(1); t10(1)] - minutes(1), "legacy-flat", [4 1 2 1], [0; 1; 1]);
    V = cal_viewer(tc, T, CAL, 'all');
    V.sp_minrun.Value = 1;
    render(V, tc);
    expect = '2 run(s) not drawn: no own-run calibration (5 capture(s))';
    verifySubstring(tc, note_str(cal_ax(V)), expect);
    verifySubstring(tc, note_str(gain_ax(V)), expect);
    set(hour_box(V, 10), 'Value', false);
    render(V, tc);
    verifySubstring(tc, note_str(cal_ax(V)), ...
                    '1 run(s) not drawn: no own-run calibration (3 capture(s))');
end

function test_gain_corrected_muos_band(tc)
    % MUOS domain uses GPL_*_fd_muos: (6/10) * (8/1) = 4.8.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    CAL = cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]);
    CAL.GPL_De_fd_muos(:) = 8;
    V = cal_viewer(tc, cal_l1(t, [10 10], [6 6], "legacy-flat"), CAL, 'gain');
    V.dd_domain.Value = 'fd_muos';
    render(V, tc);
    verifyEqual(tc, gain_series(V).YData, 10 * log10(4.8), 'AbsTol', 1e-9);
end


% ------------------------------------------------------------ separate P_D / P_R

function [yd, yr, axs] = split_y(V)
% Run values on the direct (top) and reflected (second) split panels.
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    yd = findobj(axs(1), 'Tag', 'pr_hour').YData;
    yr = findobj(axs(2), 'Tag', 'pr_hour').YData;
end

function test_split_raw_panels_share_ratio_captures(tc)
    % Raw split, one run with P_D {10, 20, 30} and P_R {6, 6, -1}: the third
    % capture has no valid ratio, so both panels use the first two (P_D
    % median 15, P_R median 6), shown in dBFS: 10*log10(P / (3/8 * 32767^2)).
    % Direct on top, x-linked, one hour legend on the top panel.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    V = pr_viewer(tc, pr_table(t, [10 20 30], [6 6 -1]));
    V.cb_prsplit.Value = true;
    render(V, tc);
    [yd, yr, axs] = split_y(V);
    verifyNumElements(tc, axs, 2);
    p_fs = 3/8 * 32767^2;
    verifyEqual(tc, [yd yr], 10 * log10([15 6] / p_fs), 'AbsTol', 1e-9);
    verifyEqual(tc, axs(1).YLabel.String, 'P_D (dBFS)');
    verifyEqual(tc, axs(2).YLabel.String, 'P_R (dBFS)');
    verifySubstring(tc, axs(1).Title.String, 'Direct power P_D');
    verifySubstring(tc, axs(2).Title.String, 'Reflected power P_R');
    verifyEqual(tc, axs(1).XLim, axs(2).XLim);
    lg = findobj(V.fig, 'Type', 'legend');
    verifyNumElements(tc, lg, 1);
    verifyEqual(tc, lg.Axes, axs(1));
end

function test_split_gain_and_cal_terms(tc)
    % GPL_De 4, GPL_Re 1, P_DN 2, P_RN 1 with P_D 10, P_R 6: calibrated
    % S_D = 8/4 = 2 and S_R = 5/1 = 5; gain-corrected P_D/GPL_De = 2.5 and
    % P_R/GPL_Re = 6.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 10 10], [6 6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'cal');
    V.cb_prsplit.Value = true;
    render(V, tc);
    [yd, yr, axs] = split_y(V);
    verifyEqual(tc, [yd yr], 10 * log10([2 5]), 'AbsTol', 1e-9);
    verifyEqual(tc, axs(2).YLabel.String, 'S_R (dB)');
    V.dd_prmode.Value = 'gain';
    render(V, tc);
    [yd, yr, axs] = split_y(V);
    verifyEqual(tc, [yd yr], 10 * log10([2.5 6]), 'AbsTol', 1e-9);
    verifyEqual(tc, axs(2).YLabel.String, 'P_R / GPL_{Re} (dB)');
end

function test_split_controls_and_all_mode(tc)
    % The split box sits on row 2 of the ratio block. Under All, render_now
    % disables it (tick kept) and three ratio panels draw; Raw re-enables it
    % and draws the two split panels.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'all');
    V.dp2.Value = tc.TestData.t0;
    V.cb_prsplit.Value = true;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, V.cb_prsplit.Parent, V.hrsel_row);
    verifyEqual(tc, V.cb_prsplit.Layout.Row, 2);
    verifyFalse(tc, logical(V.cb_prsplit.Enable));
    verifyTrue(tc, V.cb_prsplit.Value);
    verifyNumElements(tc, findobj(V.panel, 'Type', 'axes'), 3);
    V.dd_prmode.Value = 'raw';
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_prsplit.Enable));
    verifyNumElements(tc, findobj(V.panel, 'Type', 'axes'), 2);
end


% ------------------------------------------------------------ AboveFreezing

function WX = wx_temps(tc, t_h, air, tmp)
% Weather rows at t0 + t_h (hours, or a duration) with AirTC air and Temp_C
% tmp (deg C); depth / SWE / wind flat.
    if ~isduration(t_h), t_h = hours(t_h); end
    t = tc.TestData.t0 + t_h(:);
    n = numel(t);
    WX = table(t, 0.5 * ones(n, 1), air(:), tmp(:), 100 * ones(n, 1), ...
        2 * ones(n, 1), 'VariableNames', ...
        {'timestamp', 'depth_m', 'airtc_c', 'temp_c', 'swe_mm', 'wind_ms'});
    WX = sortrows(WX, 'timestamp');
end

function WX = wx_warm_8(tc)
% 15-min weather 03:00 (day before) .. 03:00 (next day): AirTC +2 C from
% 07:30 to 08:30, -3 C otherwise; Temp_C always -3 C.
    th = (-3 : 0.25 : 27)';
    air = -3 * ones(size(th));  air(th >= 7.5 & th <= 8.5) = 2;
    WX = wx_temps(tc, th, air, -3 * ones(size(th)));
end

function V = abvfrz_viewer(tc, WX)
% Ratio view, runs at 06:00 / 08:00 / 10:00 (2 captures each, ratio 2 / 4 /
% 8), one-day range, AboveFreezing + AirTC ticked.
    t = [run_times(tc.TestData.t0 + hours(6), 2); ...
         run_times(tc.TestData.t0 + hours(8), 2); ...
         run_times(tc.TestData.t0 + hours(10), 2)];
    V = pr_viewer(tc, pr_table(t, ones(6, 1), [2 2 4 4 8 8]'));
    V.dp2.Value = tc.TestData.t0;
    V.WX = WX;
    V.cb_abvfrz.Value = true;  V.cb_warmring.Value = true;
    V.cb_airtc.Value = true;  V.cb_tempc.Value = false;
end

function [x, y] = ring_pts(ax)
% Finite warm-ring marker coordinates on axes ax (all hour layers), by time.
    h = findall(ax, 'Tag', 'pr_warm');
    x = NaT(0, 1);  y = zeros(0, 1);
    for k = 1:numel(h)
        xd = h(k).XData(:);  yd = h(k).YData(:);
        f = isfinite(yd);
        x = [x; xd(f)];  y = [y; yd(f)];   %#ok<AGROW>
    end
    [x, o] = sort(x);  y = y(o);
end

function s = leg_strings(V)
% Legend entries of the top ratio panel.
    lg = findobj(V.fig, 'Type', 'legend');
    lg = lg(arrayfun(@(l) l.Axes == main_ax(V), lg));
    s = lg.String;
end

function test_abvfrz_bands_every_panel_and_snowfall_suppressed(tc)
    % AirTC warm 07:30-08:30: one orange region on the ratio panel and on the
    % snow, temperature and wind tiles; Wet / Cold ticked draw nothing; the
    % temperature tile keeps its AirTC line and dashed 0 C reference.
    % Unchecking AboveFreezing restores the snowfall regions.
    V = abvfrz_viewer(tc, wx_day(tc));
    V.WX.airtc_c(hours(V.WX.timestamp - tc.TestData.t0) >= 7.5 & ...
                 hours(V.WX.timestamp - tc.TestData.t0) <= 8.5) = 2;
    V.cb_depth.Value = true;  V.cb_wind.Value = true;
    V.cb_wetsnow.Value = true;  V.cb_coldsnow.Value = true;
    render(V, tc);
    axs = findobj(V.panel, 'Type', 'axes');
    verifyNumElements(tc, axs, 4);
    sp = V.U.freeze_spans(V.WX.timestamp, V.U.abvfrz_level(V.WX, [true false], 0));
    verifyEqual(tc, size(sp, 1), 1);
    for k = 1:numel(axs)
        r = findobj(axs(k), 'Type', 'constantregion');
        verifyNumElements(tc, r, 1);
        verifyEqual(tc, r.FaceColor, [1.0 0.55 0.10], 'AbsTol', 1e-12);
        verifyEqual(tc, r.Value, sp);
        verifyEqual(tc, axs(k).XLim, axs(end).XLim);
    end
    taxs = axs(arrayfun(@(a) contains(a.YLabel.String, 'Temp'), axs));
    verifyNumElements(tc, taxs, 1);
    verifyNumElements(tc, findobj(taxs, 'Type', 'line'), 1);
    verifyNotEmpty(tc, findobj(taxs, 'Type', 'constantline'));
    verifyTrue(tc, any(contains(leg_strings(V), '> 0')));
    V.cb_abvfrz.Value = false;
    render(V, tc);
    r = findobj(main_ax(V), 'Type', 'constantregion');
    fc = vertcat(r.FaceColor);
    verifyTrue(tc, ismember([0.00 0.45 0.74], fc, 'rows'));
    verifyFalse(tc, ismember([1.0 0.55 0.10], fc, 'rows'));
end

function test_abvfrz_rings_follow_warm_runs(tc)
    % Only the 08:00 run is warm: one ring at its plotted point, the hour
    % color kept; Pt x 3 scales the ring with the series; Warm rings off
    % removes rings and key but keeps the band.
    V = abvfrz_viewer(tc, wx_warm_8(tc));
    render(V, tc);
    [x, y] = ring_pts(main_ax(V));
    verifyEqual(tc, x, tc.TestData.t0 + hours(8));
    verifyEqual(tc, y, 10 * log10(4), 'AbsTol', 1e-9);
    h = series(V);
    verifyEqual(tc, h(2).Color, h(2).MarkerFaceColor);
    rg = findall(main_ax(V), 'Tag', 'pr_warm');
    verifyEqual(tc, rg.UserData, 8);
    verifyEqual(tc, rg.MarkerFaceColor, 'none');
    verifyEqual(tc, rg.MarkerSize, SoopViewerState.WARM_RING_MARKER_SIZE, 'AbsTol', 1e-12);
    verifyTrue(tc, any(startsWith(leg_strings(V), 'Warm run')));
    V.sp_ptsz.Value = 3;
    render(V, tc);
    rg = findall(main_ax(V), 'Tag', 'pr_warm');
    verifyEqual(tc, rg.MarkerSize, 3 * SoopViewerState.WARM_RING_MARKER_SIZE, 'AbsTol', 1e-12);
    V.cb_warmring.Value = false;
    render(V, tc);
    verifyEmpty(tc, findall(main_ax(V), 'Tag', 'pr_warm'));
    verifyFalse(tc, any(startsWith(leg_strings(V), 'Warm run')));
    verifyNumElements(tc, findobj(main_ax(V), 'Type', 'constantregion'), 1);
end

function test_abvfrz_nearest_rules(tc)
    % Single-capture runs at 06..16 h, sparse AirTC. 06: nearer cold (06:10)
    % beats a farther warm (06:20) -> no ring. 08: warm exactly 35 min away
    % -> ring. 10: warm 35 min + 1 s away -> none. 12: nearest NaN skipped,
    % next finite is warm -> ring. 14: exactly 0 C (strict) -> none. 16:
    % equidistant warm (earlier) and cold (later) -> ring (earlier wins).
    t = tc.TestData.t0 + hours((6:2:16)');
    V = pr_viewer(tc, pr_table(t, ones(6, 1), 2 * ones(6, 1)));
    V.dp2.Value = tc.TestData.t0;
    th  = minutes([370, 380, 515, 635, 725, 735, 840, 945, 975]);
    th(4) = th(4) + seconds(1);
    air = [-1, 5, 3, 3, NaN, 4, 0, 2, -2];
    V.WX = wx_temps(tc, th, air, nan(size(th)));
    V.cb_abvfrz.Value = true;  V.cb_warmring.Value = true;  V.cb_airtc.Value = true;
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + hours([8; 12; 16]));
end

function test_abvfrz_full_record_eligibility(tc)
    % Every in-range AirTC sample is NaN, but a warm reading 10 min before
    % the range start is nearest to the 00:05 run: that run is ringed though
    % no temperature tile can be drawn, and widening the range (which then
    % draws the tile) keeps the classification.
    t = [run_times(tc.TestData.t0 + minutes(5), 2); ...
         run_times(tc.TestData.t0 + hours(6), 2)];
    V = pr_viewer(tc, pr_table(t, ones(4, 1), 2 * ones(4, 1)));
    V.dp2.Value = tc.TestData.t0;
    th = [(-2 : 0.25 : -0.25)'; -1/6; (0 : 0.25 : 26)'];
    air = nan(size(th));  air(th < -1/6 - 1e-9) = -3;  air(abs(th + 1/6) < 1e-9) = 3;
    V.WX = wx_temps(tc, th, air, nan(size(th)));
    V.cb_abvfrz.Value = true;  V.cb_warmring.Value = true;  V.cb_airtc.Value = true;  V.cb_depth.Value = false;
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + minutes(5));
    verifyNumElements(tc, findobj(V.panel, 'Type', 'axes'), 1);
    V.dp1.Value = tc.TestData.t0 - days(1);
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + minutes(5));
end

function test_abvfrz_sensor_selection_and_invalid_values(tc)
    % AirTC is +Inf / NaN everywhere (never vetoes), Temp_C warm 07:30-08:30.
    % At 10:00 only AirTC cold 5 min before and Temp_C warm 20 min after are
    % finite -> the per-sensor nearest matches OR to a ring. Temp_C alone or
    % with AirTC -> band and rings at 08:00 / 10:00; AirTC alone -> nothing.
    th = (-3 : 0.25 : 27)';
    th = th(abs(th - 10) > 0.3);
    air = inf(size(th));  air(1:2:end) = NaN;
    tmp = -3 * ones(size(th));  tmp(th >= 7.5 & th <= 8.5) = 2;
    th  = [th; 10 - 5/60; 10 + 20/60];
    air = [air; -3; NaN];  tmp = [tmp; NaN; 4];
    V = abvfrz_viewer(tc, wx_temps(tc, th, air, tmp));
    V.cb_airtc.Value = false;  V.cb_tempc.Value = true;
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + hours([8; 10]));
    verifyNotEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
    V.cb_airtc.Value = true;
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + hours([8; 10]));
    verifyNotEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
    V.cb_tempc.Value = false;
    render(V, tc);
    verifyEmpty(tc, findall(main_ax(V), 'Tag', 'pr_warm'));
    verifyEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
end

function test_abvfrz_level_helper(tc)
    % Warmest finite selected reading minus the threshold; NaN / +-Inf are
    % missing; an all-invalid row is NaN; unselected sensors are ignored.
    % Eligibility needs a ticked box and a finite sample in the column.
    U = soop_viewer_util();
    WX = table([1; Inf; NaN; -Inf; 5], [2; 3; NaN; -1; -9], ...
               'VariableNames', {'airtc_c', 'temp_c'});
    verifyEqual(tc, U.abvfrz_level(WX, [true true], 0), [2; 3; NaN; -1; 5]);
    verifyEqual(tc, U.abvfrz_level(WX, [false true], 1), [1; 2; NaN; -2; -10]);
    verifyEqual(tc, U.abvfrz_sensors(WX, [true true]), [true true]);
    WX.temp_c(:) = NaN;
    verifyEqual(tc, U.abvfrz_sensors(WX, [true true]), [true false]);
    verifyEqual(tc, U.abvfrz_sensors(WX, [false true]), [false false]);
    verifyEqual(tc, U.abvfrz_sensors(table(), [true true]), [false false]);
end

function test_abvfrz_rings_follow_drawn_points(tc)
    % Warm 07:30-08:30 hits only the 08:00 run. Excluding hour 08 (Run
    % hours) or hiding the run by Min captures/run leaves no ring and no
    % key. With warm 08:00 runs on two days, the hour-08 layer holds both.
    V = abvfrz_viewer(tc, wx_warm_8(tc));
    cb8 = V.cb_hrsel([V.cb_hrsel.UserData] == 8);
    cb8.Value = false;
    render(V, tc);
    verifyEmpty(tc, ring_pts(main_ax(V)));
    verifyFalse(tc, any(startsWith(leg_strings(V), 'Warm run')));
    cb8.Value = true;
    V.sp_minrun.Value = 3;
    t = [run_times(tc.TestData.t0 + hours(6), 3); run_times(tc.TestData.t0 + hours(8), 2)];
    V.L1 = pr_table(t, ones(5, 1), 2 * ones(5, 1));
    render(V, tc);
    verifyEmpty(tc, ring_pts(main_ax(V)));
    verifyFalse(tc, any(startsWith(leg_strings(V), 'Warm run')));
    V.sp_minrun.Value = 1;
    t = [run_times(tc.TestData.t0 + hours(8), 2); ...
         run_times(tc.TestData.t0 + days(1) + hours(8), 2)];
    V.L1 = pr_table(t, ones(4, 1), 2 * ones(4, 1));
    V.dp2.Value = tc.TestData.t0 + days(1);
    th = (-3 : 0.25 : 51)';
    air = -3 * ones(size(th));
    air(mod(th, 24) >= 7.5 & mod(th, 24) <= 8.5) = 2;
    V.WX = wx_temps(tc, th, air, -3 * ones(size(th)));
    render(V, tc);
    verifyEqual(tc, ring_pts(main_ax(V)), tc.TestData.t0 + hours(8) + days([0; 1]));
    verifyNumElements(tc, findall(main_ax(V), 'Tag', 'pr_warm'), 1);
end

function test_abvfrz_all_mode_per_panel_rings(tc)
    % All mode, warm 08:00 run: raw and gain-corrected panels ring it; on
    % the calibrated panel its captures fail the direct-SNR guard (P_D 2 =
    % P_DN), so no point and no ring there; one key on the top panel.
    t = [run_times(tc.TestData.t0 + hours(6), 2); run_times(tc.TestData.t0 + hours(8), 2)];
    T = cal_l1(t, [10 10 2 2], [6 6 6 6], "legacy-flat");
    CAL = [cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]); ...
           cal_rows(t(3) - minutes(1), "legacy-flat", [4 1 2 1])];
    V = cal_viewer(tc, T, CAL, 'all');
    V.dp2.Value = tc.TestData.t0;
    V.WX = wx_warm_8(tc);
    V.cb_abvfrz.Value = true;  V.cb_warmring.Value = true;  V.cb_airtc.Value = true;
    render(V, tc);
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    verifyEqual(tc, ring_pts(axs(1)), tc.TestData.t0 + hours(8));
    verifyEqual(tc, ring_pts(axs(2)), tc.TestData.t0 + hours(8));
    verifyEmpty(tc, ring_pts(axs(3)));
    verifyNotEmpty(tc, findobj(axs(3), 'Tag', 'pr_hour'));
    verifyEqual(tc, nnz(startsWith(leg_strings(V), 'Warm run')), 1);
end

function test_abvfrz_legend_toggle_hides_rings(tc)
    % Region-present path (wx_warm_8: band + ring at 08:00) and proxy-rebuild
    % path (a lone warm reading 10 min before the range start rings the
    % 00:05 run, but its padded span is clipped away -> no region), each with
    % Line and ErrorBar series: clicking the warm hour's entry hides its
    % series and rings, the Warm run key is inert, a second click shows
    % them; restyles keep one key.
    th_b = [(-2 : 0.25 : -0.25)'; -1/6];
    WXb = wx_temps(tc, th_b, [-3 * ones(numel(th_b) - 1, 1); 3], nan(size(th_b)));
    for case_k = 1:2
        for sd_on = [false true]
            if case_k == 1
                V = abvfrz_viewer(tc, wx_warm_8(tc));
                lab = '08:00';
            else
                V = abvfrz_viewer(tc, WXb);
                t = [run_times(tc.TestData.t0 + minutes(5), 2); ...
                     run_times(tc.TestData.t0 + hours(6), 2)];
                V.L1 = pr_table(t, ones(4, 1), 2 * ones(4, 1));
                lab = '00:00';
            end
            V.cb_runsd.Value = sd_on;
            V.dd_plot.Value = tc.TestData.kind;
            V.CB.render_now(V);
            V.cb_airtc.Value = true;              % entry reset the sensor box
            V.CB.render_now(V);
            if case_k == 2
                verifyEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
            end
            lg = findobj(V.fig, 'Type', 'legend');
            lg = lg(arrayfun(@(l) l.Axes == main_ax(V), lg));
            i8 = find(strcmp(lg.String, lab), 1);
            ik = find(startsWith(lg.String, 'Warm run'), 1);
            verifyNotEmpty(tc, ik);
            rg = findall(main_ax(V), 'Tag', 'pr_warm');
            verifyNumElements(tc, rg, 1);
            click(lg, lg.PlotChildren(i8));
            verifyEqual(tc, char(rg.Visible), 'off');
            click(lg, lg.PlotChildren(ik));
            verifyEqual(tc, char(rg.Visible), 'off');
            click(lg, lg.PlotChildren(i8));
            verifyEqual(tc, char(rg.Visible), 'on');
            for fs = [14 10]
                V.sp_fs_legend.Value = fs;
                V.U.apply_overrides(V);
            end
            verifyEqual(tc, nnz(startsWith(leg_strings(V), 'Warm run')), 1);
        end
    end
end

function test_abvfrz_controls(tc)
    % AboveFreezing shows on the ratio view, disabled without temperature
    % data, and is re-enabled on the candidates view (snowfall row hidden).
    % Wet / Cold are disabled while it is checked (values kept) and inert;
    % Warm rings needs a ticked sensor with data; unchecking AboveFreezing
    % restores snowfall shading. Phase scatter shows it; SNR series hides it.
    V = abvfrz_viewer(tc, table());
    V.cb_wetsnow.Value = true;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_abvfrz.Visible));
    verifyFalse(tc, logical(V.cb_abvfrz.Enable));
    verifyFalse(tc, logical(V.cb_warmring.Enable));
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_abvfrz.Visible));
    verifyTrue(tc, logical(V.cb_abvfrz.Enable));
    verifyFalse(tc, logical(V.snowfall_row.Visible));
    V.WX = wx_day(tc);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);                       % entry resets the temperature boxes
    verifyTrue(tc, logical(V.cb_abvfrz.Enable));
    verifyTrue(tc, V.cb_abvfrz.Value);
    verifyFalse(tc, logical(V.cb_warmring.Enable));
    verifyFalse(tc, logical(V.cb_wetsnow.Enable));
    verifyTrue(tc, V.cb_wetsnow.Value);
    verifyEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
    V.cb_tempc.Value = true;  V.WX.temp_c(:) = NaN;   % ticked, no data
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_warmring.Enable));
    V.cb_airtc.Value = true;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_warmring.Enable));
    verifyTrue(tc, V.cb_warmring.Value);
    V.cb_abvfrz.Value = false;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_wetsnow.Enable));
    verifyFalse(tc, logical(V.cb_warmring.Enable));
    verifyNotEmpty(tc, findobj(main_ax(V), 'Type', 'constantregion'));
    V.dd_plot.Value = 'L1: Within-run phase scatter';
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_abvfrz.Visible));
    verifyTrue(tc, logical(V.snowfall_row.Visible));
    V.dd_plot.Value = 'L1: SNR time series';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_abvfrz.Visible));
    verifyFalse(tc, logical(V.snowfall_row.Visible));
end

function test_abvfrz_warmring_row_placement(tc)
    % Warm-run rings sit alone in their own side-panel row directly under the
    % snowfall pair, which keeps two checkboxes; the box starts unchecked; the
    % row shows only on the within-run views.
    verifyFalse(tc, seeded_viewer(tc).cb_warmring.Value);
    V = abvfrz_viewer(tc, wx_warm_8(tc));
    verifyEqual(tc, V.warmring_row.Layout.Row, V.snowfall_row.Layout.Row + 1);
    verifyEqual(tc, V.wind_row.Layout.Row, V.warmring_row.Layout.Row + 1);
    verifyNumElements(tc, V.warmring_row.Children, 1);
    verifyNumElements(tc, V.snowfall_row.Children, 2);
    verifyEqual(tc, V.cb_warmring.Parent, V.warmring_row);
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.warmring_row.Visible));
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.warmring_row.Visible));
end


% ------------------------------------------------------------ SnowTemp tile

function WX = wx_dtc(tc)
% wx_warm_8 plus a 4-sensor DTC cable (top to bottom, default 10.16 cm
% spacing from ground level) under 25 cm of snow: -8 / -6 / -3 / 0 C.
    WX = wx_warm_8(tc);
    WX.depth_m(:) = 0.25;
    WX.dtc_c = repmat([-8 -6 -3 0], height(WX), 1);
end

function axD = dtc_ax(V)
% The tagged SnowTemp thermograph axes.
    axD = findobj(V.panel, 'Type', 'axes', 'Tag', 'soop_dtc');
end

function test_snowtemp_tile_on_power_ratio(tc)
    % SnowTemp adds a 2-row thermograph tile at the bottom of the stack: a
    % temperature surface, the snow-surface line, the shared x limits, and a
    % colorbar whose limits follow the SnowTemp scale spinners. AboveFreezing
    % bands shade it like the other panels (AirTC tile between: 2 + 1 + 2 rows).
    V = abvfrz_viewer(tc, wx_dtc(tc));
    V.cb_depth.Value = false;
    V.cb_snowtemp.Value = true;
    V.sp_dtc_lo.Value = -10;  V.sp_dtc_hi.Value = 2;
    render(V, tc);
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    verifyNumElements(tc, axs, 3);
    axD = dtc_ax(V);
    verifyEqual(tc, axD, axs(end));
    verifyEqual(tc, axD.Layout.TileSpan, [2 1]);
    verifyEqual(tc, axD.Parent.GridSize, [5 1]);
    verifyNotEmpty(tc, findobj(axD, 'Type', 'surface'));
    verifyNotEmpty(tc, findobj(axD, 'Type', 'line'));
    verifyEqual(tc, axD.XLim, axs(1).XLim);
    verifyEqual(tc, axD.CLim, [-10 2]);
    verifyEqual(tc, axD.YLabel.String, 'Height Above Ground [cm]');
    cb = findobj(V.fig, 'Type', 'colorbar');
    verifyNumElements(tc, cb, 1);
    verifyEqual(tc, cb.Label.String, 'Snow temperature [\circC]');
    verifyNotEmpty(tc, findobj(axD, 'Type', 'constantregion'));
    verifyEmpty(tc, axs(1).XTickLabel);
end

function test_snowtemp_tile_reports_missing_dtc(tc)
    % Without DTC records the tile still appears, with the reason and no
    % surface or colorbar; SnowTemp off removes the tile.
    V = abvfrz_viewer(tc, wx_warm_8(tc));
    V.cb_depth.Value = false;
    V.cb_snowtemp.Value = true;
    render(V, tc);
    axD = dtc_ax(V);
    verifyNumElements(tc, axD, 1);
    verifyEmpty(tc, findobj(axD, 'Type', 'surface'));
    verifyEmpty(tc, findobj(V.fig, 'Type', 'colorbar'));
    tx = findobj(axD, 'Type', 'text');
    verifySubstring(tc, tx.String, 'SnowTemp unavailable');
    V.cb_snowtemp.Value = false;
    render(V, tc);
    verifyEmpty(tc, dtc_ax(V));
end

function test_snowtemp_tile_under_all_mode_and_weather(tc)
    % All mode with a wind tile: 3 ratio panels (2 rows each) + wind (1) +
    % thermograph (2) = 9 layout rows, thermograph last.
    t = run_times(tc.TestData.t0 + hours(6), 2);
    T = cal_l1(t, [10 10], [6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'all');
    V.dp2.Value = tc.TestData.t0;
    V.WX = wx_dtc(tc);
    set([V.cb_depth, V.cb_swe, V.cb_airtc, V.cb_tempc], 'Value', false);
    V.cb_wind.Value = true;  V.cb_snowtemp.Value = true;
    render(V, tc);
    axs = flipud(findobj(V.panel, 'Type', 'axes'));
    verifyNumElements(tc, axs, 5);
    verifyEqual(tc, axs(end), dtc_ax(V));
    verifyEqual(tc, axs(1).Parent.GridSize, [9 1]);
    verifyEqual(tc, axs(4).YLabel.String, 'Wind (m/s)');
    for k = 2:5
        verifyEqual(tc, axs(k).XLim, axs(1).XLim);
    end
end

function test_snowtemp_controls_on_within_run_views(tc)
    % render_now on the ratio view shows SnowTemp and the SnowTemp scale row;
    % opening the view resets SnowTemp off; the spinners are enabled only
    % while SnowTemp is on. The SNR time series hides both; the candidates
    % views keep their own SnowTemp control.
    V = abvfrz_viewer(tc, wx_dtc(tc));
    V.cb_snowtemp.Value = true;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_snowtemp.Visible));
    verifyFalse(tc, V.cb_snowtemp.Value);
    verifyTrue(tc, logical(V.dtc_clim_row.Visible));
    verifyFalse(tc, logical(V.sp_dtc_lo.Enable));
    verifyEmpty(tc, dtc_ax(V));
    V.cb_snowtemp.Value = true;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.sp_dtc_lo.Enable));
    verifyTrue(tc, logical(V.sp_dtc_hi.Enable));
    verifyNotEmpty(tc, dtc_ax(V));
    V.dd_plot.Value = 'L1: SNR time series';
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_snowtemp.Visible));
    verifyFalse(tc, logical(V.dtc_clim_row.Visible));
    V.dd_plot.Value = 'L2: Candidates — MUOS-5 (41622)';
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_snowtemp.Visible));
end

function test_snowtemp_soil_overlay(tc)
    % Rods at 60 / 75 / 100 cm with the surface at 55 cm (5 / 20 / 45 cm
    % deep; VWC 0.10 / 0.20 / all NaN). SoilMoisture is visible on the ratio
    % view and enabled only while SnowTemp is on; checked, a transparent
    % overlay shares the thermograph tile with a right VWC ruler from 0, one
    % line per rod with data and the same x-limits. SnowTemp off removes it.
    WX = wx_dtc(tc);
    WX.soil_vwc = repmat([0.10 0.20 NaN], height(WX), 1);
    V = abvfrz_viewer(tc, WX);
    cfg = V.cfg;
    cfg.wx_soil_vwc_cols = 'SoilVUE_VWC_%dcm_Avg';
    cfg.wx_soil_rod_cm = [60 75 100];
    cfg.wx_soil_surface_rod_cm = 55;
    tc.TestData.F.set_cfg(V, tc.TestData.snap, cfg);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.soilvwc_row.Visible));
    verifyFalse(tc, logical(V.cb_soilvwc.Enable));
    V.cb_snowtemp.Value = true;  V.cb_soilvwc.Value = true;
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.cb_soilvwc.Enable));
    axV = findobj(V.panel, 'Tag', 'soop_soil_vwc');
    axD = dtc_ax(V);
    verifyNumElements(tc, axV, 1);
    verifyEqual(tc, axV.Layout.Tile, axD.Layout.Tile);
    verifyEqual(tc, axV.Layout.TileSpan, axD.Layout.TileSpan);
    verifyEqual(tc, char(axV.YAxisLocation), 'right');
    verifyEqual(tc, axV.YLim, [0 0.22], 'AbsTol', 1e-12);
    verifyEqual(tc, axV.XLim, axD.XLim);
    verifyEqual(tc, cellstr(axV.Legend.String), {'~5 cm', '~20 cm'});
    V.cb_snowtemp.Value = false;
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.cb_soilvwc.Enable));
    verifyEmpty(tc, findobj(V.panel, 'Tag', 'soop_soil_vwc'));
end

function test_ratio_modes_share_y_axis(tc)
    % One run with P_D 10, P_R 6 and GPL_De 4, GPL_Re 1, P_DN 2, P_RN 1: raw
    % 0.6, gain-corrected 2.4, calibrated 2.5. Raw, Gain-corrected,
    % Calibrated and every All panel get the same y-limits, spanning all
    % three ratios; split panels keep their own limits.
    t = run_times(tc.TestData.t0 + hours(6), 3);
    T = cal_l1(t, [10 10 10], [6 6 6], "legacy-flat");
    V = cal_viewer(tc, T, cal_rows(t(1) - minutes(1), "legacy-flat", [4 1 2 1]), 'raw');
    lims = zeros(0, 2);
    for mode = {'raw', 'gain', 'cal', 'all'}
        V.dd_prmode.Value = mode{1};
        render(V, tc);
        axs = findobj(V.panel, 'Type', 'axes');
        lims = [lims; vertcat(axs.YLim)]; %#ok<AGROW>
    end
    verifySize(tc, lims, [6 2]);
    verifyEqual(tc, lims, repmat(lims(1, :), 6, 1));
    y = 10 * log10([0.6 2.4 2.5]);
    verifyLessThan(tc, lims(1, 1), min(y));
    verifyGreaterThan(tc, lims(1, 2), max(y));
    V.dd_prmode.Value = 'raw';
    V.cb_prsplit.Value = true;
    render(V, tc);
    axs = findobj(V.panel, 'Type', 'axes');
    verifyNotEqual(tc, axs(1).YLim, axs(2).YLim);
end

% ------------------------------------------------------------ subplot legends

function test_legend_style_for_helper(tc)
    % Unmarked legends take the main style; marked ones the sub style, with
    % 'same as Legend' resolving to the main placement.
    U = soop_viewer_util();
    f = figure('Visible', 'off');
    tc.addTeardown(@() delete(f));
    ax = axes(f);
    lg = legend(ax, plot(ax, 1:2), 'a');
    main = struct('fs', 22, 'loc', 'northeast');
    sub  = struct('fs', 12, 'loc', 'southwest');
    [fs, loc, is_sub] = U.legend_style_for(lg, main, sub);
    verifyEqual(tc, {fs, loc, is_sub}, {22, 'northeast', false});
    U.mark_sublegend(lg);
    [fs, loc, is_sub] = U.legend_style_for(lg, main, sub);
    verifyEqual(tc, {fs, loc, is_sub}, {12, 'southwest', true});
    sub.loc = 'same as Legend';
    [~, loc] = U.legend_style_for(lg, main, sub);
    verifyEqual(tc, loc, 'northeast');
end

function test_sublegend_controls_style_weather_and_soil_legends(tc)
    % Ratio view with the temperature tile and the SnowTemp soil overlay: the
    % top hour legend follows the main Legend controls, the temperature and
    % soil legends the Sub leg controls (font, placement, none hides). The
    % Sub leg row is enabled only while such a legend is drawn.
    WX = wx_dtc(tc);
    WX.soil_vwc = repmat([0.10 0.20 NaN], height(WX), 1);
    V = abvfrz_viewer(tc, WX);
    cfg = V.cfg;
    cfg.wx_soil_vwc_cols = 'SoilVUE_VWC_%dcm_Avg';
    cfg.wx_soil_rod_cm = [60 75 100];
    cfg.wx_soil_surface_rod_cm = 55;
    tc.TestData.F.set_cfg(V, tc.TestData.snap, cfg);
    V.cb_depth.Value = false;
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyFalse(tc, logical(V.dd_sublegend.Enable));   % no temperature tile drawn yet
    V.cb_airtc.Value = true;  V.cb_snowtemp.Value = true;  V.cb_soilvwc.Value = true;
    V.sp_fs_sublegend.Value = 11;
    V.dd_sublegend.Value = 'southeast';
    V.CB.render_now(V);
    verifyTrue(tc, logical(V.dd_sublegend.Enable));
    verifyTrue(tc, logical(V.sp_fs_sublegend.Enable));
    lgs = findobj(V.panel, 'Type', 'legend');
    sub = strcmp({lgs.Tag}, SoopViewerState.SUBLEGEND_TAG);
    verifyEqual(tc, sum(sub), 2);
    verifyEqual(tc, sum(~sub), 1);
    verifyEqual(tc, [lgs(sub).FontSize], [11 11]);
    verifyEqual(tc, {lgs(sub).Location}, {'southeast', 'southeast'});
    verifyEqual(tc, lgs(~sub).FontSize, V.sp_fs_legend.Value);
    verifyEqual(tc, lgs(~sub).Axes, main_ax(V));
    V.dd_sublegend.Value = 'none';
    V.U.apply_overrides(V);
    lgs = findobj(V.panel, 'Type', 'legend');
    sub = strcmp({lgs.Tag}, SoopViewerState.SUBLEGEND_TAG);
    verifyEqual(tc, {lgs(sub).Visible}, {matlab.lang.OnOffSwitchState('off'), ...
                                         matlab.lang.OnOffSwitchState('off')});
    verifyTrue(tc, logical(lgs(~sub).Visible));
end

% ------------------------------------------------------------ view defaults

function test_view_opens_on_notch_muos_dataset(tc)
    % Private viewer (build-time notch dir) with an L1 product in base (2
    % rows) and notch (3 rows): opening the ratio view selects Frequency -
    % MUOS band and the notch dataset, loading its L1; without a notch L1 it
    % stays on base.
    base = fullfile(tc.TestData.dir, 'dflt_base');
    notch = [base '_notch'];
    mkdir(base);  mkdir(notch);
    tc.addTeardown(@() rmdir(base, 's'));
    tc.addTeardown(@() rmdir(notch, 's'));
    t = run_times(tc.TestData.t0 + hours(6), 3);
    writetable(pr_table(t(1:2), [10 10], [6 6]), fullfile(base, 'BrundageSoOp_L1_sig.csv'));
    V = private_viewer(tc, base, notch);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, V.dd_domain.Value, 'fd_muos');
    verifyEqual(tc, V.dd_method.Value, base);   % no notch L1 yet
    writetable(pr_table(t, [10 10 10], [6 6 6]), fullfile(notch, 'BrundageSoOp_L1_sig.csv'));
    V.dd_plot.Value = 'L1: Within-run phase scatter';
    V.CB.render_now(V);
    V.dd_plot.Value = tc.TestData.kind;
    V.CB.render_now(V);
    verifyEqual(tc, V.dd_method.Value, notch);
    verifyEqual(tc, V.cfg.out_dir, notch);
    verifyEqual(tc, height(V.L1), 3);
end

function V = private_viewer(tc, base, notch)
% A viewer of its own, with base / notch product dirs set before the layout
% builds the Dataset dropdown; deleted at teardown.
    cfg = tc.TestData.V.cfg;
    cfg.out_dir = base;
    V = SoopViewerState();
    V.cfg = cfg;
    V.M = BrundageSoOp_fun();
    V.npts = floor(cfg.fs * cfg.Ti);  V.n_want = V.npts * cfg.num_segs;
    V.calib_N_looks = cfg.fs * 2;  V.Erfi = rfi_excise();
    V.base_out_dir = base;  V.notch_out_dir = notch;
    V.cache = struct('key', "", 'data', []);
    V.calib_base_cache = struct('dir', "", 'T', table());
    V.calib_notch_cache = struct('dir', "", 'T', table());
    V.busy = false;  V.pending = false;  V.last_n = 0;
    V.cap_folders = containers.Map('KeyType', 'char', 'ValueType', 'char');
    V.ov_title = '';  V.ov_xlabel = '';  V.ov_ylabel = '';  V.ov_plot_kind = '';
    V.U = soop_viewer_util();  V.D = soop_viewer_data();  V.CB = soop_viewer_callbacks();
    [V.PLOT_INFO, V.CAP_PATTERNS] = soop_viewer_catalog(cfg);
    soop_viewer_layout(V);
    tc.addTeardown(@() delete(V.fig));
    V.D.load_csvs(V);
    V.dp1.Value = tc.TestData.t0;  V.dp2.Value = tc.TestData.t0 + days(1);
end
