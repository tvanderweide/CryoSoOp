function R = calib_compare_archive(archived_csv, new_csv, rel_tol)
% Compare an archived calib CSV with its recomputed replacement, matched by
% nl_base. Checks row membership, the identity fields (l_base, session_id,
% n_samps_nl, n_samps_l, overflow_flag) and every numeric column the two
% share, to rel_tol (default 1e-9, relative to max(|old|, 1)).
%
% R.ok is true when membership, identities and values all agree; a false R.ok
% means downstream products built on the archive (L2 chain cal, sigma0) must
% be rebuilt. Prints a one-screen verdict.
    if nargin < 3 || isempty(rel_tol), rel_tol = 1e-9; end
    A = readtable(archived_csv, 'TextType', 'string');
    B = readtable(new_csv,      'TextType', 'string');

    R = struct();
    R.n_archived  = height(A);
    R.n_new       = height(B);
    R.only_old    = setdiff(A.nl_base, B.nl_base);
    R.only_new    = setdiff(B.nl_base, A.nl_base);
    R.dup_new     = numel(B.nl_base) - numel(unique(B.nl_base));
    [~, ia, ib]   = intersect(A.nl_base, B.nl_base, 'stable');
    R.n_common    = numel(ia);
    A = A(ia, :);  B = B(ib, :);

    ident = intersect({'l_base', 'session_id', 'n_samps_nl', 'n_samps_l', 'overflow_flag'}, ...
                      intersect(A.Properties.VariableNames, B.Properties.VariableNames), 'stable');
    R.ident_mismatch = struct();
    for k = 1:numel(ident)
        f = ident{k};
        R.ident_mismatch.(f) = sum(string(A.(f)) ~= string(B.(f)));
    end

    common = intersect(A.Properties.VariableNames, B.Properties.VariableNames, 'stable');
    R.value_mismatch = struct();
    R.max_rel_diff   = struct();
    for k = 1:numel(common)
        f = common{k};
        if ismember(f, ident) || ~isnumeric(A.(f)) || ~isnumeric(B.(f)), continue; end
        a = double(A.(f));  b = double(B.(f));
        both_nan = isnan(a) & isnan(b);
        rd = abs(a - b) ./ max(abs(a), 1);
        rd(both_nan) = 0;
        rd(isnan(rd)) = Inf;   % NaN on one side only
        R.max_rel_diff.(f)   = max([rd; 0]);
        R.value_mismatch.(f) = sum(rd > rel_tol);
    end

    n_ident = sum(struct2array_safe(R.ident_mismatch));
    n_val   = sum(struct2array_safe(R.value_mismatch));
    R.ok = isempty(R.only_old) && isempty(R.only_new) && R.dup_new == 0 && ...
           n_ident == 0 && n_val == 0;

    fprintf('[calib-compare] archived %d rows, new %d rows, common %d.\n', ...
            R.n_archived, R.n_new, R.n_common);
    fprintf('[calib-compare] only in archive: %d, only in new: %d, duplicate new nl_base: %d.\n', ...
            numel(R.only_old), numel(R.only_new), R.dup_new);
    fprintf('[calib-compare] identity-field mismatches: %d; value mismatches (> %g rel): %d.\n', ...
            n_ident, rel_tol, n_val);
    if n_val > 0
        f = fieldnames(R.value_mismatch);
        bad = f(struct2array_safe(R.value_mismatch) > 0);
        fprintf('[calib-compare]   columns: %s\n', strjoin(bad', ', '));
    end
    if R.ok
        fprintf('[calib-compare] OK — legacy columns reproduced; downstream products stay valid.\n');
    else
        fprintf(['[calib-compare] DIFFERENT — re-run L2 (chain cal) and sigma0 on the new ' ...
                 'calibration before using them.\n']);
    end
end


function v = struct2array_safe(s)
% Numeric field values of a scalar struct as a column (empty for no fields).
    c = struct2cell(s);
    if isempty(c), v = zeros(0, 1); else, v = cell2mat(c(:)); end
end
