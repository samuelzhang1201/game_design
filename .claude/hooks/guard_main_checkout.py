"""PreToolUse hook (Bash): refuse branch-changing git commands in the main checkout.

Several sessions share the repository's main checkout, it holds their uncommitted
edits, and the game is played from it, so a branch switch, a stash or a hard reset
there moves or hides other people's work. Refused when the git command runs in the
main checkout of the session's repository (`rev-parse --git-dir` equals
`--git-common-dir`):
  git checkout <branch> | -b | -B | --orphan | --detach   (`git checkout -- <path>` passes)
  git switch, git stash (any subcommand), git reset --hard
Linked worktrees, `git restore` and other repositories pass. The command is split on
shell separators; `cd`/`pushd`, `( ... )` and `git -C` set the directory each git runs
in. Commands hidden in `bash -c`, `eval`, `$(...)` or a script are not seen: a
guardrail, not a sandbox.

Input: the tool call's JSON on stdin (`cwd`, `tool_input.command`), the same for
Claude Code and Codex. A refusal prints a `permissionDecision: "deny"` JSON; anything
else prints nothing. Always exits 0. Rule: cicd_procedure.md, "Main checkout guard".
"""
import json
import os
import shlex
import subprocess
import sys

SEPARATORS = ";&|()\n"
PREFIXES = {"command", "env", "nohup", "time", "sudo", "exec"}
GIT_OPTS_WITH_VALUE = {"-c", "--git-dir", "--work-tree", "--namespace", "--exec-path", "--config-env"}


def git_calls(command: str, cwd: str) -> list[tuple[str, list[str]]]:
    """Each `git` call in the command as (directory it runs in, args after the global options)."""
    lex = shlex.shlex(command, posix=True, punctuation_chars=SEPARATORS)
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    try:
        tokens = list(lex)
    except ValueError:  # unbalanced quotes: the shell refuses it too
        return []
    calls, stack, seg = [], [cwd], []
    for tok in tokens + [";"]:
        if tok and all(c in SEPARATORS for c in tok):
            _segment(seg, stack, calls)
            seg = []
            for c in tok:
                if c == "(":
                    stack.append(stack[-1])
                elif c == ")" and len(stack) > 1:
                    stack.pop()
        else:
            seg.append(tok)
    return calls


def _segment(seg: list[str], stack: list[str], calls: list) -> None:
    while seg and ("=" in seg[0] and not seg[0].startswith("-") or seg[0] in PREFIXES):
        seg = seg[1:]
    if not seg:
        return
    if seg[0] in ("cd", "pushd"):
        target = next((a for a in seg[1:] if not a.startswith("-") or a == "-"), "~")
        if target != "-":
            stack[-1] = os.path.join(stack[-1], os.path.expanduser(target))
        return
    if os.path.basename(seg[0]) != "git":
        return
    where, i = stack[-1], 1
    while i < len(seg) and seg[i].startswith("-"):
        opt = seg[i]
        if opt == "-C" and i + 1 < len(seg):
            where = os.path.join(where, os.path.expanduser(seg[i + 1]))
            i += 2
        elif opt in GIT_OPTS_WITH_VALUE and i + 1 < len(seg):
            i += 2
        else:
            i += 1
    calls.append((where, seg[i:]))


def refused(args: list[str]) -> str | None:
    """The refused form of a git call (args from the subcommand on), or None."""
    if not args:
        return None
    sub, rest = args[0], args[1:]
    if sub == "switch":
        return "git switch"
    if sub == "stash":
        return "git stash"
    if sub == "reset" and "--hard" in rest:
        return "git reset --hard"
    if sub == "checkout":
        if any(a in ("-b", "-B", "--orphan", "--detach") for a in rest):
            return "git checkout -b"
        if "--" not in rest and any(a == "-" or not a.startswith("-") for a in rest):
            return "git checkout <branch>"
    return None


def rev_parse(path: str) -> tuple[str, str] | None:
    """(git dir, common dir) of the checkout at path, absolute; None outside a work tree."""
    try:
        out = subprocess.run(["git", "-C", path, "rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir"],
                             capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return None
    lines = out.stdout.split()
    if out.returncode != 0 or len(lines) != 2:
        return None
    return os.path.realpath(lines[0]), os.path.realpath(lines[1])


def check(command: str, cwd: str) -> str | None:
    """The refusal message for a command run from cwd, or None when it may run."""
    session = rev_parse(cwd)
    if session is None:
        return None
    for where, args in git_calls(command, cwd):
        form = refused(args)
        if form is None:
            continue
        dirs = rev_parse(where)
        if dirs is None or dirs[0] != dirs[1] or dirs[1] != session[1]:
            continue
        main = os.path.dirname(dirs[1])
        return (f"Refused: `{form}` in the main checkout {main}. Several sessions share the main checkout "
                "and keep uncommitted work in it, and the game is played from it, so it never changes branch, "
                "stashes or hard-resets. Work in a linked worktree instead, from the main checkout:\n"
                f"  git worktree add .claude/worktrees/<topic> -b <name>/<topic> origin/main\n"
                f"  cp -Rc {main}/.godot {main}/.claude/worktrees/<topic>/.godot\n"
                "then run the command there. `git checkout -- <path>` and `git restore` stay allowed here. "
                "Rule: cicd_procedure.md, \"Main checkout guard\".")
    return None


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return 0
    command = (payload.get("tool_input") or {}).get("command")
    cwd = payload.get("cwd") or os.getcwd()
    if not isinstance(command, str):
        return 0
    reason = check(command, cwd)
    if reason:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                                 "permissionDecisionReason": reason}}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
