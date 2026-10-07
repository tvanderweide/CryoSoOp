function tests = calib_bandmatch_test
% Unit tests for compute_calib's band-matched columns (kappa_/GPL_De_/GPL_Re_/
% P_DN_/P_RN_ with suffix _fd, _fd_muos), their operator manifest, the v7
% schema/archive rules, and calib_compare_archive.
%
% Fixtures write synthetic NL/L int16 captures (common load / noise-source
% term with per-channel gains plus independent receiver noise) to temp dirs.
% Run: matlab -batch "soop_setup_paths; addpath('tests'); runtests('calib_bandmatch_test')"
    tests = functiontests(localfunctions);
end

function setupOnce(tc)
    here = fileparts(mfilename('fullpath'));
    addpath(fileparts(here));
    soop_setup_paths();
    tc.TestData.O = operator_manifest();
end

% Per-test setup/teardown: keep parfor serial (no pool spin-up).
function setup(tc)
    tc.TestData.autopool = [];
    try
        ps = parallel.Settings;
        tc.TestData.autopool = ps.Pool.AutoCreate;
        ps.Pool.AutoCreate = false;
    catch
    end
end

function teardown(tc)
    try
        if ~isempty(tc.TestData.autopool)
            ps = parallel.Settings;
            ps.Pool.AutoCreate = tc.TestData.autopool;
        end
    catch
    end
end


% =========================================================================
% Operator: band-matched products equal an independent L1-operator oracle
% =========================================================================
function test_products_match_l1_operator_oracle(tc)
    % Notch bands straddling a MUOS edge and touching the FFT wrap; both
    % methods; values must equal the oracle built from rfi_excise directly.
    cfg = small_cfg(tc);
    cfg.rfi_methods = {'none', 'notch_interp'};
    cfg.rfi_bands   = cfg.freq_hz + [0.9e3 2.1e3; -5.0e4 -4.9e4];   % RF Hz
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 1);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    for mi = 1:2
        m = cfg.rfi_methods{mi};
        C = read_calib(cfg, m);
        verifyEqual(tc, height(C), 1);
        for b = {'fd', 'fd_muos'}
            Q = oracle(cfg, m, b{1}, X);
            verifyEqual(tc, C.(['kappa_'  b{1}]), Q.kappa, 'RelTol', 1e-9);
            verifyEqual(tc, C.(['GPL_De_' b{1}]), Q.gpl_d, 'RelTol', 1e-9);
            verifyEqual(tc, C.(['GPL_Re_' b{1}]), Q.gpl_r, 'RelTol', 1e-9);
            verifyEqual(tc, C.(['P_DN_'   b{1}]), Q.pdn,   'RelTol', 1e-9);
            verifyEqual(tc, C.(['P_RN_'   b{1}]), Q.prn,   'RelTol', 1e-9);
        end
    end
    % Notch changes the band products (operator really applied).
    C0 = read_calib(cfg, 'none');  C1 = read_calib(cfg, 'notch_interp');
    verifyNotEqual(tc, C0.P_DN_fd, C1.P_DN_fd);
end

function test_legacy_columns_unchanged_definition(tc)
    % Legacy full-capture, unwindowed powers stay mean(|x|^2) of the capture.
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 2);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    dl = q(X.l_d);  rl = q(X.l_r);
    verifyEqual(tc, C.P_DL, mean(abs(dl).^2), 'RelTol', 1e-12);
    verifyEqual(tc, C.P_RL, mean(abs(rl).^2), 'RelTol', 1e-12);
    verifyEqual(tc, C.Properties.VariableNames{end}, 'session_id');
end


