"""Exercise the real shell runner's gates without importing the art tree."""
import os
import shutil
from pathlib import Path
import subprocess
import tempfile
import unittest


class RunnerTests(unittest.TestCase):
    def run_runner(self, mode='success', args=None, empty_catalog=False, processes=1):
        with tempfile.TemporaryDirectory() as tmp:
            fake = Path(tmp, 'godot')
            fake.write_text('''#!/usr/bin/env python3
import os, sys, time
assert os.environ['CC_FORCE_OFFLINE'] == '1'
mode = os.environ['FAKE_MODE']
if '--import' in sys.argv:
    sys.exit(7 if mode == 'import-failure' else 0)
if 'tools/parse_all.gd' in sys.argv:
    print('FATAL: 1 of 2 scripts do not compile:' if mode == 'parse' else 'parse_all: 2 scripts compile')
    sys.exit(1 if mode == 'parse' else 0)
assert any(a.startswith('-gtest=res://tests/') for a in sys.argv)
if mode == 'timeout': time.sleep(10)
files = next(a for a in sys.argv if a.startswith('-gtest=')).split('=', 1)[1].split(',')
if mode == 'one-part-fails': mode = 'failure' if 'res://tests/kernel/test_calendar.gd' in files else 'success'
print('Scripts', 0 if mode == 'count' else len(files))
if mode == 'ignored': print('Ignoring script broken.gd')
if mode == 'runtime': print('SCRIPT ERROR: bad call\\n    at: run (res://scripts/broken.gd:1)')
if mode == 'errors': print('Errors 1')
sys.exit(3 if mode == 'failure' else 0)
''')
            fake.chmod(0o755)
            runner_root = Path.cwd()
            if empty_catalog:
                runner_root = Path(tmp)
                for name in ['run_tests.sh', 'tools/select_gut_tests.py', 'tests/categories.json',
                             'tests/suite_times.json']:
                    target = runner_root / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(name, target)
            return subprocess.run(['./run_tests.sh', *(args or ['--test', 'tests/kernel/test_calendar.gd'])],
                env={**os.environ, 'GODOT': str(fake), 'FAKE_MODE': mode, 'TEST_PROCESSES': str(processes),
                     'TEST_TIMEOUT_SECONDS': '1' if mode == 'timeout' else '10'},
                cwd=runner_root, text=True, capture_output=True)

    def test_success_and_explicit_script_count(self):
        self.assertEqual(self.run_runner().returncode, 0)

    def test_no_selection_starts_no_godot(self):
        result = self.run_runner('import-failure', ['--category', 'kernel-core'], empty_catalog=True)
        self.assertEqual(result.returncode, 0)
        self.assertIn('Godot not started', result.stdout)

    def test_existing_failure_gates_survive_selection(self):
        for mode, message in [('ignored', 'GUT ignored'), ('runtime', 'SCRIPT ERROR outside'),
                              ('count', 'selected test scripts'), ('errors', 'Unexpected error count'),
                              ('failure', 'GUT exited with code 3'), ('import-failure', 'import failed'),
                              ('parse', 'not every script compiles')]:
            with self.subTest(mode=mode):
                result = self.run_runner(mode)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stdout + result.stderr)

    def test_several_processes_share_the_scripts_and_one_red_part_is_a_red_run(self):
        args = ['--category', 'kernel-economy']
        whole = self.run_runner(args=args)
        shared = self.run_runner(args=args, processes=3)
        self.assertEqual(shared.returncode, 0, shared.stdout + shared.stderr)
        scripts = [sorted(line for line in run.stdout.splitlines() if line.startswith('tests/')) for run in (whole, shared)]
        self.assertEqual(sorted(scripts[0] * 2), scripts[1])  # the whole list, then each part's
        self.assertEqual(shared.stdout.count('\nScripts '), 3)
        self.assertEqual(shared.stdout.count('parse_all:'), 1)
        pair = ['--test', 'tests/kernel/test_calendar.gd', '--test', 'tests/ui/test_words.gd']
        self.assertNotEqual(self.run_runner('one-part-fails', pair, processes=4).returncode, 0)
        self.assertEqual(self.run_runner(args=pair, processes=4).returncode, 0)

    def test_deadline_still_propagates_and_preserves_output(self):
        result = self.run_runner('timeout')
        self.assertEqual(result.returncode, 124)
        self.assertIn('output preserved', result.stderr)
        path = result.stderr.split('output preserved at ')[-1].strip()
        Path(path).unlink()

    def test_unknown_option_and_missing_script_fail_before_import(self):
        for args in [['--shrad=1/8'], ['--test', 'tests/kernel/test_deleted.gd']]:
            self.assertNotEqual(self.run_runner(args=args).returncode, 0)


if __name__ == '__main__':
    unittest.main()
