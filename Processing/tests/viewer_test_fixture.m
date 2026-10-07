function F = viewer_test_fixture()
% Shared-viewer support for viewer tests: snapshot a freshly built viewer
% once per suite, then reset it to that snapshot before each test.
%   snap = F.snapshot(V);   V = F.reset(V, snap);   F.teardown(V)
% The stable scaffold is every graphics object under V.fig except the
% descendants of V.panel (plots) and V.src_box (source links), which reset
% deletes. Reset errors when the scaffold or any graphics handle held by V
% differs from the snapshot.
    F.snapshot = @snapshot;
    F.reset    = @reset;
    F.set_cfg  = @set_cfg;
    F.teardown = @teardown;
    F.STATE_PROPS = state_props();
end


function set_cfg(V, snap, cfg)
% Give the shared viewer a test's cfg. Fields the layout or catalog read at
% build time must equal the build cfg; other (render-time) fields may differ.
    base = snap.vals.cfg.v;
    build_time = {'T_load_K', 'Ti', 'data_dir', 'elev_dir', 'freq_hz', 'fs', ...
                  'num_segs', 'out_dir', 'peak_lag', 'sigma0_win_hours', ...
                  'snr_threshold', 'wx_dat'};
    names = union(fieldnames(base), fieldnames(cfg));
    for k = 1:numel(names)
        nm = names{k};
        if ~(ismember(nm, build_time) || startsWith(nm, 'rfi_')), continue, end
        same = isfield(base, nm) == isfield(cfg, nm) && ...
               (~isfield(base, nm) || isequaln(base.(nm), cfg.(nm)));
        if ~same
            error('viewer_test_fixture:cfg', ...
                  'cfg.%s differs from the shared viewer''s build cfg; build a private viewer.', nm);
        end
    end
    V.cfg = cfg;
end


function P = state_props()
% Writable component properties renders and tests change, in restore order
% (Items before ItemsData before Value; Limits before Value).
    P = {'Items', 'ItemsData', 'Limits', 'Value', 'Enable', 'Visible', ...
         'Tooltip', 'Text', 'UserData', 'RowHeight', 'ColumnWidth'};
end


function snap = snapshot(V)
    assert(isempty(V.src_box.Children), 'viewer_test_fixture:srcBox', ...
           'src_box must be empty when the snapshot is taken.');
    assert(isempty(V.panel.Children), 'viewer_test_fixture:panel', ...
           'panel must be empty when the snapshot is taken.');
    mc = metaclass(V);
    props = mc.PropertyList(~[mc.PropertyList.Constant] & ~[mc.PropertyList.Dependent]);
    snap.vals = struct();
    snap.gfx = struct();
    for k = 1:numel(props)
        nm = props(k).Name;
        v = V.(nm);
        if is_gfx(v)
            snap.gfx.(nm) = v;
        elseif isa(v, 'containers.Map')
            snap.vals.(nm) = struct('map', true, 'keys', {v.keys}, 'values', {v.values}, ...
                                    'ktype', v.KeyType, 'vtype', v.ValueType);
        else
            snap.vals.(nm) = struct('map', false, 'v', {v});
        end
    end
    snap.comps = stable(V);
    n = numel(snap.comps);
    snap.parent = gobjects(n, 1);
    snap.state = cell(n, 1);
    P = state_props();
    for k = 1:n
        h = snap.comps(k);
        if h ~= V.fig, snap.parent(k) = h.Parent; end
        s = struct();
        for j = 1:numel(P)
            if isprop(h, P{j})
                val = h.(P{j});
                if strcmp(P{j}, 'UserData') && holds_handles(val)
                    error('viewer_test_fixture:userData', ...
                          'UserData of a %s holds handles; cannot snapshot it.', class(h));
                end
                s.(P{j}) = val;
            end
        end
        snap.state{k} = s;
    end
end


function V = reset(V, snap)
    assert(isvalid(V.fig), 'viewer_test_fixture:deleted', 'Shared viewer figure was deleted.');
    delete(allchild(V.panel));
    delete(allchild(V.src_box));

    % Scaffold identity and parentage.
    cur = stable(V);
    for k = 1:numel(snap.comps)
        h = snap.comps(k);
        if ~isvalid(h)
            error('viewer_test_fixture:scaffold', ...
                  'A persistent viewer component (%d) was deleted.', k);
        end
        if h ~= V.fig && h.Parent ~= snap.parent(k)
            error('viewer_test_fixture:scaffold', ...
                  'A persistent %s was re-parented.', class(h));
        end
    end
    if numel(cur) ~= numel(snap.comps)
        extra = setdiff_gfx(cur, snap.comps);
        error('viewer_test_fixture:scaffold', ...
              '%d component(s) added outside the plot panel (first: %s).', ...
              numel(cur) - numel(snap.comps), class(extra(1)));
    end
    gnames = fieldnames(snap.gfx);
    for k = 1:numel(gnames)
        a = V.(gnames{k});  b = snap.gfx.(gnames{k});
        if ~is_gfx(a) || ~isequal(size(a), size(b)) || ~all(a(:) == b(:))
            error('viewer_test_fixture:handle', 'V.%s no longer holds its original component.', ...
                  gnames{k});
        end
    end

    % Component state, in state_props order per component.
    P = state_props();
    for k = 1:numel(snap.comps)
        h = snap.comps(k);
        s = snap.state{k};
        for j = 1:numel(P)
            if isfield(s, P{j}) && ~isequaln(h.(P{j}), s.(P{j}))
                h.(P{j}) = s.(P{j});
            end
        end
    end

    % Non-graphics viewer state.
    vnames = fieldnames(snap.vals);
    for k = 1:numel(vnames)
        e = snap.vals.(vnames{k});
        if e.map
            m = containers.Map('KeyType', e.ktype, 'ValueType', e.vtype);
            for j = 1:numel(e.keys), m(e.keys{j}) = e.values{j}; end
            V.(vnames{k}) = m;
        else
            V.(vnames{k}) = e.v;
        end
    end
end


function teardown(V)
    if ~isempty(V) && isvalid(V) && ~isempty(V.fig) && isvalid(V.fig)
        delete(V.fig);
    end
end


% ----------------------------------------------------------------------

function c = stable(V)
% Graphics objects under V.fig, excluding descendants of the transient
% containers (the containers themselves are kept).
    all_h = findall(V.fig);
    keep = true(size(all_h));
    for k = 1:numel(all_h)
        p = all_h(k).Parent;
        while ~isempty(p) && isprop(p, 'Parent') && p ~= V.fig
            if p == V.panel || p == V.src_box
                keep(k) = false;
                break
            end
            p = p.Parent;
        end
    end
    c = all_h(keep);
end


function d = setdiff_gfx(a, b)
    keep = true(size(a));
    for k = 1:numel(a)
        keep(k) = ~any(a(k) == b);
    end
    d = a(keep);
    if isempty(d), d = a(1); end
end


function tf = is_gfx(v)
    tf = ~isempty(v) && isa(v, 'matlab.graphics.Graphics');
end


function tf = holds_handles(v)
    if iscell(v)
        tf = any(cellfun(@holds_handles, v(:)));
    elseif isstruct(v)
        c = struct2cell(v);
        tf = any(cellfun(@holds_handles, c(:)));
    else
        tf = isa(v, 'handle');
    end
end
