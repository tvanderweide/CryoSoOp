function S = soop_test_select()
% Change-to-test selection for run_soop_tests. Returns a struct of handles:
% rules, select, parse_diff, functions_in, comment_only, load_tree.
% Selection is text-reference based and errs toward running more suites; the
% rule table below is the one place that encodes knowledge text matching
% cannot recover (viewer shell files, render_now view-name dispatch).
    S.rules        = @rules;
    S.select       = @select;
    S.parse_diff   = @parse_diff;
    S.functions_in = @functions_in;
    S.comment_only = @comment_only;
    S.load_tree    = @load_tree;
end


function R = rules()
% Selection rule table.
    % Viewer shell files: build or dispatch every view. A dependency reaching
    % one selects every suite that references it.
    R.shell = {'soop_viewer_layout', 'soop_viewer_callbacks', ...
               'BrundageSoOp_viewer', 'SoopViewerState'};
    % Any change here selects the full suite.
    R.full_trigger = {'soop_setup_paths'};
    % render_now dispatch (soop_viewer_callbacks render_now is the source of
    % truth): view-name prefixes routed to each render file. A render file's
    % edge into soop_viewer_callbacks is this dispatch and is routed by prefix
    % instead of by the callbacks shell.
    R.dispatcher = 'soop_viewer_callbacks';
    R.render = struct( ...
        'soop_viewer_render_l1',     {{'L1:', 'Lag:', 'Data availability'}}, ...
        'soop_viewer_render_l2',     {{'L2:'}}, ...
        'soop_viewer_render_calib',  {{'Calib:'}}, ...
        'soop_viewer_render_sigma0', {{'Radar Cal:'}}, ...
        'soop_viewer_render_rfi',    {{'RFI: Season'}}, ...
        'soop_viewer_render_raw',    {{'Raw:'}});
    % Function-style tests run outside matlab.unittest: test name -> source.
    R.legacy = struct('test', {'rfi_excise_test'}, 'source', {'rfi_excise'});
    % Test infrastructure files -> the suite that exercises them.
    R.infra = struct('file', {'soop_test_select', 'run_soop_tests'}, ...
                     'suite', {'soop_test_select_test', 'soop_test_select_test'});
    % Non-.m extensions with no runtime effect.
    R.ignore_ext = {'.md'};
end


% ======================================================================
% Selection
% ======================================================================

function sel = select(changes, tree, opts)
% changes: struct array (path, status, old_path, hunks, old_lines, new_lines),
%   path relative to the Processing root with '/' separators; status one of
%   'A' 'M' 'D' 'R' 'T' '?' (untracked). hunks from parse_diff ([] = unknown).
% tree: from load_tree. opts.ignore_comments (default true).
% sel: full (logical), suites (cellstr), legacy (cellstr), log (struct array
%   path / rule / detail / suites).
    if nargin < 3, opts = struct(); end
    if ~isfield(opts, 'ignore_comments'), opts.ignore_comments = true; end
    R = rules();
    sel = struct('full', false, 'suites', {{}}, 'legacy', {{}}, ...
                 'log', struct('path', {}, 'rule', {}, 'detail', {}, 'suites', {}));
    for k = 1:numel(changes)
        c = changes(k);
        if strcmp(c.status, 'R')
            % Old path removed + new path added, each classified on its own.
            old = c;  old.path = char(c.old_path);  old.status = 'D';  old.old_path = '';
            c.status = 'A';  c.old_path = '';
            parts = [old, c];
        else
            parts = c;
        end
        for c = parts
            [sel, entry] = select_one(c, tree, R, opts, sel);
            sel.log(end+1) = entry;
        end
    end
    is_leg = ismember(sel.suites, {R.legacy.test});
    sel.legacy = unique([sel.legacy, sel.suites(is_leg)]);
    sel.suites = unique(sel.suites(~is_leg));
end


