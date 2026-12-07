import importlib.util
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('check_pr_gate', Path(__file__).with_name('check_pr_gate.py'))
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class PrGateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    VALID_PR_BODY = 'Summary.\n\nprd_step: Step 5\nplayer_outcome: the petition appears at court\nwired: true\n'
    def pr_problems(self, body=VALID_PR_BODY, branch='codex/x', number=None, files=('scripts/a.gd',)):
        return gate.pr_body_problems(body, branch, number or gate.FIRST_CHECKED_PR[branch[:branch.find('/') + 1]], list(files))

    def test_pr_body_with_the_three_fields_passes(self):
        self.assertEqual(self.pr_problems(), [])
        listed = '- prd_step: CS-5.1\r\n- player_outcome: the petition appears\r\n- wired: false\r\n'
        self.assertEqual(self.pr_problems(listed), [])
    def test_pr_body_field_must_appear_exactly_once_on_its_own_line(self):
        for name in ('prd_step', 'player_outcome', 'wired'):
            without = '\n'.join(l for l in self.VALID_PR_BODY.split('\n') if not l.startswith(name))
            self.assertIn(name, ' '.join(self.pr_problems(without)))
            self.assertIn(name, ' '.join(self.pr_problems(self.VALID_PR_BODY + name + ': false\n')))
        self.assertEqual(len(self.pr_problems('')), 3)
        self.assertIn('prd_step', ' '.join(self.pr_problems('Mentions prd_step: Step 5 in prose.\n'
                                                           'player_outcome: x\nwired: false\n')))
    def test_pr_body_blank_field_does_not_read_the_next_line(self):
        body = 'prd_step: Step 5\nplayer_outcome:   \nwired: false\n'
        self.assertIn('player_outcome', ' '.join(self.pr_problems(body)))
    def test_pr_body_rejects_unknown_step_and_wired_value(self):
        self.assertIn('prd_step', ' '.join(self.pr_problems(self.VALID_PR_BODY.replace('Step 5', 'P4'))))
        self.assertIn('wired', ' '.join(self.pr_problems(self.VALID_PR_BODY.replace('wired: true', 'wired: yes'))))
    def test_pr_declared_harness_must_only_change_harness_files(self):
        body = 'prd_step: harness\nplayer_outcome: none: rule maintenance\nwired: false\n'
        self.assertEqual(self.pr_problems(body, files=['cicd_procedure.md', 'AGENTS.md', '.github/workflows/tests.yml']), [])
        self.assertEqual(self.pr_problems(body, branch='claude/x', files=['.claude/agents/architect.md', 'CLAUDE.md']), [])
        self.assertEqual(self.pr_problems(body, branch='claude/x', files=['.claude/skills/rigging/SKILL.md']), [])
        self.assertIn('scripts/a.gd', ' '.join(self.pr_problems(body, files=['cicd_procedure.md', 'scripts/a.gd'])))
        self.assertIn('wired', ' '.join(self.pr_problems(body.replace('wired: false', 'wired: true'),
                                                         files=['AGENTS.md'])))
    def test_pr_check_covers_new_codex_and_claude_branches(self):
        for prefix in ('codex/', 'claude/'):
            self.assertNotEqual(self.pr_problems('', branch=prefix + 'x'), [])
            self.assertEqual(self.pr_problems('', branch=prefix + 'x', number=gate.FIRST_CHECKED_PR[prefix] - 1), [])
            self.assertEqual(self.pr_problems(branch=prefix + 'x'), [])
        self.assertEqual(self.pr_problems('', branch='feat/x', number=gate.FIRST_POLICY_PR - 1), [])
        self.assertNotEqual(self.pr_problems('', branch='feat/x', number=gate.FIRST_POLICY_PR), [])
        self.assertEqual(self.pr_problems('', branch='claude/x', number=gate.FIRST_CHECKED_PR['codex/']), [])
    def test_a_claude_pr_spread_over_many_subsystems_needs_a_scope_reason(self):
        n, three = gate.FIRST_SCOPE_CHECKED_PR, ['scripts/engine/a.gd', 'scripts/ui/b.gd', 'scripts/map3d/c.gd', 'data/x.csv']
        self.assertEqual(gate.scope_problems('', 'claude/x', n, three[:2] + ['scripts/engine/d.gd', 'tests/e.gd']), [])
        self.assertIn('engine, map3d, ui', ' '.join(gate.scope_problems('', 'claude/x', n, three)))
        self.assertEqual(gate.scope_problems('x\nscope_reason: one rename across the bridge\n', 'claude/x', n, three), [])
        self.assertNotEqual(gate.scope_problems('scope_reason:   \n', 'claude/x', n, three), [])
        self.assertEqual(gate.scope_problems('', 'claude/x', n - 1, three), [])
        self.assertEqual(gate.scope_problems('', 'codex/x', n, three), [])
        self.assertNotEqual(gate.scope_problems('', 'tommyz/x', gate.FIRST_POLICY_PR, three), [], "every branch from the policy on")
        self.assertEqual(gate.scope_problems('', 'claude/x', n, ['scripts/a.gd', 'scripts/b.gd', 'scripts/c.gd']), [])
    def test_from_the_policy_on_a_branch_is_under_a_persons_name(self):
        n = gate.FIRST_POLICY_PR
        self.assertEqual(gate.branch_problems('tommyz/kernel-queue', n), [])
        for branch in ('claude/x', 'codex/x', 'main', 'kernel-queue', '/x', 'tommyz/'):
            self.assertNotEqual(gate.branch_problems(branch, n), [], branch)
        self.assertEqual(gate.branch_problems('claude/x', n - 1), [], 'earlier PRs keep their rules')
    def test_from_the_policy_on_a_pr_body_is_the_features_record(self):
        n = gate.FIRST_POLICY_PR
        whole = 'issue: #12\n\n## Design\nx\n\n## Changes\ny\n\n## Breaking changes\nNone\n'
        self.assertEqual(gate.feature_problems(whole, n), [])
        self.assertEqual(len(gate.feature_problems('', n)), 4)
        self.assertIn('issue', ' '.join(gate.feature_problems(whole.replace('issue: #12', 'issue: soon'), n)))
        self.assertIn('issue', ' '.join(gate.feature_problems(whole + 'issue: #13\n', n)))
        self.assertIn('Breaking changes', ' '.join(gate.feature_problems(whole.replace('## Breaking changes', 'Breaking changes'), n)))
        self.assertEqual(gate.feature_problems('', n - 1), [])
    def test_check_pr_command_reads_the_real_diff_and_fails_closed(self):
        git = ['git', '-C', str(self.root), '-c', 'user.name=Test', '-c', 'user.email=test@example.com']
        subprocess.run(['git', 'init', '-q', str(self.root)], check=True)
        subprocess.run(git + ['commit', '--allow-empty', '-qm', 'base'], check=True)
        (self.root / 'game.gd').write_text('changed')
        subprocess.run(git + ['add', 'game.gd'], check=True)
        def run(body, base='HEAD'):
            return subprocess.run(['python3', gate.__file__, '--check-pr'], cwd=self.root, capture_output=True, text=True,
                                  timeout=10, env={**os.environ, 'PR_BODY': body, 'PR_BRANCH': 'codex/x',
                                                   'PR_NUMBER': str(gate.FIRST_CHECKED_PR['codex/']), 'BASE_SHA': base})
        self.assertEqual(run(self.VALID_PR_BODY).returncode, 0)
        refused = run(self.VALID_PR_BODY.replace('prd_step: Step 5', 'prd_step: harness').replace('wired: true', 'wired: false'))
        self.assertEqual(refused.returncode, 1)
        self.assertIn('game.gd', refused.stdout)
        self.assertEqual(run('').returncode, 1)
        self.assertNotEqual(run(self.VALID_PR_BODY, base='not-a-revision').returncode, 0)
    def test_ci_runs_the_pr_check_in_the_required_harness_job(self):
        workflow = Path(__file__).parents[1].joinpath('.github/workflows/tests.yml').read_text()
        harness_job = workflow.split('  gut-selected:')[0]
        self.assertIn('check_pr_gate.py', harness_job)

if __name__ == '__main__':
    unittest.main()
