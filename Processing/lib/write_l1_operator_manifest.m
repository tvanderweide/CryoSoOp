function paths = write_l1_operator_manifest(cfg, methods, gated)
% Attest the Signal operator of an existing L1 product that predates
% compute_L1's manifest, so band-matched calibration can be paired with it.
%
% Run once per dataset AFTER confirming the settings the L1 product was made
% with (e.g. from the original job log): cfg as built by CryoSoOp.m for that
% run (fs, freq_hz, Ti, num_segs, rfi_bands, muos_bands), methods the RFI
% methods it was made with (default {'none', 'notch_interp'}), gated whether
% it was time-domain gated (default false). Writes
% <method dir>/BrundageSoOp_L1_operator.json with source "attested" and
% refuses to overwrite a manifest written by compute_L1.
    if nargin < 2 || isempty(methods), methods = {'none', 'notch_interp'}; end
    if nargin < 3 || isempty(gated), gated = false; end
    O = operator_manifest();
    E = rfi_excise();
    methods = cellstr(methods);
    cfg.gating_toggle = logical(gated);
    if gated
        if ~isfield(cfg, 'gating_mode'),          cfg.gating_mode = 'quiet'; end
        if ~isfield(cfg, 'gating_window_ms'),     cfg.gating_window_ms = NaN; end
        if ~isfield(cfg, 'gating_transition_ms'), cfg.gating_transition_ms = NaN; end
    end
    paths = strings(numel(methods), 1);
    for mi = 1:numel(methods)
        dm = E.method_out_dir(cfg.out_dir, methods{mi});
        if ~isfile(fullfile(dm, 'BrundageSoOp_L1_sig.csv'))
            error('write_l1_operator_manifest:noL1', 'No BrundageSoOp_L1_sig.csv in %s.', dm);
        end
        mp = fullfile(dm, O.L1_NAME);
        prev = O.read(mp);
        if ~isempty(prev) && isfield(prev, 'source') && strcmp(prev.source, 'compute_L1')
            error('write_l1_operator_manifest:exists', ...
                  '%s was written by compute_L1; not overwriting it.', mp);
        end
        O.write(mp, O.build(cfg, methods{mi}, 'attested'));
        paths(mi) = string(mp);
        fprintf('[L1] Attested operator manifest -> %s\n', mp);
    end
end
