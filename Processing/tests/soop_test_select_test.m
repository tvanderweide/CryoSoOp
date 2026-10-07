function tests = soop_test_select_test
% Tests for soop_test_select (change-to-test selection) on a synthetic source
% tree, oracle selections on the real Processing tree, and run_soop_tests
% against a temporary git repository.
% Run: matlab -batch "addpath('tests'); runtests('soop_test_select_test')"
    tests = functiontests(localfunctions);
end


function setupOnce(tc)
    tc.TestData.S = soop_test_select();
    f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    root = fullfile(f.Folder, 'src tree');
    tc.TestData.root = root;
    tc.TestData.hub = hub_lines();
    write_tree(root, tc.TestData.hub);
    tc.TestData.tree = tc.TestData.S.load_tree(root, fullfile(root, 'tests'));
end


% ------------------------------------------------------------ synthetic tree

function L = hub_lines()
% Synthetic handle-struct hub. Line numbers are referenced by the tests.
    L = {
        'function H = hub()'                 %  1
        '% Synthetic hub.'                   %  2
        '    H.pub_a = @pub_a;'              %  3
        '    H.pub_b = @pub_b;'              %  4
        '    H.alias = @priv_c;'             %  5
        'end'                                %  6
        ''                                   %  7
        'function y = pub_a(x)'              %  8
        '    y = priv_helper(x);'            %  9
        'end'                                % 10
        ''                                   % 11
        'function y = pub_b(x)'              % 12
        '    y = pub_a(x) + 1;'              % 13
        'end'                                % 14
        ''                                   % 15
        'function y = priv_c(x)'             % 16
        '    y = x;'                         % 17
        'end'                                % 18
        ''                                   % 19
        'function y = priv_helper(x)'        % 20
        '    y = 2 * x;'                     % 21
        'end'                                % 22
        }';
end


function write_tree(root, hub)
    put(root, 'lib/hub.m', hub);
    put(root, 'viewer/soop_viewer_render_l2.m', {
        'function soop_viewer_render_l2(V)'
        '    H = hub();'
        '    y = H.pub_b(V);'
        'end'});
    put(root, 'viewer/soop_viewer_callbacks.m', {
        'function CB = soop_viewer_callbacks()'
        '    CB.render_now = @render_now;'
        'end'
        'function render_now(V)'
        '    soop_viewer_render_l2(V);'
        'end'});
    put(root, 'viewer/soop_viewer_layout.m', {
        'function soop_viewer_layout(V)'
        '    H = hub();'
        '    V.x = H.alias(1);'
        'end'});
    put(root, 'lib/plain.m', {'function y = plain(x)', '    y = x;', 'end'});
    put(root, 'lib/orphan.m', {'function y = orphan(x)', '    y = x;', 'end'});
    put(root, 'lib/deep.m', {'function y = deep(x)', '    y = x;', 'end'});
    put(root, 'tools/cli.m', {'function cli()', '    z = deep(1);', ...
                              '    disp(''plain orphan'');  % plain', 'end'});
    put(root, 'rfi/rfi_excise.m', {'function y = rfi_excise(x)', '    y = x;', 'end'});
    put(root, 'soop_setup_paths.m', {'function soop_setup_paths()', 'end'});
    put(root, 'site.json', {'{}'});
    put(root, 'tests/a_test.m', {'function tests = a_test', 'H = hub(); H.pub_a(1);', 'end'});
    put(root, 'tests/b_test.m', {'function tests = b_test', 'k = ''L2: Candidates'';', 'end'});
    put(root, 'tests/c_test.m', {'function tests = c_test', ...
        'soop_viewer_callbacks(); soop_viewer_layout(V); viewer_helper();', 'end'});
    put(root, 'tests/d_test.m', {'function tests = d_test', ...
        'plain(1); f = ''site.json'';', 'end'});
    put(root, 'tests/e_test.m', {'function tests = e_test', 'H.alias(2);', 'end'});
    put(root, 'tests/f_test.m', {'function tests = f_test', 'H.old_fn(2);', 'end'});
    put(root, 'tests/rfi_excise_test.m', {'function ok = rfi_excise_test()', 'ok = true;', 'end'});
    put(root, 'tests/viewer_helper.m', {'function viewer_helper()', 'end'});