% =========================================================================
% Physics: recovery of noise and gain ratio; end-to-end S_R/S_D
% =========================================================================
function test_recovers_noise_and_gain_ratio(tc)
    % Larger segments (npts = 1e5) so sampling error is ~1 %. Expected L1-unit
    % noise = mean(hann^2) * receiver noise power; GPL_Re/GPL_De = (gR/gD)^2.
    cfg = small_cfg(tc, 1e6, 0.1);
    gD = 2.0;  gR = 3.0;  ND = 3e4;  NR = 5e4;
    X = gen_pair(cfg, gD, gR, 1e4, 8, ND, NR, 3);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    NG = mean(hann_col(floor(cfg.fs*cfg.Ti)).^2);
    verifyEqual(tc, C.P_DN_fd, NG*ND, 'RelTol', 0.03);
    verifyEqual(tc, C.P_RN_fd, NG*NR, 'RelTol', 0.03);
    verifyEqual(tc, C.GPL_Re_fd / C.GPL_De_fd, (gR/gD)^2, 'RelTol', 0.03);
    verifyEqual(tc, C.kappa_fd, 8, 'RelTol', 0.03);
end

function test_end_to_end_calibrated_ratio(tc)
    % Signal capture with receiver-input powers S_D, S_R and the same chains:
    % ((P_R - P_RN)/GPL_Re) / ((P_D - P_DN)/GPL_De) recovers S_R/S_D = 0.25.
    cfg = small_cfg(tc, 1e6, 0.1);
    gD = 2.0;  gR = 3.0;  ND = 3e4;  NR = 5e4;  SD = 4e4;  SR = 1e4;
    X = gen_pair(cfg, gD, gR, 1e4, 8, ND, NR, 4);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    n = cfg.num_segs * floor(cfg.fs*cfg.Ti);
    rng(40);
    sd = cg(n, gD^2*SD) + cg(n, ND);  sr = cg(n, gR^2*SR) + cg(n, NR);
    write_cap(cfg.data_dir, "UHF_20260101120100", sd, sr);
    evalc('compute_calib(cfg);');
    evalc('compute_L1(cfg);');
    C = read_calib(cfg, 'none');
    L = readtable(fullfile(cfg.out_dir, 'BrundageSoOp_L1_sig.csv'));
    r = ((L.pow_ch1_fd - C.P_RN_fd) / C.GPL_Re_fd) / ((L.pow_ch0_fd - C.P_DN_fd) / C.GPL_De_fd);
    verifyEqual(tc, r, SR/SD, 'RelTol', 0.06);
end


% =========================================================================
% Quality gates and short input
% =========================================================================
function test_kappa_gate_writes_nan_keeps_legacy(tc)
    % NL source only 1.5x the load (kappa < calib_bm_min_kappa = 2).
    cfg = small_cfg(tc, 1e6, 0.1);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 1.5, 3e4, 5e4, 5);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    out = evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    verifyEqual(tc, height(C), 1);
    verifyTrue(tc, all(isnan([C.kappa_fd, C.GPL_De_fd, C.P_DN_fd, C.P_RN_fd])));
    verifyTrue(tc, isfinite(C.G_De) && isfinite(C.P_DL));
    verifySubstring(tc, out, 'calib_bm_min_kappa');
end

function test_load_correlation_gate(tc)
    % No common load term (independent noise only): load correlation < 0.05.
    cfg = small_cfg(tc, 1e6, 0.1);
    X = gen_pair(cfg, 2.0, 3.0, 0, 8, 3e4, 5e4, 6);
    n = numel(X.l_d);  rng(61);
    X.ns_d = X.ns_d + cg(n, 4e5);  X.ns_r = X.ns_r + cg(n, 4e5);   % NL still common
    X.ns_r = X.ns_r + 2*X.ns_d;
    write_pair(cfg, X, "20260101120000", "20260101120010");
    out = evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    verifyTrue(tc, isnan(C.kappa_fd));
    verifySubstring(tc, out, 'calib_bm_min_rho_l');
end

