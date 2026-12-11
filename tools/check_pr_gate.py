#!/usr/bin/env python3
"""The PR gate, run by `harness-checks` (`python3 tools/check_pr_gate.py`). The rules are in cicd_procedure.md,
"Issues, pull requests and commits" and "What runs".

From FIRST_POLICY_PR on, every PR to main:
- comes from a branch under a person's name, `<name>/<topic>`, never a tool's (`claude/`, `codex/`);
- belongs to an issue that holds the whole plan, named in an `issue: #N` body line;
- is one complete feature, so its body carries the `## Design`, `## Changes` and `## Breaking changes` sections;
- declares `prd_step`, `player_outcome` and `wired` as standalone body lines (a declaration for the reader,
  not a quota: no count of unwired PRs gates anything, 2026-12-07);
- says why in a `scope_reason:` line when it changes more than `MAX_SUBSYSTEMS` folders under `scripts/`.
Earlier `codex/` and `claude/` PRs finish under the rules they were opened with (FIRST_CHECKED_PR,
FIRST_SCOPE_CHECKED_PR). The environment supplies PR_BODY, PR_BRANCH, PR_NUMBER, BASE_SHA."""
import os
import re
import subprocess
import sys

PRD_STEP = re.compile(r'Step (10|[1-9])|BG-[1-6]|CS-[1-5]\.[1-5]|EV-[1-4]|CH-[1-5]|FS-[1-4]|RD-[1-3]|EC-[1-3]|AR-[1-4]|L0|M[1-6]|harness')
DECLARED_PRODUCT_FIELDS = ('prd_step', 'player_outcome', 'wired')
HARNESS_PATHS = ('.gitignore', '.superpowers/session-handovers', '.claude/agents', '.claude/hooks', '.claude/settings.json', '.claude/skills',
                 '.github',
                 'AGENTS.md', 'CLAUDE.md', 'cicd_procedure.md', 'run_tests.sh',
                 'tests/categories.json', 'tools/select_gut_tests.py', 'tools/test_select_gut_tests.py',
                 'tools/run_with_timeout.py', 'tools/test_run_with_timeout.py', 'tools/test_run_tests.py',
                 'tools/check_pr_gate.py', 'tools/test_check_pr_gate.py', 'tools/suite_times.py', 'tests/suite_times.json')
# The first PR checked on each branch prefix; earlier PRs finish under their existing declaration.
FIRST_CHECKED_PR = {'codex/': 279, 'claude/': 294}
MAX_SUBSYSTEMS = 2
FIRST_SCOPE_CHECKED_PR = 306
# The first PR held to the branch and feature rules below (2026-12-08): every branch, every author.
FIRST_POLICY_PR = 507
TOOL_PREFIXES = ('claude/', 'codex/')
REQUIRED_SECTIONS = ('Design', 'Changes', 'Breaking changes')


def is_harness_file(name):
    return any(name == path or name.startswith(path + '/') for path in HARNESS_PATHS)


def pr_body_problems(body, branch, number, files):
    """A Codex or Claude Code PR declares what it does for the MVP, so CI covers work that never went through dispatch."""
    first = next((n for prefix, n in FIRST_CHECKED_PR.items() if branch.startswith(prefix)), None)
    if number < FIRST_POLICY_PR and (first is None or number < first):
        return []
    fields, problems = {}, []
    for name in DECLARED_PRODUCT_FIELDS:
        values = re.findall(r'^(?:- )?' + name + r':[ \t]*(.*?)[ \t\r]*$', body, re.M)
        if len(values) != 1 or not values[0]:
            problems.append(f'PR body needs exactly one non-empty "{name}: ..." line')
        else:
            fields[name] = values[0]
    prd_step, wired = fields.get('prd_step'), fields.get('wired')
    if prd_step is not None and not PRD_STEP.fullmatch(prd_step):
        problems.append(f'prd_step "{prd_step}" names no PRD step or harness')
    if wired is not None and wired not in ('true', 'false'):
        problems.append(f'wired must be true or false, not "{wired}"')
    if prd_step == 'harness':
        if wired == 'true':
            problems.append('a harness PR has wired: false')
        problems += [f'prd_step harness cannot change {name}' for name in files if not is_harness_file(name)]
    return problems


def branch_problems(branch, number):
    """A PR comes from a branch under a person's name, `<name>/<topic>`; an agent uses the name of the person it works for."""
    if number < FIRST_POLICY_PR:
        return []
    name, slash, topic = branch.partition('/')
    if not slash or not name or not topic:
        return [f'branch "{branch}" is not <name>/<topic>: work on a branch under your own name']
    if branch.startswith(TOOL_PREFIXES):
        return [f'branch "{branch}" is under a tool\'s name: an agent works under the name of the person it works for']
    return []


def feature_problems(body, number):
    """A PR is one complete feature: its body is the feature's record, in these sections."""
    if number < FIRST_POLICY_PR:
        return []
    problems = [f'PR body needs a "## {title}" section (write "None" under Breaking changes when nothing breaks)'
                for title in REQUIRED_SECTIONS
                if not re.search(r'^##[ \t]+' + re.escape(title) + r'[ \t]*$', body, re.M | re.I)]
    if len(re.findall(r'^(?:- )?issue:[ \t]*#\d+[ \t\r]*$', body, re.M | re.I)) != 1:
        problems.append('PR body needs exactly one "issue: #N" line naming the issue that holds the plan')
    return problems


def scope_problems(body, branch, number, files):
    """A PR touching more than MAX_SUBSYSTEMS `scripts/<name>/` folders says why in a `scope_reason:` line."""
    if number < FIRST_POLICY_PR and (not branch.startswith('claude/') or number < FIRST_SCOPE_CHECKED_PR):
        return []
    subsystems = sorted({name.split('/')[1] for name in files if name.startswith('scripts/') and name.count('/') >= 2})
    if len(subsystems) <= MAX_SUBSYSTEMS or re.search(r'^(?:- )?scope_reason:[ \t]*\S', body, re.M):
        return []
    return [f'this PR changes {len(subsystems)} subsystems under scripts/ ({", ".join(subsystems)}; limit {MAX_SUBSYSTEMS}). '
            'Most features need one or two; say why this one needs more in a "scope_reason: <why>" body line.']


def check_pr():
    """`--check-pr`: the CI gate, reading the PR from the environment and its diff from Git."""
    diff = subprocess.run(['git', 'diff', '--name-only', '--no-renames', '-z', os.environ['BASE_SHA'], '--'],
                          capture_output=True, text=True, check=True).stdout
    body, branch, number = os.environ.get('PR_BODY', ''), os.environ['PR_BRANCH'], int(os.environ['PR_NUMBER'])
    files = [name for name in diff.split('\0') if name]
    problems = (branch_problems(branch, number) + feature_problems(body, number)
                + pr_body_problems(body, branch, number, files) + scope_problems(body, branch, number, files))
    for problem in problems:
        print(problem)
    if problems:
        print('See "Issues, pull requests and commits" and the product gate in cicd_procedure.md.')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(check_pr())