end


function put(root, rel, lines)
    p = fullfile(root, rel);
    if ~isfolder(fileparts(p)), mkdir(fileparts(p)); end
    fid = fopen(p, 'w');
    fprintf(fid, '%s\n', lines{:});
    fclose(fid);
end


function h = hunk(old_start, removed, new_start, added)
    h = struct('old_start', old_start, 'old_count', numel(removed), ...
               'new_start', new_start, 'new_count', numel(added), ...
               'removed', {removed}, 'added', {added});
end


function c = modified(path, hunks, old_lines, new_lines)
    c = struct('path', path, 'status', 'M', 'old_path', '', 'hunks', hunks, ...
               'old_lines', {old_lines}, 'new_lines', {new_lines});
end


function c = whole(path, status, old_path)
    if nargin < 2, status = '?'; end
    if nargin < 3, old_path = ''; end
    c = struct('path', path, 'status', status, 'old_path', old_path, 'hunks', [], ...
               'old_lines', {{}}, 'new_lines', {{}});
end


function c = hub_edit(tc, line, old_text, new_text)
% One-line replacement in the synthetic hub.
    L = tc.TestData.hub;
    N = L;  N{line} = new_text;
    c = modified('lib/hub.m', hunk(line, {old_text}, line, {new_text}), L, N);
end


function sel = pick(tc, changes, varargin)
    opts = struct(varargin{:});
    sel = tc.TestData.S.select(changes, tc.TestData.tree, opts);
end


% ------------------------------------------------------------ hub refinement

function test_private_helper_reaches_exported_callers(tc)
% priv_helper <- pub_a <- pub_b (exported -> exported); pub_b is used by the
% L2 render, so 'L2:' prefix suites are selected; callbacks' dispatch edge
% does not pull in callbacks consumers.
    sel = pick(tc, hub_edit(tc, 21, '    y = 2 * x;', '    y = 3 * x;'));
    verifyEqual(tc, sel.suites, {'a_test', 'b_test'});
    verifyFalse(tc, sel.full);
end

function test_alias_reaches_layout_shell_consumers(tc)
% priv_c is registered as H.alias; layout (a shell) uses it, so every suite
% naming the layout is selected.
    sel = pick(tc, hub_edit(tc, 17, '    y = x;', '    y = -x;'));
    verifyEqual(tc, sel.suites, {'c_test', 'e_test'});
end

function test_main_function_edit_is_whole_file(tc)
    sel = pick(tc, hub_edit(tc, 4, '    H.pub_b = @pub_b;', '    H.pub_b = @pub_a;'));
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test', 'e_test'});
end

function test_deleted_function_selects_its_tests(tc)
% Removing a function (and its column-0 end) is whole-file; the deleted
% name's consumers are included.
    N = tc.TestData.hub;
    O = [N, {'', 'function y = old_fn(x)', '    y = x;', 'end'}];
    c = modified('lib/hub.m', hunk(23, O(23:26), 22, {}), O, N);
    sel = pick(tc, c);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test', 'e_test', 'f_test'});
end

function test_deleted_function_body_line_selects_its_tests(tc)
% Function-level path: a body edit in old_fn's last version still names it.
    N = tc.TestData.hub;
    O = [N, {'', 'function y = old_fn(x)', '    y = x;', 'end'}];
    M = O;  M{25} = '    y = 2 * x;';
    c = modified('lib/hub.m', hunk(25, O(25), 25, M(25)), O, M);
    sel = pick(tc, c);
    verifyEqual(tc, sel.suites, {'f_test'});
end

function test_code_line_with_percent_in_string_is_code(tc)
    sel = pick(tc, hub_edit(tc, 17, '    y = x;', '    y = sprintf(''%d'', x);'));
    verifyEqual(tc, sel.suites, {'c_test', 'e_test'});
end