function test_short_capture_nan_band_columns(tc)
    % Capture passes min_bytes but holds < num_segs*npts samples.
    cfg = small_cfg(tc);
    cfg.min_bytes = 100;
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 7);
    k = 1500;   % npts = 1000, num_segs = 2 -> 2000 needed
    for f = {'ns_d', 'ns_r', 'l_d', 'l_r'}, X.(f{1}) = X.(f{1})(1:k); end
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    verifyEqual(tc, height(C), 1);
    verifyTrue(tc, isnan(C.P_DN_fd) && isnan(C.P_DN_fd_muos));
    verifyTrue(tc, isfinite(C.P_DN));
end

function test_empty_muos_band_nan(tc)
    cfg = small_cfg(tc);
    cfg.muos_bands = [];
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 8);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    verifyTrue(tc, isfinite(C.P_DN_fd));
    verifyTrue(tc, isnan(C.P_DN_fd_muos));
end

function test_gating_on_writes_nan_and_invalid_manifest(tc)
    cfg = small_cfg(tc);
    cfg.gating_toggle = true;  cfg.gating_mode = 'quiet';
    cfg.gating_window_ms = 0.5;  cfg.gating_transition_ms = 2;
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 9);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    out = evalc('compute_calib(cfg);');
    C = read_calib(cfg, 'none');
    verifyTrue(tc, isnan(C.P_DN_fd) && isnan(C.GPL_De_fd_muos));
    m = tc.TestData.O.read(fullfile(cfg.out_dir, tc.TestData.O.CALIB_NAME));
    verifyFalse(tc, logical(m.bandmatch_valid));
    verifyTrue(tc, logical(m.gating_toggle));
    verifySubstring(tc, out, 'gating_toggle');
end


% =========================================================================
% Schema v7: header validation, archive, resume, operator invalidation
% =========================================================================
function test_v6_header_archived_and_recomputed(tc)
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 10);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    C = readtable(oc, 'TextType', 'string');
    v6 = C(:, ~startsWith(C.Properties.VariableNames, {'kappa_', 'GPL_', 'P_DN_', 'P_RN_'}));
    writetable(v6, oc);
    evalc('compute_calib(cfg);');
    verifyEqual(tc, numel(dir(fullfile(cfg.out_dir, 'BrundageSoOp_calib_v6_*.csv'))), 1);
    C2 = readtable(oc, 'TextType', 'string');
    verifyEqual(tc, C2.Properties.VariableNames, C.Properties.VariableNames);
    verifyEqual(tc, height(C2), 1);
    verifyEqual(tc, C2.P_DN_fd, C.P_DN_fd, 'RelTol', 1e-12);
end

function test_partial_header_archived(tc)
    % Every partially missing band-matched column forces archive + recompute.
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 11);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    C = readtable(oc, 'TextType', 'string');
    bmv = C.Properties.VariableNames(startsWith(C.Properties.VariableNames, ...
                                     {'kappa_', 'GPL_', 'P_DN_', 'P_RN_'}));
    verifyNumElements(tc, bmv, 10);
    for k = 1:numel(bmv)
        writetable(removevars(C, bmv{k}), oc);
        evalc('compute_calib(cfg);');
        C2 = readtable(oc, 'TextType', 'string');
        verifyEqual(tc, C2.Properties.VariableNames, C.Properties.VariableNames, bmv{k});
        verifyEqual(tc, height(C2), 1, bmv{k});
    end
    verifyEqual(tc, numel(dir(fullfile(cfg.out_dir, 'BrundageSoOp_calib_v6_*.csv'))), 10);
end

function test_reordered_header_archived(tc)
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 12);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    C = readtable(oc, 'TextType', 'string');
    writetable(movevars(C, 'P_DN_fd', 'Before', 'timestamp'), oc);
    evalc('compute_calib(cfg);');
    C2 = readtable(oc, 'TextType', 'string');
    verifyEqual(tc, C2.Properties.VariableNames, C.Properties.VariableNames);
end

