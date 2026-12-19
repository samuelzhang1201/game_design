#!/usr/bin/env python3
"""The PR gate, run by `harness-checks` (`python3 tools/check_pr_gate.py`); the rules are in cicd_procedure.md,
"Issues, pull requests and commits". It checks only what it can verify: a PR to main
- comes from a branch under a person's name, `<name>/<topic>`, never a tool's (`claude/`, `codex/`);
- names the issue that holds its plan in exactly one `issue: #N` body line.
The environment supplies PR_BODY and PR_BRANCH."""
import os
import re
import sys

TOOL_PREFIXES = ('claude/', 'codex/')
ISSUE_LINE = re.compile(r'^(?:- )?issue:[ \t]*#\d+[ \t\r]*$', re.M | re.I)


def branch_problems(branch):
    """A PR comes from a branch under a person's name, `<name>/<topic>`; an agent uses the name of the person it works for."""
    name, slash, topic = branch.partition('/')
    if not slash or not name or not topic:
        return [f'branch "{branch}" is not <name>/<topic>: work on a branch under your own name']
    if branch.startswith(TOOL_PREFIXES):
        return [f'branch "{branch}" is under a tool\'s name: an agent works under the name of the person it works for']
    return []


def issue_problems(body):
    if len(ISSUE_LINE.findall(body)) != 1:
        return ['PR body needs exactly one "issue: #N" line naming the issue that holds the plan']
    return []


def check_pr():
    problems = branch_problems(os.environ['PR_BRANCH']) + issue_problems(os.environ.get('PR_BODY', ''))
    for problem in problems:
        print(problem)
    if problems:
        print('See "Issues, pull requests and commits" in cicd_procedure.md.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(check_pr())
