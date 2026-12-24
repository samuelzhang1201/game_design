import importlib.util
import json
import os
import re
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest

SPEC = importlib.util.spec_from_file_location('selector', Path(__file__).with_name('select_gut_tests.py'))
selector = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(selector)


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.catalog = selector.catalog()

    def select(self, *paths, include=()):
        return selector.select(paths, self.catalog, include)

    def test_docs_and_harness_need_no_godot(self):
        self.assertEqual(self.select('README.md', '.github/pull_request_template.md', '.github/CODEOWNERS')['files'], [])

    def test_repository_plumbing_needs_no_godot(self):
        self.assertEqual(self.select('.gitignore', '.superpowers/session-handovers/a.json')['files'], [])
        self.assertEqual(self.select('.claude/settings.json', '.claude/hooks/session-start.sh')['files'], [])
        self.assertEqual(self.select('.github/workflows/a_new_one.yml', 'docs/art_team/a.png', '.editorconfig')['files'], [])
        self.assertNotEqual(self.select('.gitignore', 'data/economy/balance.csv')['files'], [])

    def test_runtime_prose_and_data_are_functional(self):
        for path in ['game_story/RANDOM_EVENTS.md', 'game_story/zh/RANDOM_EVENTS.md', 'game_story/opening.md', 'data/economy/balance.csv']:
            with self.subTest(path=path):
                result = self.select(path)
                self.assertIn('kernel-core', result['categories'])
                self.assertNotIn('simulation', result['categories'])

    def test_map_art_and_ui_route_to_consumers(self):
        self.assertIn('map3d', self.select('assets/3D/units/knight/knight.glb')['categories'])
        self.assertIn('ui', self.select('scripts/ui/top_bar.gd')['categories'])
        self.assertIn('kernel-military', self.select('scripts/kernel/army_conduct.gd')['categories'])
        self.assertEqual(self.select('export_presets.cfg')['categories'], [selector.category_of('tests/kernel/test_export_files.gd')])

    def test_every_route_leads_from_files_that_exist(self):
        tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=selector.ROOT, text=True).split('\0')
        for route in selector.MANIFEST['routes']:
            for pattern in route['patterns']:
                self.assertTrue(any(selector.matches(path, [pattern]) for path in tracked), pattern)

    def test_unknown_runtime_and_shared_fixtures_are_conservative(self):
        for path in ['new_runtime/file.bin', 'scripts/new_mode.gd', 'project.godot']:
            self.assertEqual(set(self.select(path)['categories']), set(selector.functional_categories()))
        self.assertEqual(set(self.select('tests/fixtures/test_env')['categories']), {'kernel-core', 'ui'})
        self.assertEqual(set(self.select('tests/fixtures/unknown_fixture')['categories']),
                         set(selector.functional_categories()))

    def test_expensive_files_require_explicit_opt_in_even_when_changed(self):
        path = self.catalog['simulation'][0]
        self.assertEqual(self.select(path)['categories'], ['source-scan'])
        self.assertIn('simulation', self.select(path, include=['simulation'])['categories'])
        self.assertNotIn('tests/kernel/test_determinism.gd', self.select('scripts/kernel/tick_engine.gd')['files'])

    def test_a_change_to_the_rules_plays_the_campaign_scenarios(self):
        for path in ['scripts/kernel/battle_pairs.gd', 'scripts/kernel/house_levies.gd', 'data/battle/balance.csv']:
            self.assertIn('gameplay', self.select(path)['categories'], path)
        for path in ['scripts/ui/top_bar.gd', 'scripts/map3d/map3d_view.gd']:
            self.assertNotIn('gameplay', self.select(path)['categories'], path)

    def test_a_change_that_runs_every_category_fits_the_jobs_that_run_at_once(self):
        self.assertLessEqual(len(self.select('scripts/kernel/tick_engine.gd')['matrix']['include']) + 1, 20)  # and tool-tests

    def test_campaign_scenarios_are_classified_by_content_not_kernel_folder(self):
        for name in ['army_clearance', 'raid', 'siege', 'invasion_end_to_end', 'sighting_invasion']:
            self.assertIn(f'tests/kernel/test_{name}.gd', self.catalog['gameplay'])

    def test_year_long_garrison_campaign_requires_simulation_opt_in(self):
        path = 'tests/kernel/test_supply_garrisons.gd'
        self.assertIn(path, self.catalog['simulation'])
        self.assertNotIn(path, self.select('scripts/kernel/supply_system.gd')['files'])
        self.assertIn(path, self.select('README.md', include=['simulation'])['files'])

    def test_model_runtime_still_selects_kernel_and_ui_consumers(self):
        self.assertEqual(set(self.select('scripts/llm/openai_client.gd')['categories']), {'kernel-core', 'ui', 'source-scan'})

    def test_conduct_unit_neighbors_survive_extraction(self):
        self.assertIn('tests/kernel/test_army_conduct_day.gd', self.catalog['kernel-military'])
        self.assertIn('tests/simulation/test_conduct_replay.gd', self.catalog['simulation'])
        unit = Path('tests/kernel/test_army_conduct_day.gd').read_text()
        self.assertNotIn('func test_twenty_four_months_twice_identical', unit)
        self.assertEqual(unit.count('\nfunc test_'), 12)

    def test_deleted_test_still_selects_surviving_category(self):
        chosen = self.select('tests/kernel/test_army_deleted.gd')
        self.assertIn('tests/kernel/test_army_conduct_day.gd', chosen['files'])
        self.assertNotIn('tests/kernel/test_army_deleted.gd', chosen['files'])

    def test_new_test_subsystem_fails_conservatively(self):
        self.assertEqual(set(self.select('tests/new_mode/test_unknown.gd')['categories']), set(selector.functional_categories()))

    def test_git_diff_includes_deleted_and_both_sides_of_renames(self):
        with tempfile.TemporaryDirectory() as tmp:
            def git(*args):
                return subprocess.check_output(['git', '-C', tmp, *args])
            git('init', '-q')
            git('config', 'user.email', 'test@example.com')
            git('config', 'user.name', 'test')
            old = Path(tmp, 'scripts/kernel/old.gd')
            old.parent.mkdir(parents=True)
            old.write_text('same content\n' * 20)
            Path(tmp, 'data.csv').write_text('x\n')
            git('add', '.')
            git('commit', '-qm', 'base')
            base = git('rev-parse', 'HEAD').decode().strip()
            target = Path(tmp, 'scripts/ui/renamed.gd')
            target.parent.mkdir(parents=True)
            old.rename(target)
            Path(tmp, 'data.csv').unlink()
            git('add', '-A')
            git('commit', '-qm', 'rename and delete')
            self.assertEqual(set(selector.changed_paths(base, tmp)), {'scripts/kernel/old.gd', 'scripts/ui/renamed.gd', 'data.csv'})

    def test_tool_python_runs_no_gut_unless_a_route_owns_it(self):
        for path in ['tools/units3d/helpers/cloth_mask.py', 'tools/units3d/infantry_arp/test_tunic_mask.py',
                     'tools/imagegen/commander_portrait_pipeline.py', 'tools/data_index.py']:
            self.assertEqual(self.select(path)['categories'], [], path)
        self.assertEqual(set(self.select('tools/map3d/bake_houses.py')['categories']), {'kernel-economy', 'map3d', 'ui'})
        self.assertEqual(set(self.select('tools/units3d/helpers/measure_unit_bodies.gd')['categories']),
                         set(selector.functional_categories()))

    def test_harness_changes_need_only_the_dedicated_self_checks(self):
        for path in ['run_tests.sh', 'tools/select_gut_tests.py', 'tests/categories.json', '.github/workflows/tests.yml']:
            self.assertEqual(self.select(path)['categories'], [])

    def test_deleted_tests_select_their_affected_categories_and_mixed_changes_union(self):
        self.assertEqual(set(self.select('tests/ui/test_deleted.gd')['categories']), {'ui', 'source-scan'})
        self.assertEqual(set(self.select('tests/ui/test_deleted.gd', 'tests/ledger3d/test_deleted.gd')['categories']),
                         {'ui', 'ledger3d', 'source-scan'})

    def test_any_code_change_runs_the_tests_that_read_source(self):
        scans = {'tests/test_layers.gd', 'tests/kernel/test_message_guard.gd', 'tests/kernel/test_static_state.gd',
                 'tests/ui/test_words.gd', 'tests/map3d/test_map3d_structure.gd'}
        for path in ['scripts/ui/top_bar.gd', 'scripts/map3d/sward.gdshader', 'scripts/llm/openai_client.gd']:
            chosen = self.select(path)
            self.assertTrue(any('--category source-scan' in job['scope'] for job in chosen['matrix']['include']), path)
            self.assertLessEqual(scans, set(chosen['files']), path)
        # Every functional category holds them already, and a picture is no source.
        self.assertNotIn('source-scan', self.select('scripts/kernel/tick_engine.gd')['categories'])
        self.assertNotIn('source-scan', self.select('assets/3D/units/knight/knight.glb')['categories'])
        job = json.loads(subprocess.check_output(
            ['python3', 'tools/select_gut_tests.py', '--category', 'source-scan']))
        self.assertEqual(job['files'], selector.source_scans(self.catalog))

    def test_no_test_reads_source_but_through_source_code(self):
        # What it reads with the comments in, a change to comments could break unseen: CI runs no GUT for one.
        raw = re.compile(r'get_file_as_string\([^\n]*\.(?:gd|gdshader|gdshaderinc|glsl)"|\.source_code\b')
        walks, reads = 'ends_with(".gd")', re.compile(r'get_file_as_string\((?!"res://|EN\))')
        found = []
        for path in sorted(Path('tests').rglob('*.gd')):
            text = path.read_text(encoding='utf-8')
            if path.name not in ('source_code.gd', 'test_source_code.gd') \
                    and (raw.search(text) or walks in text and reads.search(text)):
                found.append(str(path))
        self.assertEqual(found, [], 'read it with SourceCode.of (tests/source_code.gd)')

    def test_a_file_changed_in_its_comments_alone_selects_nothing(self):
        def imported(paths, copies, mode):  # an .import file: all but its importer and settings is Godot's own bookkeeping
            return f'[remap]\n\nimporter="texture"\n{paths}\nmetadata={{\n"imported_formats": {copies}\n}}\n\n[deps]\n\ndest_files={copies}\n\n[params]\n\ncompress/mode={mode}\n'
        cases = [  # path, before, after, comments only?
            ('a.gd', 'var a := 1\n', '## What a is.\n\nvar a := 1  # one\n', True),
            ('a.gd', 'var a := 1  # one\n', 'var a := 2  # one\n', False),
            ('a.gd', 'if a:\n\tb()\n', 'if a:\n\tpass\nb()\n', False),
            ('a.gd', 'var a := "#1"\n', 'var a := "#2"\n', False),
            ('a.gd', "var a := '\\'#1'\n", "var a := '\\'#2'\n", False),
            ('a.gd', 'const S := """\n// one\n"""\n', 'const S := """\n// two\n"""\n', False),
            ('a.gd', 'const S := """\n# one\n"""\n', 'const S := """\n# two\n"""\n', False),
            ('a.gd', 'const S := """\na\n"""\n', 'const S := """\na\n\n"""\n', False),
            ('a.gd', "# it's\nvar a := 1\n", '# it is\nvar a := 1\n', True),
            ('a.gdshader', 'float a; // one\n', '/* two\nlines */\nfloat a;\n', True),
            ('a.gdshader', '#include "res://a.gdshaderinc"\n', '#include "res://b.gdshaderinc"\n', False),
            ('a.glsl', '#[compute]\nint a; // one\n', '#[compute]\nint a;\n', True),
            ('a.gdshader', '#define A\n', '#define B\n', False),
            ('a.py', '"""One."""\na = 1\n', '"""Two."""\na = 1  # one\n', True),
            ('a.py', 'a = "one"\n', 'a = "two"\n', False),
            ('a.py', 'a = 1\n', 'a = (\n', False),
            ('a.sh', '#!/bin/sh\n# one\nls\n', '#!/bin/sh\n# two\nls\n', True),
            ('a.sh', '#!/bin/sh\nls\n', '#!/bin/bash\nls\n', False),
            ('a.csv', '# one\na\n', '# two\na\n', False),
            ('a.import', *map(imported, ['path.bptc="b"', 'path.bptc="b"\npath.etc2="e"'], ['["b"]', '["b", "e"]'], ['2', '2']), True),
            ('a.import', *map(imported, ['path="b"'] * 2, ['["b"]'] * 2, ['2', '0']), False),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            def git(*args):
                return subprocess.check_output(['git', '-C', tmp, *args])
            git('init', '-q')
            git('config', 'user.email', 'test@example.com')
            git('config', 'user.name', 'test')
            for path, before, after, comments_only in cases:
                with self.subTest(path=path, before=before, after=after):
                    Path(tmp, path).write_text(before)
                    git('add', '.')
                    git('commit', '-qm', 'before', '--allow-empty')
                    Path(tmp, path).write_text(after)
                    self.assertEqual(selector.gut_relevant_paths('HEAD', tmp), [] if comments_only else [path])
            git('add', '.')
            git('commit', '-qm', 'before')
            # each file is judged on its own; a new file and a deleted one are code
            Path(tmp, 'a.sh').write_text('#!/bin/bash\n# three\nls\n')
            Path(tmp, 'a.gd').write_text('var a := 3\n')
            Path(tmp, 'a.py').unlink()
            Path(tmp, 'new.gd').write_text('# only a comment\n')
            git('add', '-N', 'new.gd')
            self.assertEqual(selector.gut_relevant_paths('HEAD', tmp), ['a.gd', 'a.py', 'new.gd'])

    def test_only_explicit_request_lines_opt_in(self):
        self.assertEqual(selector.requested_categories('Please discuss simulation and gameplay.'), [])
        self.assertEqual(selector.requested_categories('Reason\nGUT_INCLUDE: simulation, gameplay\n'), ['simulation', 'gameplay'])
        with self.assertRaises(ValueError):
            selector.requested_categories('GUT_INCLUDE: typo')
        chosen = self.select('README.md', include=selector.requested_categories('GUT_INCLUDE: simulation'))
        self.assertIn('simulation', chosen['categories'])

    def test_cli_rejects_unknown_categories_and_missing_tests(self):
        for args in [['--category', 'typo'], ['--test', 'tests/kernel/test_deleted.gd']]:
            result = subprocess.run(['python3', 'tools/select_gut_tests.py', *args], capture_output=True)
            self.assertNotEqual(result.returncode, 0)

    def test_cli_writes_ci_outputs_and_honors_explicit_request(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp, 'outputs')
            command = ['python3', 'tools/select_gut_tests.py', '--functional', '--github-output', str(output)]
            chosen = json.loads(subprocess.check_output(command))
            lines = output.read_text().splitlines()
            self.assertEqual(lines[0], 'run-gut=true')
            self.assertEqual(json.loads(lines[1].removeprefix('matrix=')), chosen['matrix'])
            self.assertNotIn('simulation', chosen['categories'])
            requested = json.loads(subprocess.check_output(command + ['--request-text', 'GUT_INCLUDE: simulation']))
            self.assertIn('simulation', requested['categories'])

    def test_ci_machines_run_whole_categories_and_are_called_by_them(self):
        def files_of(*args):
            return json.loads(subprocess.check_output(['python3', 'tools/select_gut_tests.py', *args]))['files']
        chosen = self.select('scripts/kernel/army_system.gd')
        jobs = chosen['matrix']['include']
        self.assertEqual(sorted(name for job in jobs for name in job['name'].split(', ')), chosen['categories'])
        self.assertNotIn('simulation', chosen['categories'])
        run = []
        for job in jobs:
            names = job['name'].split(', ')
            files = files_of(*job['scope'].split())
            self.assertEqual(files, sorted(path for name in names for path in self.catalog[name]))
            run.extend(files)
        self.assertEqual(sorted(run), chosen['files'])
        # the Godots of one machine
        scope = jobs[0]['scope'].split()
        godots = [path for part in range(1, 5) for path in files_of(*scope, '--part', f'{part}/4')]
        self.assertEqual(sorted(godots), files_of(*scope))

    def test_small_categories_share_a_machine(self):
        self.assertEqual([job['name'] for job in selector.result(['war_room', 'ledger3d'], self.catalog)['matrix']['include']],
                         ['ledger3d, war_room'])
        original = selector.MACHINE_SECONDS
        selector.MACHINE_SECONDS = 0.001
        try:
            self.assertEqual(len(selector.result(['war_room', 'ledger3d'], self.catalog)['matrix']['include']), 2)
        finally:
            selector.MACHINE_SECONDS = original
        self.assertEqual(selector.result([], self.catalog)['matrix']['include'], [])

    def test_batches_pack_the_longest_suites_first_into_the_lightest_batch(self):
        times = {'a': 50, 'b': 40, 'c': 30, 'd': 20, 'e': 10}
        original = selector.SUITE_TIMES
        selector.SUITE_TIMES = {'default_seconds': 25, 'suites': times}
        try:
            # a→1, b→2, c→2 (40 < 50), d→1 (50 < 70), e→1 (a tie in time and count: the lower index)
            self.assertEqual(selector.batches(['e', 'd', 'c', 'b', 'a'], 2), [['a', 'd', 'e'], ['b', 'c']])
            # an unmeasured suite counts as default_seconds
            self.assertEqual(selector.batches(['a', 'new', 'b'], 2), [['a'], ['b', 'new']])
            # never an empty batch while scripts remain, even at zero seconds
            selector.SUITE_TIMES = {'default_seconds': 0, 'suites': {}}
            self.assertEqual(selector.batches(['x', 'y', 'z'], 3), [['x'], ['y'], ['z']])
        finally:
            selector.SUITE_TIMES = original

    def test_suite_times_name_only_suites_that_exist(self):
        times = json.loads(Path('tests/suite_times.json').read_text())
        self.assertGreater(times['default_seconds'], 0)
        known = {p for group in self.catalog.values() for p in group}
        self.assertEqual(sorted(set(times['suites']) - known), [])

    def test_suite_times_reads_junit_and_ci_logs(self):
        spec = importlib.util.spec_from_file_location('suite_times', Path(__file__).with_name('suite_times.py'))
        tool = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(tool)
        log = ('GUT ui batch 1\tRun\t2026-12-11T12:00:00Z suite_time 12.5 tests/ui/test_words.gd\n'
               'suite_time 3.0 tests/test_layers.gd\nsuite_time nonsense\n')
        self.assertEqual(tool.log_times(log), {'tests/ui/test_words.gd': 12.5, 'tests/test_layers.gd': 3.0})
        # a run counts for the suites it ran, the last five runs of each; what was never recorded keeps its time
        data = {'default_seconds': 10, 'suites': {'a': 99.0, 'b': 4.0, 'gone': 1.0}}
        for time in [70.0, 10.0, 20.0, 30.0, 40.0, 50.0]:
            data = tool.record(data, {'a': time, 'not_on_main': 5.0}, exists=lambda path: path in ('a', 'b'))
        self.assertEqual(data, {'default_seconds': 10, 'suites': {'a': 30.0, 'b': 4.0}, 'history': {'a': [10.0, 20.0, 30.0, 40.0, 50.0]}})
        def artifact(day, branch='main', repository=1, expired=False):
            return {'created_at': day, 'expired': expired, 'workflow_run': {'head_branch': branch, 'head_repository_id': repository, 'repository_id': 1}}
        mine = artifact('2026-12-24')
        self.assertIs(tool.newest([artifact('2026-12-23'), mine, artifact('2026-12-25', repository=2),
                                   artifact('2026-12-25', branch='x'), artifact('2026-12-25', expired=True)]), mine)
        self.assertIsNone(tool.newest([]))
        with tempfile.TemporaryDirectory() as tmp:
            junit = Path(tmp, 'r.xml')
            junit.write_text('<testsuites><testsuite name="tests/ui/test_words.gd" time="4.25">'
                             '<testcase name="t" time="4.25"/></testsuite></testsuites>')
            self.assertEqual(tool.junit_times(junit), {'tests/ui/test_words.gd': 4.25})
            printed = subprocess.check_output(['python3', 'tools/suite_times.py', '--print', str(junit)], text=True)
            self.assertEqual(tool.log_times(printed), {'tests/ui/test_words.gd': 4.2})

    def test_real_runner_part_offline_and_failure_propagation(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake = Path(tmp, 'godot')
            fake.write_text("#!/usr/bin/env python3\nimport os, sys\nassert os.environ['CC_FORCE_OFFLINE'] == '1'\nif '--import' in sys.argv: sys.exit(0)\nif 'tools/parse_all.gd' in sys.argv: print('parse_all: 1 scripts compile'); sys.exit(0)\nfiles = next(arg for arg in sys.argv if arg.startswith('-gtest=')).split('=', 1)[1].split(',')\nassert files\nprint('Scripts', len(files))\nsys.exit(int(os.environ['FAKE_EXIT']))\n")
            fake.chmod(0o755)
            for part, code in [('1/3', 0), ('3/3', 0), ('3/3', 3)]:
                result = subprocess.run(['./run_tests.sh', '--category', 'kernel-military',
                                         '--part', part], capture_output=True, text=True,
                    env={**os.environ, 'GODOT': str(fake), 'FAKE_EXIT': str(code)})
                self.assertEqual(result.returncode, code, result.stdout + result.stderr)

    def test_workflow_aggregate_rejects_every_non_successful_matrix(self):
        workflow = Path('.github/workflows/tests.yml').read_text()
        self.assertIn('./run_tests.sh ${{ matrix.scope }}\n', workflow)
        self.assertIn('fail-fast: false', workflow)
        self.assertIn('TEST_TIMEOUT_SECONDS: 2100', workflow)
        aggregate = textwrap.dedent(workflow.split('  gut-tests:', 1)[1].split('        run: |', 1)[1]
                                    .split('\n      - name:', 1)[0])
        for run_gut, selected, expected in [('true', 'success', 0), ('false', 'skipped', 0),
                *[('true', state, 1) for state in ['failure', 'cancelled', 'skipped', '', 'timed_out']],
                ('false', 'success', 1)]:
            result = subprocess.run(['bash', '-e', '-c', aggregate], env={**os.environ,
                'HARNESS_RESULT': 'success', 'RUN_GUT': run_gut, 'SELECTED_RESULT': selected,
                'TOOL_TESTS': 'false', 'TOOL_RESULT': 'skipped'})
            self.assertEqual(result.returncode, expected)
        for chosen, tools, expected in [('true', 'success', 0), ('false', 'skipped', 0), ('', 'skipped', 1),
                *[('true', state, 1) for state in ['failure', 'cancelled', 'skipped', '']], ('false', 'failure', 1)]:
            result = subprocess.run(['bash', '-e', '-c', aggregate], env={**os.environ,
                'HARNESS_RESULT': 'success', 'RUN_GUT': 'false', 'SELECTED_RESULT': 'skipped',
                'TOOL_TESTS': chosen, 'TOOL_RESULT': tools})
            self.assertEqual(result.returncode, expected, (chosen, tools))

    def test_the_tools_tests_run_only_for_what_they_read(self):
        for path in ['tools/map3d/bake_trees.py', 'data/maps/beria/geography/routes.csv', 'data/screens/map3d/map3d_trees.csv',
                     'assets/3D/terrain/beria/bake/houses.csv', 'tools/units3d/archer_arp/march_transplant.py']:
            self.assertTrue(selector.tool_tests_needed([path]), path)
        self.assertFalse(selector.tool_tests_needed([]))
        self.assertFalse(selector.tool_tests_needed(['scripts/ui/top_bar.gd', 'scripts/kernel/tick_engine.gd',
                                                     'data/council/balance.csv', 'tools/daily_report.py', 'README.md']))

    def test_every_python_test_runs_in_one_of_the_two_jobs(self):
        workflow = Path('.github/workflows/tests.yml').read_text()
        tracked = subprocess.check_output(['git', 'ls-files', '*test_*.py'], text=True).split()
        for path in tracked:
            if not Path(path).name.startswith('test_'):
                continue
            by_folder = re.fullmatch(r'(tools|assets)/.+/test_[^/]+\.py', path)
            self.assertTrue(by_folder or path in workflow, f'{path} runs in no job of tests.yml')
            if by_folder:
                self.assertTrue(selector.tool_tests_needed([path]), f'{path}: tests/categories.json, tool_tests')

    def test_scheduled_run_selects_every_category_without_a_base(self):
        workflow = Path('.github/workflows/tests.yml').read_text()
        self.assertRegex(workflow, r"(?m)^  schedule:\n    - cron: '[^']+'$")
        selection = textwrap.dedent(workflow.split('id: scope', 1)[1].split('        run: |\n', 1)[1]
                                    .split('      - name:', 1)[0])
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / 'output'
            result = subprocess.run(['bash', '-e', '-c', selection], capture_output=True, text=True, env={
                **os.environ, 'EVENT_NAME': 'schedule', 'BASE_SHA': '', 'PR_BODY': '', 'MANUAL_INCLUDE': '',
                'GITHUB_OUTPUT': str(output)})
            self.assertEqual(result.returncode, 0, result.stderr)
            lines = output.read_text()
        self.assertIn('run-gut=true', lines)
        self.assertIn('tool-tests=true', lines)
        matrix = json.loads(lines.split('matrix=', 1)[1].splitlines()[0])
        self.assertEqual({name for entry in matrix['include'] for name in entry['name'].split(', ')},
                         set(json.loads(Path('tests/categories.json').read_text())['categories']))

    def test_a_part_is_one_of_n_that_all_have_scripts(self):
        for part in ['0/2', '3/2', '-1/2', '1', 'one/2', '1/2000']:
            with self.subTest(part=part):
                result = subprocess.run(['python3', 'tools/select_gut_tests.py', '--category', 'kernel-military',
                                         f'--part={part}'], capture_output=True)
                self.assertNotEqual(result.returncode, 0)

    def test_every_test_is_classified_exactly_once(self):
        files = [p for group in self.catalog.values() for p in group]
        self.assertEqual(len(files), len(set(files)))
        self.assertEqual(set(files), {str(p) for p in Path('tests').rglob('test_*.gd')})


if __name__ == '__main__':
    unittest.main()