function test_resume_appends_without_duplicates(tc)
    % Second pass with one new pair appends; a third with none changes nothing.
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 13);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    write_pair(cfg, X, "20260101140000", "20260101140010");
    evalc('compute_calib(cfg);');
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    C = readtable(oc, 'TextType', 'string');
    verifyEqual(tc, height(C), 2);
    verifyEqual(tc, numel(unique(C.nl_base)), 2);
    evalc('compute_calib(cfg);');
    verifyEqual(tc, height(readtable(oc)), 2);
    verifyEmpty(tc, dir(fullfile(cfg.out_dir, 'BrundageSoOp_calib_v*.csv')));
end

function test_operator_change_invalidates(tc)
    % Changed signal rfi_bands (same method name) or MUOS bands -> archive.
    cfg = small_cfg(tc);
    cfg.rfi_methods = {'notch_interp'};
    cfg.rfi_bands = cfg.freq_hz + [1e3 2e3];
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 14);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    nd = [cfg.out_dir '_notch'];
    cfg.rfi_bands = cfg.freq_hz + [1e3 3e3];
    out = evalc('compute_calib(cfg);');
    verifySubstring(tc, out, 'rfi_bands');
    verifyEqual(tc, numel(dir(fullfile(nd, 'BrundageSoOp_calib_v7op_*.csv'))), 1);
    cfg.muos_bands = 1e6 * [369.98 370.02];
    evalc('compute_calib(cfg);');
    verifyEqual(tc, numel(dir(fullfile(nd, 'BrundageSoOp_calib_v7op_*.csv'))), 2);
    verifyEqual(tc, height(readtable(fullfile(nd, 'BrundageSoOp_calib.csv'))), 1);
end

function test_missing_manifest_invalidates(tc)
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 15);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    evalc('compute_calib(cfg);');
    delete(fullfile(cfg.out_dir, tc.TestData.O.CALIB_NAME));
    evalc('compute_calib(cfg);');
    verifyEqual(tc, numel(dir(fullfile(cfg.out_dir, 'BrundageSoOp_calib_v7op_*.csv'))), 1);
    verifyTrue(tc, isfile(fullfile(cfg.out_dir, tc.TestData.O.CALIB_NAME)));
end

function test_archive_name_collision_safe(tc)
    % Two same-day archives get distinct names; neither is overwritten.
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 16);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    for k = 1:2
        evalc('compute_calib(cfg);');
        C = readtable(oc, 'TextType', 'string');
        writetable(removevars(C, 'P_RN_fd_muos'), oc);
    end
    evalc('compute_calib(cfg);');
    verifyEqual(tc, numel(dir(fullfile(cfg.out_dir, 'BrundageSoOp_calib_v6_*.csv'))), 2);
end


% =========================================================================
% calib_compare_archive and the L1 manifest helpers
% =========================================================================
function test_compare_archive_ok_and_different(tc)
    cfg = small_cfg(tc);
    X = gen_pair(cfg, 2.0, 3.0, 1e4, 8, 3e4, 5e4, 17);
    write_pair(cfg, X, "20260101120000", "20260101120010");
    write_pair(cfg, X, "20260101140000", "20260101140010");
    evalc('compute_calib(cfg);');
    oc = fullfile(cfg.out_dir, 'BrundageSoOp_calib.csv');
    C = readtable(oc, 'TextType', 'string');
    old = fullfile(cfg.out_dir, 'old.csv');
    writetable(C(:, ~startsWith(C.Properties.VariableNames, {'kappa_', 'GPL_', 'P_DN_', 'P_RN_'})), old);
    R = []; evalc('R = calib_compare_archive(old, oc);');
    verifyTrue(tc, R.ok);
    C.G_De(2) = C.G_De(2) * 1.01;
    writetable(C, old);
    out = evalc('R = calib_compare_archive(old, oc);');
    verifyFalse(tc, R.ok);
    verifyEqual(tc, R.value_mismatch.G_De, 1);
    verifySubstring(tc, out, 'DIFFERENT');
    writetable(C(1, :), old);
    evalc('R = calib_compare_archive(old, oc);');
    verifyFalse(tc, R.ok);
    verifyNumElements(tc, R.only_new, 1);
