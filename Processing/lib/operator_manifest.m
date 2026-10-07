function F = operator_manifest()
% Signal-operator manifests: the processing settings behind an L1 product's
% channel powers or compute_calib's band-matched calibration columns.
%
% Returns a struct of function handles (same idiom as rfi_excise):
%   O = operator_manifest();  m = O.build(cfg, method, source);
%   O.write(path, m);  m = O.read(path);  d = O.compare(a, b);
% A manifest is a JSON sidecar in the method product dir (O.L1_NAME for
% compute_L1, O.CALIB_NAME for compute_calib). O.compare lists the operator
% fields that differ, so band-matched calibration is subtracted only from L1
% channel powers made by the same window, segmentation, RFI operator and band.

    F.L1_NAME    = 'BrundageSoOp_L1_operator.json';
    F.CALIB_NAME = 'BrundageSoOp_calib_bandmatch.json';
    F.SCHEMA     = 'cryosoop-signal-operator-1';
    F.build      = @build;
    F.write      = @write;
    F.read       = @read;
    F.compare    = @compare;
    F.l1_issue   = @l1_issue;
end


% =========================================================================
function m = build(cfg, method, source)
% Manifest of the L1 Signal operator for one RFI method. source is
% 'compute_L1', 'compute_calib' or 'attested'. rfi_bands are recorded only
% for 'notch_interp' ('none' ignores them). Gating fields describe cfg.
    method = char(method);
    m = struct();
    m.schema        = 'cryosoop-signal-operator-1';
    m.source        = char(source);
    m.written       = char(string(datetime('now'), 'yyyy-MM-dd HH:mm:ss'));
    m.fs            = cfg.fs;                     % sample rate (Hz)
    m.freq_hz       = cfg.freq_hz;                % RF center (Hz)
    m.Ti            = cfg.Ti;                     % segment length (s)
    m.npts          = floor(cfg.fs * cfg.Ti);     % samples per segment
    m.num_segs      = cfg.num_segs;               % segments averaged
    m.window        = 'hann 0.5*(1-cos(2*pi*n/(npts-1))), n=0..npts-1';
    m.normalization = 'segment-mean sum(|Fm|^2)/npts^2 over band bins; Fm unshifted fft';
    m.method        = method;
    if strcmp(method, 'notch_interp')
        m.rfi_bands = norm_bands(getfield_default(cfg, 'rfi_bands', zeros(0, 2)));
    else
        m.rfi_bands = zeros(0, 2);
    end
    m.muos_bands    = norm_bands(getfield_default(cfg, 'muos_bands', zeros(0, 2)));
    m.gating_toggle = isfield(cfg, 'gating_toggle') && isequal(cfg.gating_toggle, true);
    if m.gating_toggle
        m.gating_mode          = char(cfg.gating_mode);
        m.gating_window_ms     = cfg.gating_window_ms;
        m.gating_transition_ms = cfg.gating_transition_ms;
    end
end


% =========================================================================
function write(path, m)
% Write manifest m as pretty-printed JSON (bands as [[lo, hi], ...] rows).
    m.rfi_bands  = band_rows(m.rfi_bands);
    m.muos_bands = band_rows(m.muos_bands);
    fid = fopen(path, 'w');
    if fid < 0
        error('operator_manifest:write', 'Cannot write %s.', path);
    end
    fwrite(fid, jsonencode(m, 'PrettyPrint', true), 'char');
    fclose(fid);
end


% =========================================================================
function m = read(path)
% Read a manifest; [] when the file is absent or unreadable.
    m = [];
    if ~isfile(path), return; end
    try
        m = jsondecode(fileread(path));
    catch
        m = [];
        return;
    end
    if ~isstruct(m), m = []; return; end
    for f = {'rfi_bands', 'muos_bands'}
        if isfield(m, f{1}), m.(f{1}) = norm_bands(m.(f{1})); end
    end
end


% =========================================================================
function d = compare(a, b, extra)
% Names of the operator fields on which manifests a and b differ. Numeric
% fields compare to 1e-9 relative; bands compare as sorted [lo hi] rows.
% extra (optional cellstr) adds fields to the compared set. 'source' and
% 'written' never compare. A missing field differs.
    keys = {'schema', 'fs', 'freq_hz', 'Ti', 'npts', 'num_segs', 'window', ...
            'normalization', 'method', 'rfi_bands', 'muos_bands'};
    if nargin > 2, keys = [keys, cellstr(extra)]; end
    d = {};
    for k = 1:numel(keys)
        f = keys{k};
        if ~isfield(a, f) || ~isfield(b, f)
            d{end+1} = f; %#ok<AGROW>
            continue;
        end
        va = a.(f);  vb = b.(f);
        if any(strcmp(f, {'rfi_bands', 'muos_bands'}))
            same = bands_equal(va, vb);
        elseif isnumeric(va) || islogical(va)
            same = (isnumeric(vb) || islogical(vb)) && isequal(size(va), size(vb)) && ...
                   all(abs(double(va(:)) - double(vb(:))) <= 1e-9 * max(1, abs(double(va(:)))));
        else
            same = strcmp(char(string(va)), char(string(vb)));
        end
        if ~same, d{end+1} = f; end %#ok<AGROW>
    end
end


% =========================================================================
function msg = l1_issue(m)
% Reason an L1 manifest cannot pair with ungated band-matched calibration
% ('' when it can): gated L1, or an L1 product appended under changed settings.
    msg = '';
    if isfield(m, 'gating_toggle') && isequal(logical(m.gating_toggle), true)
        msg = 'the L1 product is time-domain gated';
    elseif isfield(m, 'mixed_operator') && isequal(logical(m.mixed_operator), true)
        msg = 'the L1 product was appended under changed operator settings';
    end
end


% =========================================================================
function b = norm_bands(b)
% N x 2 double [f_lo f_hi] rows (RF Hz); JSON decodes one row as a column.
    if isempty(b), b = zeros(0, 2); return; end
    b = reshape(double(b), [], 2);
end


function c = band_rows(b)
% Cell of 1 x 2 rows so jsonencode always writes [[lo, hi], ...].
    b = norm_bands(b);
    c = num2cell(b, 2);
    if isempty(c), c = {}; end
end


function tf = bands_equal(a, b)
% Band lists equal as sorted rows (lo <= hi within each row), 1e-6 Hz tolerance.
    a = sortrows(sort(norm_bands(a), 2));
    b = sortrows(sort(norm_bands(b), 2));
    tf = isequal(size(a), size(b)) && all(abs(a(:) - b(:)) <= 1e-6);
end


function v = getfield_default(s, name, default)
% cfg field with a fallback when absent/empty.
    if isfield(s, name) && ~isempty(s.(name)), v = s.(name); else, v = default; end
end
