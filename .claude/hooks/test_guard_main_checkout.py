"""Checks for the main-checkout guard: command parsing, plus one real repo and linked worktree."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).parent / "guard_main_checkout.py"
sys.path.insert(0, str(HOOK.parent))
import guard_main_checkout as g


class Refused(unittest.TestCase):
    def test_refused_forms(self):
        for cmd in ("switch foo", "switch -c foo", "stash", "stash pop", "stash list", "reset --hard",
                    "reset --hard origin/main", "checkout main", "checkout -b x", "checkout -B x origin/main",
                    "checkout -", "checkout --detach", "checkout -q main"):
            self.assertIsNotNone(g.refused(cmd.split()), cmd)

    def test_allowed_forms(self):
        for cmd in ("checkout -- a.gd", "checkout HEAD -- a.gd", "checkout", "restore a.gd", "reset",
                    "reset --soft HEAD~1", "status", "worktree add x -b y", "log --oneline"):
            self.assertIsNone(g.refused(cmd.split()), cmd)


class GitCalls(unittest.TestCase):
    def test_cd_and_dash_c_set_the_directory(self):
        self.assertEqual(g.git_calls("cd a && git switch x", "/r"), [("/r/a", ["switch", "x"])])
        self.assertEqual(g.git_calls("git -C /w -c k=v stash", "/r"), [("/w", ["stash"])])
        self.assertEqual(g.git_calls("cd /w; git -C sub status", "/r"), [("/w/sub", ["status"])])

    def test_separators_prefixes_and_subshells(self):
        calls = g.git_calls("(cd /w && git switch x) | cat; A=1 git stash\ngit reset --hard &", "/r")
        self.assertEqual(calls, [("/w", ["switch", "x"]), ("/r", ["stash"]), ("/r", ["reset", "--hard"])])

    def test_quoted_separators_and_bad_quotes(self):
        self.assertEqual(g.git_calls('echo "a; git stash"', "/r"), [])
        self.assertEqual(g.git_calls('echo "unterminated', "/r"), [])


class RealCheckouts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        d = Path(self.tmp.name).resolve()
        self.main, self.wt, self.other = d / "main", d / "main" / ".claude" / "worktrees" / "t", d / "other"
        for repo in (self.main, self.other):
            repo.mkdir(parents=True)
            self.git(repo, "init", "-q")
            self.git(repo, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "x")
        self.git(self.main, "worktree", "add", "-q", "-b", "t", str(self.wt))

    def tearDown(self):
        self.tmp.cleanup()

    @staticmethod
    def git(cwd, *args):
        subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True)

    def hook(self, command: str, cwd: Path) -> str:
        payload = json.dumps({"cwd": str(cwd), "tool_name": "Bash", "tool_input": {"command": command}})
        out = subprocess.run([sys.executable, str(HOOK)], input=payload, capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        return out.stdout

    def test_main_checkout_refused(self):
        out = json.loads(self.hook("git switch foo", self.main))["hookSpecificOutput"]
        self.assertEqual(out["permissionDecision"], "deny")
        self.assertIn("git worktree add .claude/worktrees/<topic> -b <name>/<topic> origin/main", out["permissionDecisionReason"])
        self.assertIn(f"cp -Rc {self.main}/.godot", out["permissionDecisionReason"])

    def test_worktree_allowed(self):
        self.assertEqual(self.hook("git switch foo", self.wt), "")
        self.assertEqual(self.hook("git stash", self.wt), "")

    def test_reaching_main_from_a_worktree_refused(self):
        self.assertIn("deny", self.hook(f"cd {self.main} && git stash", self.wt))
        self.assertIn("deny", self.hook(f"git -C {self.main} checkout -b x", self.wt))

    def test_reaching_a_worktree_from_main_allowed(self):
        self.assertEqual(self.hook(f"cd {self.wt} && git switch foo", self.main), "")
        self.assertEqual(self.hook("git checkout -- a.gd && git restore b.gd", self.main), "")

    def test_other_repository_allowed(self):
        self.assertEqual(self.hook(f"git -C {self.other} switch foo", self.main), "")


if __name__ == "__main__":
    unittest.main()