end

function test_l1_manifest_written_and_attested(tc)
    cfg = small_cfg(tc);
    n = cfg.num_segs * floor(cfg.fs*cfg.Ti);  rng(18);
    write_cap(cfg.data_dir, "UHF_20260101120100", cg(n, 1e5), cg(n, 1e5));
    evalc('compute_L1(cfg);');
    O = tc.TestData.O;
    mp = fullfile(cfg.out_dir, O.L1_NAME);
    m = O.read(mp);
    verifyEqual(tc, m.source, 'compute_L1');
    verifyEmpty(tc, O.compare(m, O.build(cfg, 'none', 'x'), {'gating_toggle'}));
    verifyError(tc, @() write_l1_operator_manifest(cfg, {'none'}), ...
                'write_l1_operator_manifest:exists');
    % Pre-manifest product: compute_L1 leaves it unrecorded; attest writes one.
    delete(mp);
    write_cap(cfg.data_dir, "UHF_20260101140100", cg(n, 1e5), cg(n, 1e5));
    evalc('compute_L1(cfg);');
    verifyFalse(tc, isfile(mp));
    evalc('write_l1_operator_manifest(cfg, {''none''}, false);');
    m = O.read(mp);
    verifyEqual(tc, m.source, 'attested');
    verifyFalse(tc, logical(m.gating_toggle));
    verifyEmpty(tc, O.l1_issue(m));
end

function test_l1_manifest_mixed_operator(tc)
    cfg = small_cfg(tc);
    n = cfg.num_segs * floor(cfg.fs*cfg.Ti);  rng(19);
    write_cap(cfg.data_dir, "UHF_20260101120100", cg(n, 1e5), cg(n, 1e5));
    evalc('compute_L1(cfg);');
    cfg.muos_bands = 1e6 * [369.98 370.02];
    write_cap(cfg.data_dir, "UHF_20260101140100", cg(n, 1e5), cg(n, 1e5));
    evalc('compute_L1(cfg);');
    O = tc.TestData.O;
    m = O.read(fullfile(cfg.out_dir, O.L1_NAME));
    verifyTrue(tc, logical(m.mixed_operator));
    verifyNotEmpty(tc, O.l1_issue(m));
end


% =========================================================================
% Fixture helpers
% =========================================================================
function cfg = small_cfg(tc, fs, Ti)
% Tiny compute_calib / compute_L1 cfg over fresh temp dirs (default npts = 1000).
    if nargin < 2, fs = 1e5; end
    if nargin < 3, Ti = 0.01; end
    d = tempname;  mkdir(d);
    data = tempname;  mkdir(data);
    tc.addTeardown(@() rmdir_safe(d));
    tc.addTeardown(@() rmdir_safe([d '_notch']));
    tc.addTeardown(@() rmdir_safe(data));
    cfg = struct();
    cfg.data_dir     = data;
    cfg.out_dir      = d;
    cfg.fs           = fs;
    cfg.Ti           = Ti;
    cfg.num_segs     = 2;
    cfg.peak_lag     = 0;
    cfg.lag_half_win = 50;
    cfg.min_bytes    = floor(fs*Ti) * 2 * 4;
    cfg.batch_size   = 200;
    cfg.use_gpu      = false;
    cfg.freq_hz      = 370e6;
    cfg.rfi_methods  = {'none'};
    cfg.rfi_bands    = [];
    cfg.muos_bands   = fs * [-0.3 0.3] + 370e6;   % RF Hz, central 60 % of the band
    cfg.T_load_K     = 303;
    cfg.rfi_bands_nl = zeros(0, 2);
    cfg.rfi_bands_l  = zeros(0, 2);
end