function [sel, e] = select_one(c, tree, R, opts, sel)
    [folder, name, ext] = fileparts(c.path);
    e = struct('path', c.path, 'rule', '', 'detail', '', 'suites', {{}});
    in_tests = strcmp(folder, tree.tests_rel);

    if any(strcmpi(ext, R.ignore_ext))
        e.rule = 'ignored';  e.detail = 'documentation';
        return
    end

    if ~strcmp(ext, '.m')
        % Data/config file: suites whose text names the file.
        hits = tests_containing(tree, [name ext], false);
        e.suites = hits;
        if isempty(hits)
            e.rule = 'no selection rule';
            e.detail = 'no test references this file name';
        else
            e.rule = 'file-name reference';
        end
        sel.suites = [sel.suites, hits];
        return
    end

    if in_tests
        [sel, e] = select_test_file(c, name, tree, R, sel, e);
        return
    end

    if ismember(name, R.full_trigger)
        e.rule = 'full';  e.detail = 'path setup';
        sel.full = true;
        return
    end

    if strcmp(c.status, 'M') && opts.ignore_comments && ~isempty(c.hunks) ...
            && comment_only(c.hunks)
        e.rule = 'ignored';  e.detail = 'comment-only change';
        return
    end

    % Seed node: whole file unless a modified hub maps to named functions.
    fns = {};
    detail = 'whole file';
    if strcmp(c.status, 'M') && is_hub(tree, name) && ~ismember(name, R.shell)
        fns = changed_functions(c);
        if ~isempty(fns)
            detail = sprintf('functions: %s', strjoin(fns, ', '));
        else
            % Whole hub, including functions the change deleted.
            fns = unique([{tree.fn.(name).name}, {tree.reg.(name).target}, ...
                          removed_declarations(c)]);
        end
    end
    seeds = struct('file', name, 'fns', {fns});

    [suites, legacy, reached] = propagate(seeds, tree, R);
    e.suites = suites;
    sel.suites = [sel.suites, suites];
    sel.legacy = [sel.legacy, legacy];

    has_users = ~isempty(setdiff(source_users(tree, name), {name}));
    if isempty(suites) && isempty(legacy)
        if strcmp(c.status, 'D') || has_users
            e.rule = 'full';
            e.detail = 'no test reach found for a file other sources use';
            sel.full = true;
        else
            e.rule = 'no selection rule';
            e.detail = 'no test or source references this file';
        end
        return
    end
    e.rule = 'dependency';
    e.detail = sprintf('%s; reached %s', detail, strjoin(reached, ', '));
end


function [sel, e] = select_test_file(c, name, tree, R, sel, e)
    is_legacy = ismember(name, {R.legacy.test});
    if endsWith(name, '_test')
        if strcmp(c.status, 'D')
            e.rule = 'ignored';  e.detail = 'test file deleted';
        elseif is_legacy
            e.rule = 'test file';  e.suites = {name};
            sel.legacy{end+1} = name;
        else
            e.rule = 'test file';  e.suites = {name};
            sel.suites{end+1} = name;
        end
        return
    end
    infra = strcmp({R.infra.file}, name);
    hits = tests_containing(tree, name, true);
    if any(infra)
        hits = [hits, {R.infra(infra).suite}];
    end
    hits = setdiff(unique(hits), {name});
    e.suites = hits;
    if isempty(hits)
        e.rule = 'no selection rule';  e.detail = 'test helper not referenced';
    else
        e.rule = 'test helper';
    end
    sel.suites = [sel.suites, hits];
end


function [suites, legacy, reached] = propagate(seeds, tree, R)
% Reverse-dependency closure from seed nodes. A node is a source file, whole
% or restricted to named local functions (hub refinement).
    suites = {};  legacy = {};  reached = {};
    queue = seeds;
    done_whole = {};
    done_fn = containers.Map('KeyType', 'char', 'ValueType', 'any');
    render_files = fieldnames(R.render);
    while ~isempty(queue)
        node = queue(1);  queue(1) = [];
        f = node.file;
        if ismember(f, done_whole), continue, end

        if isempty(node.fns) && is_hub(tree, f) && ~ismember(f, R.shell)
            % Whole hub: every local function and registered target counts
            % as changed.
            node.fns = unique([{tree.fn.(f).name}, {tree.reg.(f).target}]);
        end

        if ismember(f, {R.legacy.source})
            legacy = [legacy, {R.legacy(strcmp({R.legacy.source}, f)).test}]; %#ok<AGROW>
        end

        if isempty(node.fns)
            done_whole{end+1} = f; %#ok<AGROW>
            reached{end+1} = f; %#ok<AGROW>
            names = {f};
        else
            seen = {};
            if isKey(done_fn, f), seen = done_fn(f); end
            new = setdiff(node.fns, seen);
            if isempty(new), continue, end
            done_fn(f) = union(seen, new);
            closure = caller_closure(tree, f, new);
            names = unique([closure, exported_names(tree, f, closure)]);
            % The hub's file name is not propagated: sources and tests name it
            % only to construct the handle struct, and reach code through
            % the function names collected here.
            reached{end+1} = sprintf('%s>{%s}', f, strjoin(closure, ',')); %#ok<AGROW>
        end

        for n = names(:)'
            suites = [suites, tests_containing(tree, n{1}, true)]; %#ok<AGROW>
        end

        is_render = ismember(f, render_files);
        if is_render
            pre = R.render.(f);
            for p = pre(:)'
                suites = [suites, tests_containing(tree, p{1}, false)]; %#ok<AGROW>
            end
        end

        % Source files referencing any of the names become changed: a hub at
        % the local functions using the name, any other file whole.
        for n = names(:)'
            users = source_users(tree, n{1});
            users = setdiff(users, {f});
            if is_render
                users = setdiff(users, {R.dispatcher});
            end
            for u = users(:)'
                if ismember(u{1}, done_whole), continue, end
                fns = {};
                if is_hub(tree, u{1}) && ~ismember(u{1}, R.shell)
                    fns = using_functions(tree, u{1}, n{1});
                end
                queue(end+1) = struct('file', u{1}, 'fns', {fns}); %#ok<AGROW>
            end
        end
    end
    suites = unique(suites);
    legacy = unique(legacy);
    reached = unique(reached, 'stable');
