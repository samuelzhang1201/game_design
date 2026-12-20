import importlib.util
import os
import subprocess
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('check_pr_gate', Path(__file__).with_name('check_pr_gate.py'))
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class PrGateTests(unittest.TestCase):
    def test_a_branch_is_under_a_persons_name(self):
        self.assertEqual(gate.branch_problems('tommyz/kernel-queue'), [])
        for branch in ('claude/x', 'codex/x', 'main', 'kernel-queue', '/x', 'tommyz/'):
            self.assertNotEqual(gate.branch_problems(branch), [], branch)

    def test_check_pr_reads_the_environment(self):
        def run(branch):
            return subprocess.run(['python3', gate.__file__], capture_output=True, text=True, timeout=10,
                                  env={**os.environ, 'PR_BRANCH': branch}).returncode
        self.assertEqual(run('tommyz/x'), 0, 'a PR body without an issue line still passes')
        self.assertEqual(run('claude/x'), 1)

    def test_ci_runs_the_pr_check_in_the_required_harness_job(self):
        workflow = Path(__file__).parents[1].joinpath('.github/workflows/tests.yml').read_text()
        self.assertIn('check_pr_gate.py', workflow.split('  gut-selected:')[0])


if __name__ == '__main__':
    unittest.main()