function test_multiple_hunks_union(tc)
    L = tc.TestData.hub;  N = L;
    N{17} = '    y = -x;';  N{21} = '    y = 3 * x;';
    c = modified('lib/hub.m', [hunk(17, L(17), 17, N(17)), hunk(21, L(21), 21, N(21))], L, N);
    sel = pick(tc, c);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test', 'e_test'});
end


function [S, tree] = mini_tree(tc, hub, tests)
% Temporary tree with lib/hub.m (lines hub) and tests given as
% {name, body; ...}.
    S = tc.TestData.S;
    f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    put(f.Folder, 'lib/hub.m', hub);
    for k = 1:size(tests, 1)
        put(f.Folder, ['tests/' tests{k, 1} '.m'], ...
            {['function t = ' tests{k, 1}], tests{k, 2}, 'end'});
    end
    tree = S.load_tree(f.Folder, fullfile(f.Folder, 'tests'));
end

function test_alias_call_inside_hub_reaches_enclosing_export(tc)
% pub_a calls the changed priv through its registered alias; consumers of
% pub_a (a_test) and of the alias (b_test) are both affected, and so are
% callers further up (pub_c -> pub_a).
    L = {'function H = hub()', '    H.pub_a = @pub_a;', '    H.alias = @priv;', ...
         '    H.pub_c = @pub_c;', 'end', ...
         'function y = pub_a(x)', '    H = hub();', '    y = H.alias(x);', 'end', ...
         'function y = priv(x)', '    y = 2*x;', 'end', ...
         'function y = pub_c(x)', '    y = pub_a(x);', 'end'};
    [S, tree] = mini_tree(tc, L, {'a_test', 'H.pub_a(1);'; 'b_test', 'H.alias(1);'; ...
                                  'c_test', 'H.pub_c(1);'; 'z_test', 'x = 1;'});
    N = L;  N{11} = '    y = 3*x;';
    sel = S.select(modified('lib/hub.m', hunk(11, L(11), 11, N(11)), L, N), tree);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test'});
end

function test_indented_local_function_falls_back_to_whole_file(tc)
% An indented local function after a closed span cannot be attributed, so
% the hub is not function-refined: both exported functions' tests run.
    L = {'function H = hub()', '    H.pub_a = @pub_a;', '    H.pub_b = @pub_b;', 'end', ...
         'function y = pub_a(x)', '    y = x;', 'end', ...
         '    function y = pub_b(x)', '        y = 2*x;', '    end'};
    [S, tree] = mini_tree(tc, L, {'a_test', 'H.pub_a(1);'; 'b_test', 'H.pub_b(1);'});
    N = L;  N{9} = '        y = 3*x;';
    sel = S.select(modified('lib/hub.m', hunk(9, L(9), 9, N(9)), L, N), tree);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test'});
    [~, ok] = S.functions_in(L);
    verifyFalse(tc, ok);
end

function test_unparseable_layouts_are_not_refined(tc)
    S = tc.TestData.S;
    [~, ok] = S.functions_in({'function [a, ...', '    b] = f(x)', '    a = x; b = x;', 'end'});
    verifyFalse(tc, ok, 'continued output list');
    [~, ok] = S.functions_in({'function a = f(x)', '    a = g(x);', ...
                              '    function y = g(z)', '        y = z;', '    end'});
    verifyFalse(tc, ok, 'nested function without a closing end');
    [~, ok] = S.functions_in({'function a = f(x)', '    a = g(x);', ...
                              '    function y = g(z)', '        y = z;', '    end', 'end'});
    verifyTrue(tc, ok, 'properly closed nested function');
end

function test_removed_end_is_whole_file(tc)
    L = tc.TestData.hub;
    N = L([1:9, 11:end]);
    c = modified('lib/hub.m', hunk(10, {'end'}, 9, {}), L, N);
    sel = pick(tc, c);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test', 'e_test'});
end