end


% ======================================================================
% Hub analysis
% ======================================================================

function tf = is_hub(tree, f)
    tf = isfield(tree.reg, f) && ~isempty(tree.reg.(f));
end


function names = caller_closure(tree, f, changed)
% Local functions of hub f that reach any changed function through calls,
% @handle references or registered property names (transitive, cycle-safe),
% plus the changed ones. The main function only registers handles;
% exported_names covers that edge.
    F = tree.fn.(f);
    names = changed(:)';
    grew = true;
    while grew
        grew = false;
        targets = [names, exported_names(tree, f, names)];
        for k = 2:numel(F)
            if ismember(F(k).name, names), continue, end
            if any(ismember(targets, F(k).words))
                names{end+1} = F(k).name; %#ok<AGROW>
                grew = true;
            end
        end
    end
end


function fns = using_functions(tree, f, word)
% Local functions of hub f whose code uses word; {} (whole file) when the
% main function does, no function span does, or the layout is unsafe.
    F = tree.fn.(f);
    hit = cellfun(@(w) ismember(word, w), {F.words});
    fns = {};
    if tree.safe.(f) && ~hit(1) && any(hit)
        fns = {F(hit).name};
    end
end


function props = exported_names(tree, f, locals)
% Registered handle-struct property names whose target is in locals.
    reg = tree.reg.(f);
    props = {reg(ismember({reg.target}, locals)).prop};
end


function fns = changed_functions(c)
% Local functions whose code lines a modified file's hunks touch. Returns {}
% (whole file) when any touched code line falls in the main function, before
% the first function, or in an unparseable region, or on a block-comment
% delimiter.
    fns = {};
    if isempty(c.hunks) || isempty(c.old_lines) || isempty(c.new_lines)
        return
    end
    [Fo, ok_o] = functions_in(c.old_lines);
    [Fn, ok_n] = functions_in(c.new_lines);
    if ~ok_o || ~ok_n || isempty(Fo) || isempty(Fn), return, end
    got = {};
    for h = c.hunks(:)'
        touched = [h.removed(:); h.added(:)];
        if any(is_delim(touched)), return, end
        % A column-0 end moves function boundaries.
        if any(~cellfun(@isempty, regexp(touched, '^end\>', 'once'))), return, end
        for side = 1:2
            if side == 1
                lines = h.removed;  start = h.old_start;  F = Fo;
            else
                lines = h.added;    start = h.new_start;  F = Fn;
            end
            for j = 1:numel(lines)
                if is_comment_line(lines{j}), continue, end
                k = owner(F, start + j - 1);
                if k <= 1, fns = {}; return, end   % main or before first fn
                got{end+1} = F(k).name; %#ok<AGROW>
                % A changed declaration line also renames/creates a function.
                nm = decl_name(lines{j});
                if ~isempty(nm), got{end+1} = nm; end %#ok<AGROW>
            end
        end
    end
    fns = unique(got);
end


function names = removed_declarations(c)
% Function names declared on lines a modified file's hunks remove.
    names = {};
    for h = c.hunks(:)'
        for j = 1:numel(h.removed)
            nm = decl_name(h.removed{j});
            if ~isempty(nm), names{end+1} = nm; end %#ok<AGROW>
        end
    end
