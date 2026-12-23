import subprocess
import sys
import time
from pathlib import Path
import unittest

TOOL = Path(__file__).with_name('side_by_side.py')


def run(*commands, jobs=4):
    return subprocess.run([sys.executable, TOOL, '--jobs', str(jobs)], input='\n'.join(commands),
                          capture_output=True, text=True)


class SideBySideTests(unittest.TestCase):
    def test_one_failure_fails_the_run_and_the_others_still_finish(self):
        result = run('exit 3', 'sleep 0.3; echo late')
        self.assertEqual(result.returncode, 1)
        self.assertIn('late', result.stdout)
        self.assertEqual([line for line in result.stdout.splitlines() if line.startswith('FAILED')], ['FAILED: exit 3'])

    def test_all_that_pass_pass(self):
        self.assertEqual(run('# a remark', '', 'true', 'echo b >&2').returncode, 0)

    def test_each_output_stays_together(self):
        lines = run(*(f'echo {n}a; sleep 0.1; echo {n}b' for n in range(4))).stdout.splitlines()
        for n in range(4):
            self.assertEqual(lines[lines.index(f'{n}a') + 1], f'{n}b')

    def test_they_run_at_once(self):
        start = time.monotonic()
        self.assertEqual(run(*['sleep 1'] * 4).returncode, 0)
        self.assertLess(time.monotonic() - start, 3)

    def test_nothing_to_run_is_a_mistake(self):
        self.assertEqual(run('# only a remark').returncode, 2)


if __name__ == '__main__':
    unittest.main()