function test_renames_select_old_and_new_consumers(tc)
% Config rename, test-helper rename, and a source renamed to an ignored
% extension: the old name's consumers are still selected.
    sel = pick(tc, whole('site2.json', 'R', 'site.json'));
    verifyEqual(tc, sel.suites, {'d_test'});
    sel = pick(tc, whole('tests/other_helper.m', 'R', 'tests/viewer_helper.m'));
    verifyEqual(tc, sel.suites, {'c_test'});
    sel = pick(tc, whole('lib/plain.md', 'R', 'lib/plain.m'));
    verifyEqual(tc, sel.suites, {'d_test'});
end


% ------------------------------------------------------------ comments

function test_comment_only_change_selects_nothing(tc)
    sel = pick(tc, hub_edit(tc, 2, '% Synthetic hub.', '% Synthetic hub, revised.'));
    verifyEmpty(tc, sel.suites);
    verifyEqual(tc, sel.log.rule, 'ignored');
end

function test_comment_skip_can_be_disabled(tc)
    sel = pick(tc, hub_edit(tc, 2, '% Synthetic hub.', '% Synthetic hub, revised.'), ...
               'ignore_comments', false);
    verifyNotEmpty(tc, sel.suites);
end

function test_block_comment_delimiters_are_whole_file(tc)
% Wrapping code in %{ %} changes behavior although every added line starts
% with %.
    L = tc.TestData.hub;
    N = [L(1:20), {'%{'}, L(21), {'%}'}, L(22:end)];
    c = modified('lib/hub.m', [hunk(21, {}, 21, {'%{'}), hunk(22, {}, 23, {'%}'})], L, N);
    sel = pick(tc, c);
    verifyEqual(tc, sel.suites, {'a_test', 'b_test', 'c_test', 'e_test'});
end

function test_delimiter_to_comment_is_not_comment_only(tc)
    S = tc.TestData.S;
    verifyFalse(tc, S.comment_only(hunk(5, {'%{'}, 5, {'% note'})));
    verifyFalse(tc, S.comment_only(hunk(5, {'  %}  '}, 5, {})));
    verifyTrue(tc,  S.comment_only(hunk(5, {'% a'}, 5, {'  % b', ''})));
    verifyFalse(tc, S.comment_only(hunk(5, {'% a'}, 5, {'x = 1; % b'})));
end


% ------------------------------------------------------------ files and rules

function test_shell_change_selects_its_suites(tc)
    sel = pick(tc, whole('viewer/soop_viewer_callbacks.m', 'M'));
    verifyEqual(tc, sel.suites, {'c_test'});
end

function test_render_change_routes_by_prefix(tc)
    sel = pick(tc, whole('viewer/soop_viewer_render_l2.m', 'M'));
    verifyEqual(tc, sel.suites, {'b_test'});
end

function test_untracked_source_is_whole_file(tc)
    sel = pick(tc, whole('lib/plain.m'));
    verifyEqual(tc, sel.suites, {'d_test'});
end

function test_rename_uses_old_and_new_names(tc)
    sel = pick(tc, whole('lib/plain_new.m', 'R', 'lib/plain.m'));
    verifyEqual(tc, sel.suites, {'d_test'});
end

function test_unreferenced_source_reports_no_rule(tc)
% orphan appears in cli.m only inside a string and a comment.
    sel = pick(tc, whole('lib/orphan.m', 'M'));
    verifyEmpty(tc, sel.suites);
    verifyFalse(tc, sel.full);
    verifyEqual(tc, sel.log.rule, 'no selection rule');
end

function test_used_but_untested_source_is_full(tc)
    sel = pick(tc, whole('lib/deep.m', 'M'));
    verifyTrue(tc, sel.full);
end

function test_deleted_untested_source_is_full(tc)
    sel = pick(tc, whole('lib/orphan.m', 'D'));
    verifyTrue(tc, sel.full);
end

function test_path_setup_is_full(tc)
    sel = pick(tc, whole('soop_setup_paths.m', 'M'));
    verifyTrue(tc, sel.full);
end

function test_config_file_selects_referencing_suites(tc)
    sel = pick(tc, [whole('site.json', 'M'), whole('lib/orphan.m', 'M')]);
    verifyEqual(tc, sel.suites, {'d_test'});
    sel = pick(tc, whole('site.json', 'D'));
    verifyEqual(tc, sel.suites, {'d_test'});