end


function k = owner(F, line)
% Index of the column-0 function whose span contains line (0 = before first).
    k = find([F.first] <= line, 1, 'last');
    if isempty(k), k = 0; end
end


function [F, ok] = functions_in(lines)
% Column-0 function declarations and their spans (declaration to the line
% before the next column-0 declaration), with words: identifiers used in the
% span (code_words). Indented declarations are nested functions of the
% enclosing span. ok is false when the layout cannot be attributed safely:
% an unparsed column-0 declaration (e.g. an output list continued with ...),
% code after a span's closing column-0 end (e.g. an indented local function),
% or an indented declaration in a span with no column-0 end.
    F = struct('name', {}, 'first', {}, 'last', {}, 'words', {});
    ok = true;
    starts = [];  names = {};
    for k = 1:numel(lines)
        if isempty(regexp(lines{k}, '^function\>', 'once')), continue, end
        nm = decl_name(lines{k});
        if isempty(nm) || (contains(lines{k}, '[') && ~contains(lines{k}, ']'))
            ok = false;
        end
        starts(end+1) = k; %#ok<AGROW>
        names{end+1} = nm; %#ok<AGROW>
    end
    for j = 1:numel(starts)
        last = numel(lines);
        if j < numel(starts), last = starts(j+1) - 1; end
        body = lines(starts(j)+1:last);
        code = ~cellfun(@is_comment_line, body);
        ends = find(~cellfun(@isempty, regexp(body, '^end\>', 'once')));
        nested = ~cellfun(@isempty, regexp(body, '^\s+function\>', 'once'));
        if ~isempty(ends)
            if any(code(ends(end)+1:end)), ok = false; end
        elseif any(nested)
            ok = false;
        end
        F(end+1) = struct('name', names{j}, 'first', starts(j), 'last', last, ...
                          'words', {code_words(body)}); %#ok<AGROW>
    end
end


function words = code_words(lines)
% Identifiers in code: full-line comments, string literals and trailing
% comments removed. Source code dispatches by direct calls and handles only
% (no feval/str2func), so names inside strings (message IDs, labels,
% documentation hyperlinks) are not dependencies.
    lines = lines(~cellfun(@is_comment_line, lines));
    % A quote after an identifier, closing bracket, dot or quote is transpose.
    lines = regexprep(lines, '(?<![\w\)\]\}\.''])''[^''\n]*(?:''''[^''\n]*)*''', ' ');
    lines = regexprep(lines, '"[^"\n]*(?:""[^"\n]*)*"', ' ');
    lines = regexprep(lines, '%.*$', '');
    words = unique(regexp(strjoin(lines, newline), '[A-Za-z_]\w*', 'match'));
end


function nm = decl_name(line)
    tok = regexp(line, ['^\s*function\s+(?:\[[^\]]*\]\s*=\s*|[A-Za-z_]\w*\s*=\s*)?' ...
                        '([A-Za-z_]\w*)'], 'tokens', 'once');
    nm = '';
    if ~isempty(tok), nm = tok{1}; end
end


% ======================================================================
% Diff parsing and comment classification
% ======================================================================

function H = parse_diff(text)
% Hunks of a `git diff -U0` text: old_start/old_count/new_start/new_count and
% the removed/added line bodies (without the -/+ marker).
    H = struct('old_start', {}, 'old_count', {}, 'new_start', {}, ...
               'new_count', {}, 'removed', {}, 'added', {});
    lines = regexp(char(text), '\r?\n', 'split');
    for k = 1:numel(lines)
        L = lines{k};
        tok = regexp(L, '^@@ -([\d,]+) \+([\d,]+) @@', 'tokens', 'once');
        if ~isempty(tok)
            [os, oc] = range_of(tok{1});
            [ns, nc] = range_of(tok{2});
            H(end+1) = struct('old_start', os, 'old_count', oc, 'new_start', ns, ...
                'new_count', nc, 'removed', {{}}, 'added', {{}}); %#ok<AGROW>
            continue
        end
        if isempty(H) || isempty(L), continue, end
        if startsWith(L, '-') && ~startsWith(L, '---')
            H(end).removed{end+1} = L(2:end);
        elseif startsWith(L, '+') && ~startsWith(L, '+++')
            H(end).added{end+1} = L(2:end);
        end
    end