function X = gen_pair(cfg, gD, gR, PL, kappa, ND, NR, seed)
% NL/L complex samples: common term (power PL for L, kappa*PL for NL) with
% amplitude gains gD / gR, plus independent receiver noise ND / NR (ADC^2).
    n = cfg.num_segs * floor(cfg.fs * cfg.Ti) + 100;
    rng(seed);
    l  = cg(n, PL);
    ns = cg(n, kappa * PL);
    X.l_d  = gD * l  + cg(n, ND);
    X.l_r  = gR * l  + cg(n, NR);
    X.ns_d = gD * ns + cg(n, ND);
    X.ns_r = gR * ns + cg(n, NR);
end

function x = cg(n, p)
% Circular complex Gaussian column of power p.
    x = sqrt(p/2) * (randn(n, 1) + 1i * randn(n, 1));
end

function write_pair(cfg, X, ts_nl, ts_l)
    write_cap(cfg.data_dir, "UHF__NL_" + ts_nl, X.ns_d, X.ns_r);
    write_cap(cfg.data_dir, "UHF__L_"  + ts_l,  X.l_d,  X.l_r);
end

function write_cap(d, base, x0, x1)
% Interleaved I/Q int16 ch0 (direct) / ch1 (reflected) files.
    wr(fullfile(d, base + "_ch0.dat"), x0);
    wr(fullfile(d, base + "_ch1.dat"), x1);
end

function wr(p, x)
    v = int16(round([real(x(:)).'; imag(x(:)).']));
    fid = fopen(p, 'w');  fwrite(fid, v, 'int16');  fclose(fid);
end

function x = q(x)
% The int16 quantization write_cap applies, as complex double.
    x = double(int16(round(real(x)))) + 1i * double(int16(round(imag(x))));
end

function w = hann_col(n)
    w = 0.5 * (1 - cos(2*pi*(0:n-1)' / (n-1)));
end

function C = read_calib(cfg, method)
    E = rfi_excise();
    C = readtable(fullfile(E.method_out_dir(cfg.out_dir, method), 'BrundageSoOp_calib.csv'), ...
                  'TextType', 'string');
end

function Q = oracle(cfg, method, band, X)
% Independent L1-operator computation: Hann segments, rfi_excise on the full
% spectrum, band bins, 1/npts^2, complex cross terms averaged before abs.
    E = rfi_excise();
    npts = floor(cfg.fs * cfg.Ti);
    w = hann_col(npts);
    cfgp = cfg;  cfgp.rfi_methods = {method};
    if isempty(cfg.rfi_bands), cfgp.rfi_methods = {'none'}; end
    P = E.prepare(cfgp, npts);
    if strcmp(band, 'fd')
        mask = true(npts, 1);
    else
        mask = E.band_mask(cfg.muos_bands, cfg.freq_hz, cfg.fs, npts);
    end
    st = {{q(X.ns_d), q(X.ns_r)}, {q(X.l_d), q(X.l_r)}};
    r = zeros(2, 3);
    for s = 1:2
        acc = zeros(1, 3);
        for g = 1:cfg.num_segs
            idx = (g-1)*npts + (1:npts);
            FD = E.apply(fft(st{s}{1}(idx) .* w), method, P);
            FR = E.apply(fft(st{s}{2}(idx) .* w), method, P);
            acc = acc + [sum(abs(FD(mask)).^2), sum(abs(FR(mask)).^2), 0];
            acc(3) = acc(3) + sum(FD(mask) .* conj(FR(mask)));
        end
        r(s, :) = acc / (cfg.num_segs * npts^2);
    end
    Q.kappa = abs(r(1, 3)) / abs(r(2, 3));
    Q.gpl_d = (real(r(1, 1)) - real(r(2, 1))) / (Q.kappa - 1);
    Q.gpl_r = (real(r(1, 2)) - real(r(2, 2))) / (Q.kappa - 1);
    Q.pdn   = real(r(2, 1)) - Q.gpl_d;
    Q.prn   = real(r(2, 2)) - Q.gpl_r;
end

function rmdir_safe(d)
    if isfolder(d), rmdir(d, 's'); end
end