end

function test_unreferenced_data_file_reports_no_rule(tc)
    sel = pick(tc, whole('other.json', 'M'));
    verifyEmpty(tc, sel.suites);
    verifyEqual(tc, sel.log.rule, 'no selection rule');
end

function test_markdown_ignored(tc)
    sel = pick(tc, whole('README.md', 'M'));
    verifyEmpty(tc, sel.suites);
    verifyEqual(tc, sel.log.rule, 'ignored');
end

function test_test_files_and_helpers(tc)
    sel = pick(tc, [whole('tests/a_test.m', 'M'), whole('tests/viewer_helper.m', 'M'), ...
                    whole('tests/f_test.m', 'D')]);
    verifyEqual(tc, sel.suites, {'a_test', 'c_test'});
    sel = pick(tc, whole('tests/soop_test_select.m', 'M'));
    verifyEqual(tc, sel.suites, {'soop_test_select_test'});
end

function test_legacy_test_selection(tc)
    sel = pick(tc, whole('rfi/rfi_excise.m', 'M'));
    verifyEqual(tc, sel.legacy, {'rfi_excise_test'});
    verifyEmpty(tc, sel.suites);
    sel = pick(tc, whole('tests/rfi_excise_test.m', 'M'));
    verifyEqual(tc, sel.legacy, {'rfi_excise_test'});
    verifyEmpty(tc, sel.suites);
end


% ------------------------------------------------------------ diff parsing

function test_parse_diff_counts_and_bodies(tc)
    txt = sprintf(['diff --git a/x.m b/x.m\n--- a/x.m\n+++ b/x.m\n' ...
                   '@@ -3 +3 @@ function y = f\n-a = 1;\n+a = 2;\n' ...
                   '@@ -10,2 +9,0 @@\n-b\n-c\n' ...
                   '@@ -20,0 +18,3 @@\n+d\n+--e\n+\n\\ No newline at end of file\n']);
    H = tc.TestData.S.parse_diff(txt);
    verifyEqual(tc, [H.old_start; H.old_count; H.new_start; H.new_count], ...
                [3 10 20; 1 2 0; 3 9 18; 1 0 3]);
    verifyEqual(tc, H(1).removed, {'a = 1;'});
    verifyEqual(tc, H(2).removed, {'b', 'c'});
    verifyEqual(tc, H(3).added(1:2), {'d', '--e'});
    verifyEmpty(tc, H(3).added{3});
end

function test_functions_in_spans_and_nested(tc)
    F = tc.TestData.S.functions_in({'function a()', '    function b()', '    end', ...
        'end', 'function [x, y] = c(z, ...', '    w)', 'end'});
    verifyEqual(tc, {F.name}, {'a', 'c'});
    verifyEqual(tc, [F.first; F.last], [1 5; 4 7]);
end


% ------------------------------------------------------------ real tree

function test_real_tree_oracles(tc)
% Known indirect paths in the Processing tree: tod_daily_idx is used only via
% tod_run_idx in the L2 render; cfgdef is used while the layout is built.
    S = tc.TestData.S;
    proc = fileparts(fileparts(mfilename('fullpath')));
    tree = S.load_tree(proc, fullfile(proc, 'tests'));
    util = 'viewer/soop_viewer_util.m';
    L = regexp(fileread(fullfile(proc, util)), '\r?\n', 'split');
    F = S.functions_in(L);

    k = find(strcmp({F.name}, 'tod_daily_idx'));
    sel = S.select(modified(util, hunk(F(k).first+1, {'x = 1;'}, F(k).first+1, {'x = 2;'}), L, L), tree);
    verifyFalse(tc, sel.full);
    verifyTrue(tc, all(ismember({'viewer_tod_filter_test', 'viewer_runmedian_test', ...
        'viewer_unwrap_test'}, sel.suites)));

    k = find(strcmp({F.name}, 'cfgdef'));
    sel = S.select(modified(util, hunk(F(k).first+1, {'x = 1;'}, F(k).first+1, {'x = 2;'}), L, L), tree);
    verifyTrue(tc, all(ismember({'viewer_powratio_test', 'viewer_snowtemp_test', ...
        'viewer_wrscatter_test'}, sel.suites)));

    sel = S.select(whole('site_config.json', 'M'), tree);
    verifyTrue(tc, all(ismember({'gating_test', 'viewer_swe_phaseline_test'}, sel.suites)));