end


function [start, count] = range_of(s)
% "start" or "start,count" of a hunk header (count defaults to 1).
    v = str2double(strsplit(s, ','));
    start = v(1);
    count = 1;
    if numel(v) > 1, count = v(2); end
end


function tf = comment_only(H)
% True when every added/removed line is blank or an ordinary % comment and no
% line is a block-comment delimiter (%{ / %}).
    all_lines = {};
    for h = H(:)'
        all_lines = [all_lines, h.removed(:)', h.added(:)']; %#ok<AGROW>
    end
    tf = ~isempty(all_lines) && ~any(is_delim(all_lines)) ...
         && all(cellfun(@is_comment_line, all_lines));
end


function tf = is_comment_line(s)
    t = strtrim(s);
    tf = isempty(t) || (startsWith(t, '%') && ~any(strcmp(t, {'%{', '%}'})));
end


function tf = is_delim(lines)
    tf = cellfun(@(s) any(strcmp(strtrim(s), {'%{', '%}'})), lines);
end


% ======================================================================
% Source/test tree
% ======================================================================

function tree = load_tree(root, tests_dir)
% Index the .m sources under root (excluding tests_dir) and the files in
% tests_dir. Source word sets come from code_words; test text is raw.
    root = char(root);  tests_dir = char(tests_dir);
    tree.root = root;
    tree.tests_rel = strrep(relpath(root, tests_dir), '\', '/');
    tree.src = struct('name', {}, 'words', {});
    tree.fn = struct();
    tree.reg = struct();
    tree.safe = struct();
    d = dir(fullfile(root, '**', '*.m'));
    for k = 1:numel(d)
        p = fullfile(d(k).folder, d(k).name);
        if startsWith(p, [tests_dir filesep]) || strcmp(d(k).folder, tests_dir)
            continue
        end
        [~, name] = fileparts(d(k).name);
        lines = read_lines(p);
        tree.src(end+1) = struct('name', name, 'words', {code_words(lines)});
        [F, ok] = functions_in(lines);
        reg = registrations(lines, F);
        if ~isempty(reg) && isvarname(name)
            % An unsafe layout keeps hub status (its registered names still
            % select consumers) but is never refined below whole file.
            tree.fn.(name) = F;
            tree.reg.(name) = reg;
            tree.safe.(name) = ok;
        end
    end
    t = dir(fullfile(tests_dir, '*.m'));
    tree.tests = struct('name', {}, 'text', {}, 'words', {});
    for k = 1:numel(t)
        [~, name] = fileparts(t(k).name);
        txt = strjoin(read_lines(fullfile(tests_dir, t(k).name)), newline);
        tree.tests(end+1) = struct('name', name, 'text', txt, ...
            'words', {unique(regexp(txt, '[A-Za-z_]\w*', 'match'))});
    end
end


function reg = registrations(lines, F)
% Handle-struct registrations `X.prop = @target;` in the main function body.
% Targets are kept even when no parsed local function matches them.
    reg = struct('prop', {}, 'target', {});
    if numel(F) < 2, return, end
    body = lines(F(1).first:F(1).last);
    for k = 1:numel(body)
        tok = regexp(body{k}, '^\s*\w+\.(\w+)\s*=\s*@(\w+)\s*;', 'tokens', 'once');
        if ~isempty(tok)
            reg(end+1) = struct('prop', tok{1}, 'target', tok{2}); %#ok<AGROW>
        end
    end
end


function hits = tests_containing(tree, needle, as_word)
% Names of test files (minus extension) that contain needle.
    hits = {};
    for k = 1:numel(tree.tests)
        if as_word
            hit = ismember(needle, tree.tests(k).words);
        else
            hit = contains(tree.tests(k).text, needle);
        end
        if hit && endsWith(tree.tests(k).name, '_test')
            hits{end+1} = tree.tests(k).name; %#ok<AGROW>
        end
    end
end


function users = source_users(tree, word)
    users = {tree.src(cellfun(@(w) ismember(word, w), {tree.src.words})).name};
end


function lines = read_lines(p)
    txt = fileread(p);
    lines = regexp(txt, '\r?\n', 'split');
end


function r = relpath(root, p)
    root = strrep(char(root), '\', '/');  p = strrep(char(p), '\', '/');
    if ~endsWith(root, '/'), root = [root '/']; end
    if startsWith(p, root), r = p(numel(root)+1:end); else, r = p; end
end
