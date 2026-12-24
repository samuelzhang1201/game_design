#!/usr/bin/env python3
"""The PR gate, run by `harness-checks` (`python3 tools/check_pr_gate.py`); the rules are in docs/architecture/CICD_PROCEDURE.md,
"Issues, pull requests and commits". It checks only what it can verify: a PR to main
comes from a branch under a person's name, `<name>/<topic>`, never a tool's (`claude/`, `codex/`).
The environment supplies PR_BRANCH."""
import os
import sys

TOOL_PREFIXES = ('claude/', 'codex/')


def branch_problems(branch):
    """A PR comes from a branch under a person's name, `<name>/<topic>`; an agent uses the name of the person it works for."""
    name, slash, topic = branch.partition('/')
    if not slash or not name or not topic:
        return [f'branch "{branch}" is not <name>/<topic>: work on a branch under your own name']
    if branch.startswith(TOOL_PREFIXES):
        return [f'branch "{branch}" is under a tool\'s name: an agent works under the name of the person it works for']
    return []


def check_pr():
    problems = branch_problems(os.environ['PR_BRANCH'])
    for problem in problems:
        print(problem)
    if problems:
        print('See "Issues, pull requests and commits" in docs/architecture/CICD_PROCEDURE.md.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(check_pr())