end


% ------------------------------------------------------------ runner + git

function repo = make_repo(tc)
% Temporary git repo (path with a space) with a passing suite, a failing
% suite and a function-style test.
    git_ok = system('git --version') == 0;
    tc.assumeTrue(git_ok, 'git not available');
    f = tc.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
    repo = fullfile(f.Folder, 'repo dir');
    put(repo, 'soop_setup_paths.m', {'function soop_setup_paths()', ...
        '    root = fileparts(mfilename(''fullpath''));', ...
        '    addpath(fullfile(root, ''lib''), fullfile(root, ''rfi''));', 'end'});
    put(repo, 'lib/good.m', {'function y = good(x)', '    y = x;', 'end'});
    put(repo, 'lib/bad.m', {'function y = bad(x)', '    y = x;', 'end'});
    put(repo, 'rfi/rfi_excise.m', {'function y = rfi_excise(x)', '    y = x;', 'end'});
    put(repo, 'tests/pass_test.m', {'function tests = pass_test', ...
        '    tests = functiontests(localfunctions);', 'end', ...
        'function test_good(tc)', '    verifyEqual(tc, good(1), 1);', 'end'});
    put(repo, 'tests/fail_test.m', {'function tests = fail_test', ...
        '    tests = functiontests(localfunctions);', 'end', ...
        'function test_bad(tc)', '    verifyEqual(tc, bad(1), 2);', 'end'});
    put(repo, 'tests/rfi_excise_test.m', {'function ok = rfi_excise_test()', ...
        '    ok = ~isfile(fullfile(fileparts(mfilename(''fullpath'')), ''..'', ''legacy_fail.flag''));', ...
        'end'});
    git(repo, 'init -q');
    git(repo, 'add -A');
    git(repo, '-c user.name=t -c user.email=t@example.invalid commit -q -m init');
    old = path;
    tc.addTeardown(@() path(old));
    tc.addTeardown(@() clear_temp_functions());
end


function clear_temp_functions()
    clear good bad rfi_excise rfi_excise_test pass_test fail_test
end


function out = git(repo, args)
    [st, out] = system(sprintf('git -C "%s" %s', repo, args));
    assert(st == 0, 'git %s failed: %s', args, out);
end


function out = runq(tc, repo, varargin)
    [~, out] = evalc_run(repo, varargin{:});
    tc.TestData.last = out;
end


function [txt, out] = evalc_run(repo, varargin) %#ok<INUSD,STOUT> repo, varargin and out live inside evalc
    txt = evalc('out = run_soop_tests(varargin{:}, ''Root'', repo, ''Verbose'', false);');
end


function test_runner_clean_tree_runs_nothing(tc)
    repo = make_repo(tc);
    out = runq(tc, repo, 'changed');
    verifyEmpty(tc, out.suites);
    verifyEmpty(tc, out.results);
    verifyTrue(tc, out.passed);
end

function test_runner_unstaged_staged_and_untracked(tc)
    repo = make_repo(tc);
    put(repo, 'lib/good.m', {'function y = good(x)', '    y = 1 * x;', 'end'});
    out = runq(tc, repo, 'changed');
    verifyEqual(tc, out.suites, {'pass_test'});
    verifyNumElements(tc, out.results, 1);
    verifyTrue(tc, out.passed);

    git(repo, 'add -A');                         % staged only
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'pass_test'});
    verifyEmpty(tc, out.results);

    git(repo, '-c user.name=t -c user.email=t@example.invalid commit -q -m s');
    put(repo, 'tests/new_test.m', {'function tests = new_test', ...
        '    tests = functiontests(localfunctions);', 'end', ...
        'function test_x(tc)', '    verifyTrue(tc, true);', 'end'});
    out = runq(tc, repo, 'changed');             % untracked test file
    verifyEqual(tc, out.suites, {'new_test'});
