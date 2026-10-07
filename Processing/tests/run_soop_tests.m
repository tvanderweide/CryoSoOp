function varargout = run_soop_tests(varargin)
% Run the Processing MATLAB tests affected by uncommitted changes, the full
% set, or named suites, in one MATLAB session; errors if any test fails.
% From Processing/:  addpath('tests'); run_soop_tests            % changed vs HEAD
%   run_soop_tests('full')                 run_soop_tests({'gating_test'})
%   run_soop_tests('changed', 'Base', 'origin/main', 'DryRun', true)
% Options: Base (git revision compared directly with the working tree,
% default 'HEAD'), DryRun (print the selection only), IgnoreComments
% (default true), Verbose (default true), Root / TestsDir (alternate tree).
% Selection rules: soop_test_select.
    out = run_impl(varargin{:});
    if nargout > 0, varargout{1} = out; end
end


function out = run_impl(mode, varargin)
    if nargin < 1 || isempty(mode), mode = 'changed'; end
    here = fileparts(mfilename('fullpath'));
    p = inputParser;
    p.addParameter('Base', 'HEAD');
    p.addParameter('DryRun', false);
    p.addParameter('IgnoreComments', true);
    p.addParameter('Verbose', true);
    p.addParameter('Root', fileparts(here));
    p.addParameter('TestsDir', '');
    p.parse(varargin{:});
    o = p.Results;
    root = char(o.Root);
    tests_dir = char(o.TestsDir);
    if isempty(tests_dir), tests_dir = fullfile(root, 'tests'); end

    S = soop_test_select();
    R = S.rules();
    avail = list_tests(tests_dir, R);
    out = struct('mode', '', 'selection', [], 'suites', {{}}, 'legacy', {{}}, ...
                 'results', [], 'legacy_results', [], 'passed', true);

    if iscell(mode) || (isstring(mode) && ~isscalar(mode))
        names = cellstr(mode);
        unknown = setdiff(names, [avail.framework, avail.legacy]);
        if ~isempty(unknown)
            error('run_soop_tests:unknownSuite', 'Unknown test suite(s): %s', ...
                  strjoin(unknown, ', '));
        end
        out.mode = 'named';
        out.suites = intersect(names, avail.framework);
        out.legacy = intersect(names, avail.legacy);
    else
        mode = char(mode);
        switch mode
            case 'full'
                out.mode = 'full';
                out.suites = avail.framework;
                out.legacy = avail.legacy;
            case 'changed'
                out.mode = 'changed';
                changes = collect_changes(root, char(o.Base));
                tree = S.load_tree(root, tests_dir);
                sel = S.select(changes, tree, ...
                               struct('ignore_comments', o.IgnoreComments));
                out.selection = sel;
                print_log(sel, char(o.Base));
                if sel.full
                    fprintf('A change requires the full suite.\n');
                    out.suites = avail.framework;
                    out.legacy = avail.legacy;
                else
                    out.suites = intersect(sel.suites, avail.framework);
                    out.legacy = intersect(sel.legacy, avail.legacy);
                end
            otherwise
                error('run_soop_tests:badMode', ...
                      'Mode must be ''changed'', ''full'' or a list of suite names.');
        end
    end

    fprintf('Selected %d suite(s)%s: %s\n', numel(out.suites), ...
            legacy_note(out.legacy), strjoin([out.suites, out.legacy], ', '));
    if o.DryRun, return, end
    if isempty(out.suites) && isempty(out.legacy)
        fprintf('No tests selected.\n');
        return
    end

    if isfile(fullfile(root, 'soop_setup_paths.m'))
        % Run root's copy: the current folder shadows the path.
        here_now = cd(root);
        restore = onCleanup(@() cd(here_now));
        soop_setup_paths();
        clear restore
    end
    addpath(tests_dir);

    t_all = tic;
    if ~isempty(out.suites)
        suite = matlab.unittest.Test.empty;
        for k = 1:numel(out.suites)
            f = fullfile(tests_dir, [out.suites{k} '.m']);
            try
                s = matlab.unittest.TestSuite.fromFile(f);
            catch ME
                error('run_soop_tests:discovery', 'Could not load %s: %s', ...
                      out.suites{k}, ME.message);
            end
            if isempty(s)
                error('run_soop_tests:noTests', '%s defines no tests.', out.suites{k});
            end
            suite = [suite, s]; %#ok<AGROW>
        end
        if o.Verbose
            runner = matlab.unittest.TestRunner.withTextOutput;
        else
            runner = matlab.unittest.TestRunner.withNoPlugins;
        end
        out.results = runner.run(suite);
    end

    lr = struct('name', {}, 'passed', {}, 'duration', {}, 'message', {});
    if ~isempty(out.legacy)
        % Call tests_dir's copy: the current folder shadows the path.
        here_now = cd(tests_dir);
        restore = onCleanup(@() cd(here_now));
    end
    for k = 1:numel(out.legacy)
        t = tic;  msg = '';
        try
            if o.Verbose
                ok = feval(out.legacy{k});
            else
                [~, ok] = evalc([out.legacy{k} '()']);
            end
            good = islogical(ok) && isscalar(ok) && ok;
            if ~good, msg = 'returned false'; end
        catch ME
            good = false;  msg = ME.message;
        end
        lr(end+1) = struct('name', out.legacy{k}, 'passed', good, ...
                           'duration', toc(t), 'message', msg); %#ok<AGROW>
    end
    out.legacy_results = lr;

    n_fail = 0;  n_inc = 0;
    if ~isempty(out.results)
        n_fail = sum([out.results.Failed]);
        n_inc  = sum([out.results.Incomplete]);
        print_durations(out.results);
    end
    n_leg_fail = sum(~[lr.passed]);
    for k = 1:numel(lr)
        fprintf('  %-34s %7.1f s  %s\n', lr(k).name, lr(k).duration, ...
                pass_word(lr(k).passed, lr(k).message));
    end
    fprintf('Ran %d test(s) + %d function-style test(s) in %.1f s: %d failed, %d incomplete, %d function-style failed.\n', ...
            numel(out.results), numel(lr), toc(t_all), n_fail, n_inc, n_leg_fail);
    out.passed = n_fail == 0 && n_inc == 0 && n_leg_fail == 0;
    if ~isempty(out.results)
        print_failures(out.results(~[out.results.Passed]), ~o.Verbose);
    end
    if ~out.passed
        leg = lr(~[lr.passed]);
        leg_msg = strjoin(arrayfun(@(x) sprintf('\n  %s: %s', x.name, x.message), ...
                                   leg, 'UniformOutput', false), '');
        error('run_soop_tests:failed', ...
              '%d failed, %d incomplete, %d function-style failed.%s', ...
              n_fail, n_inc, n_leg_fail, leg_msg);
    end
