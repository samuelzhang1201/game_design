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

    def test_the_body_names_exactly_one_issue(self):
        self.assertEqual(gate.issue_problems('Text.\n\nissue: #12\n'), [])
        self.assertEqual(gate.issue_problems('- issue: #12\r\n'), [], 'a list item written in the browser')
        for body in ('', 'issue: soon\n', 'issue: #12\nissue: #13\n', 'See issue: #12 in prose.\n'):
            self.assertNotEqual(gate.issue_problems(body), [], body)

    def test_check_pr_reads_the_environment(self):
        def run(body, branch='tommyz/x'):
            return subprocess.run(['python3', gate.__file__], capture_output=True, text=True, timeout=10,
                                  env={**os.environ, 'PR_BODY': body, 'PR_BRANCH': branch}).returncode
        self.assertEqual(run('issue: #12\n'), 0)
        self.assertEqual(run(''), 1)
        self.assertEqual(run('issue: #12\n', branch='claude/x'), 1)

    def test_ci_runs_the_pr_check_in_the_required_harness_job(self):
        workflow = Path(__file__).parents[1].joinpath('.github/workflows/tests.yml').read_text()
        self.assertIn('check_pr_gate.py', workflow.split('  gut-selected:')[0])


if __name__ == '__main__':
    unittest.main()