end

function test_runner_failure_errors_and_dryrun_is_inert(tc)
    repo = make_repo(tc);
    put(repo, 'lib/bad.m', {'function y = bad(x)', '    y = 1 * x;', 'end'});
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'fail_test'});
    verifyEmpty(tc, out.results);
    verifyError(tc, @() evalc_run(repo, 'changed'), 'run_soop_tests:failed');
end

function test_runner_legacy_contract(tc)
    repo = make_repo(tc);
    put(repo, 'rfi/rfi_excise.m', {'function y = rfi_excise(x)', '    y = 1 * x;', 'end'});
    out = runq(tc, repo, 'changed');             % legacy-only selection passes
    verifyEmpty(tc, out.suites);
    verifyEqual(tc, out.legacy, {'rfi_excise_test'});
    verifyTrue(tc, out.legacy_results.passed);

    put(repo, 'legacy_fail.flag', {'x'});        % returns false
    verifyError(tc, @() evalc_run(repo, 'changed'), 'run_soop_tests:failed');

    out = runq(tc, repo, {'pass_test'});         % named mode
    verifyEqual(tc, out.suites, {'pass_test'});
    verifyError(tc, @() evalc_run(repo, 'full'), 'run_soop_tests:failed');
end

function test_runner_rename_delete_and_errors(tc)
    repo = make_repo(tc);
    git(repo, 'mv lib/good.m lib/good2.m');
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'pass_test'});
    git(repo, 'mv lib/good2.m lib/good.m');

    delete(fullfile(repo, 'lib', 'bad.m'));
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'fail_test'});

    verifyError(tc, @() evalc_run(repo, 'changed', 'Base', 'no-such-rev'), ...
                'run_soop_tests:badBase');
    verifyError(tc, @() evalc_run(repo, 'changed', 'Base', 'HEAD; rm'), ...
                'run_soop_tests:badBase');
    verifyError(tc, @() evalc_run(repo, {'nope_test'}), 'run_soop_tests:unknownSuite');
end

function test_runner_unusual_paths_and_renames(tc)
% Paths with spaces and non-ASCII characters (which git otherwise quotes and
% escapes) reach the selector verbatim; a renamed source selects the old
% name's consumers.
    repo = make_repo(tc);
    odd = ['odd n' char(228) 'me x.json'];
    put(repo, ['lib/' odd], {'{}'});
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.selection.log(1).path, ['lib/' odd]);
    delete(fullfile(repo, 'lib', odd));

    git(repo, 'mv lib/good.m "lib/good two.m"');
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'pass_test'});
    verifyTrue(tc, any(strcmp({out.selection.log.path}, 'lib/good two.m')));
end

function test_runner_independent_of_cwd(tc)
    repo = make_repo(tc);
    put(repo, 'lib/good.m', {'function y = good(x)', '    y = 1 * x;', 'end'});
    here = pwd;
    tc.addTeardown(@() cd(here));
    cd(tempdir);
    out = runq(tc, repo, 'changed', 'DryRun', true);
    verifyEqual(tc, out.suites, {'pass_test'});
end

function test_runner_unmerged_status_errors(tc)
    repo = make_repo(tc);
    g = @(a) git(repo, ['-c user.name=t -c user.email=t@example.invalid ' a]);
    g('checkout -q -b side');
    put(repo, 'lib/good.m', {'function y = good(x)', '    y = 2 * x;', 'end'});
    g('commit -q -am side');
    g('checkout -q -');
    put(repo, 'lib/good.m', {'function y = good(x)', '    y = 3 * x;', 'end'});
    g('commit -q -am main');
    [~, ~] = system(sprintf('git -C "%s" -c user.name=t -c user.email=t@example.invalid merge -q side', repo));   % conflicts by design
    verifyError(tc, @() evalc_run(repo, 'changed', 'DryRun', true), 'run_soop_tests:gitStatus');
end