end


% ======================================================================
% Test inventory and reporting
% ======================================================================

function avail = list_tests(tests_dir, R)
% Framework suites (*_test.m) and function-style tests present in tests_dir.
    d = dir(fullfile(tests_dir, '*_test.m'));
    names = cellfun(@(n) n(1:end-2), {d.name}, 'UniformOutput', false);
    is_leg = ismember(names, {R.legacy.test});
    avail.framework = sort(names(~is_leg));
    avail.legacy = sort(names(is_leg));
end


function print_log(sel, base)
    fprintf('Changes vs %s:\n', base);
    if isempty(sel.log)
        fprintf('  (none)\n');
    end
    for k = 1:numel(sel.log)
        e = sel.log(k);
        s = '';
        if ~isempty(e.suites), s = [' -> ' strjoin(e.suites, ', ')]; end
        fprintf('  %s  [%s] %s%s\n', e.path, e.rule, e.detail, s);
    end
end


function print_durations(res)
    names = string({res.Name});
    file = extractBefore(names + "/", "/");
    [u, ~, j] = unique(file);
    dur = accumarray(j(:), [res.Duration]');
    cnt = accumarray(j(:), 1);
    [~, order] = sort(dur, 'descend');
    for k = order(:)'
        fprintf('  %-34s %7.1f s  (%d tests)\n', u(k), dur(k), cnt(k));
    end
end


function print_failures(bad, with_details)
% Names of failed/incomplete tests; with_details adds the first diagnostic
% (the text runner already printed it otherwise).
    for k = 1:numel(bad)
        fprintf('  FAILED  %s\n', bad(k).Name);
        if ~with_details, continue, end
        rec = bad(k).Details;
        if isfield(rec, 'DiagnosticRecord') && ~isempty(rec.DiagnosticRecord)
            txt = rec.DiagnosticRecord(1).Report;
            fprintf('%s\n', txt(1:min(end, 2000)));
        end
    end
end


function s = legacy_note(legacy)
    s = '';
    if ~isempty(legacy)
        s = sprintf(' + %d function-style', numel(legacy));
    end
end


function s = pass_word(ok, msg)
    if ok, s = 'passed'; else, s = ['FAILED: ' msg]; end
end


% ======================================================================
% Git change collection
% ======================================================================

function changes = collect_changes(root, base)
% Working-tree changes (staged + unstaged) vs base, plus untracked files,
% under root. Paths are relative to root with '/' separators.
    if isempty(regexp(base, '^[\w./~^@{}-]+$', 'once'))
        error('run_soop_tests:badBase', 'Invalid Base revision "%s".', base);
    end
    top = strtrim(git(root, 'rev-parse --show-toplevel'));
    prefix = strtrim(git(root, 'rev-parse --show-prefix'));
    [st, ~] = git(root, sprintf('rev-parse --verify --quiet "%s~0"', base), true);
    if st ~= 0
        error('run_soop_tests:badBase', 'Base revision "%s" not found.', base);
    end
    scope = prefix;
    if isempty(scope), scope = '.'; end
    unmerged = strtrim(git(top, sprintf('ls-files -u -- "%s"', scope)));
    if ~isempty(unmerged)
        error('run_soop_tests:gitStatus', ...
              'Unmerged paths present (resolve conflicts first):\n%s', unmerged);
    end
    diff_opts = '--no-ext-diff --no-textconv --no-color';

    % -z: NUL-separated records, paths verbatim (no quoting or escaping).
    tok = split_nul(git(top, sprintf('diff --name-status -z -M %s "%s" -- "%s"', ...
                                     diff_opts, base, scope)));
    changes = struct('path', {}, 'status', {}, 'old_path', {}, 'hunks', {}, ...
                     'old_lines', {}, 'new_lines', {});
    k = 1;
    while k <= numel(tok)
        code = tok{k};
        switch code(1)
            case {'A', 'M', 'D', 'T'}
                c = change(rel(tok{k+1}, prefix), code(1), '');
                k = k + 2;
            case 'R'
                c = change(rel(tok{k+2}, prefix), 'R', rel(tok{k+1}, prefix));
                k = k + 3;
            case 'C'
                c = change(rel(tok{k+2}, prefix), 'A', '');
                k = k + 3;
            otherwise
                error('run_soop_tests:gitStatus', ...
                      'Unsupported git status "%s" for %s (resolve conflicts first).', ...
                      code, tok{min(k+1, end)});
        end
        if strcmp(c.status, 'M') && endsWith(c.path, '.m')
            repo_path = [prefix c.path];
            c.hunks = soop_test_select_parse(git(top, sprintf( ...
                '-c core.quotepath=false diff -U0 %s "%s" -- "%s"', diff_opts, base, repo_path)));
            c.old_lines = split_keep(git(top, sprintf('show "%s:%s"', base, repo_path)));
            c.new_lines = split_keep(fileread(fullfile(root, c.path)));
        end
        changes(end+1) = c; %#ok<AGROW>
    end

    tok = split_nul(git(top, sprintf('ls-files -z --others --exclude-standard -- "%s"', scope)));
    for k = 1:numel(tok)
        changes(end+1) = change(rel(tok{k}, prefix), '?', ''); %#ok<AGROW>
    end
end


function c = split_nul(txt)
% Fields of git's NUL-separated (-z) output.
    c = strsplit(txt, char(0), 'CollapseDelimiters', false);
    c = c(~cellfun(@isempty, c));
end


function H = soop_test_select_parse(text)
    S = soop_test_select();
    H = S.parse_diff(text);
end


function c = change(path, status, old_path)
    c = struct('path', path, 'status', status, 'old_path', old_path, ...
               'hunks', [], 'old_lines', {{}}, 'new_lines', {{}});
end


function [out, st_out] = git(dir, args, allow_fail)
% Run git in dir; stdout only, read from a file as UTF-8 so NUL separators
% (-z) and non-ASCII paths survive (system() output stops at a NUL). Stderr
% warnings such as line-ending notices stay out of parsed output and are
% shown on failure. With allow_fail, returns the status as the first output.
    if nargin < 3, allow_fail = false; end
    out_file = [tempname '.txt'];
    err_file = [tempname '.txt'];
    cleanup = onCleanup(@() cellfun(@delete_if, {out_file, err_file}));
    st = system(sprintf('git -C "%s" %s >"%s" 2>"%s"', dir, args, out_file, err_file));
    txt = '';
    if isfile(out_file)
        fid = fopen(out_file, 'r');
        txt = native2unicode(fread(fid, Inf, '*uint8')', 'UTF-8');
        fclose(fid);
    end
    if allow_fail
        out = st;  st_out = txt;
        return
    end
    if st ~= 0
        err = '';
        if isfile(err_file), err = fileread(err_file); end
        error('run_soop_tests:git', 'git %s failed: %s', args, strtrim([txt err]));
    end
    out = txt;
end


function delete_if(f)
    if isfile(f), delete(f); end
end


function r = rel(p, prefix)
% A git path (from -z output) relative to the Processing root.
    r = p;
    if startsWith(r, prefix), r = r(numel(prefix)+1:end); end
end


function c = split_keep(txt)
    c = regexp(txt, '\r?\n', 'split');
end
