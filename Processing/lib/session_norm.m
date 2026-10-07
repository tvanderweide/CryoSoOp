function [s, n_bad] = session_norm(raw)
% Canonicalize persisted session sentinels on the CSV read path:
% trim, '\' -> '/', case-normalize the reserved sentinels, and validate the
% "<YYYYMMDD>/<HHMMSS>" run-key shape. Anything else is malformed and fails
% closed to "unknown" — session_key.m guarantees canonical values at write
% time, but hand-edited or foreign CSVs must not be trusted as keys.
    s = strtrim(string(raw));
    s = strrep(s, '\', '/');
    s(ismissing(s) | s == "") = "unknown";
    s(strcmpi(s, "legacy-flat")) = "legacy-flat";
    s(strcmpi(s, "unknown"))     = "unknown";
    keyish = ~ismember(s, ["legacy-flat", "unknown"]);
    okkey  = ~cellfun(@isempty, regexp(cellstr(s), '^\d{8}/\d{6}$', 'once'));
    bad    = keyish & ~okkey(:);
    n_bad  = sum(bad);
    s(bad) = "unknown";
end
