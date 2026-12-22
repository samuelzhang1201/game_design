#!/usr/bin/env python3
"""Select functional GUT categories; expensive content requires an explicit request."""
import argparse
from fnmatch import fnmatchcase
import json
import re
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = json.loads((ROOT / 'tests/categories.json').read_text())
CATEGORIES = MANIFEST['categories']
# Each suite's measured GUT seconds on a CI runner (tools/suite_times.py refreshes it).
SUITE_TIMES = json.loads((ROOT / 'tests/suite_times.json').read_text())


def matches(path, patterns):
    return any(fnmatchcase(path, pattern) for pattern in patterns)


def category_of(path):
    for name, config in CATEGORIES.items():
        if matches(path, config['patterns']):
            return name
    raise ValueError(f'Unclassified GUT script: {path}; add a content category in tests/categories.json')


def test_categories(path):
    """Return the functional suites affected by a changed test path, even after deletion."""
    try:
        category = category_of(path.removesuffix('.uid'))
    except ValueError:
        return set()
    return {category}


def fixture_categories(path):
    if path == 'tests/fixtures/test_env':
        return {'kernel-core', 'ui'}
    return set(functional_categories())


HARNESS_PATHS = {
    '.github/workflows/tests.yml', 'run_tests.sh', 'tests/categories.json',
    'tools/select_gut_tests.py', 'tools/test_select_gut_tests.py',
    'tools/test_run_tests.py', 'tools/run_with_timeout.py', 'tools/suite_times.py',
    'tests/suite_times.json',
    'tools/test_run_with_timeout.py', '.github/workflows/daily-report.yml',
    'tools/daily_report.py', 'tools/test_daily_report.py',
}


def not_game_input(path):
    """Repository plumbing the game never reads, so it selects no GUT."""
    return path in ('.github/pull_request_template.md', '.github/CODEOWNERS', '.gitignore') or path.startswith(('.superpowers/', '.claude/'))


def comment_only_diff(base, cwd=ROOT):
    """Treat source edits made only of comments/blank lines as documentation changes."""
    paths = subprocess.check_output(
        ['git', 'diff', '--name-only', base, '--'], cwd=cwd
    ).decode().splitlines()
    if not paths or any(Path(path).suffix not in {'.gd', '.py', '.sh', '.yml', '.yaml', '.toml'}
                         for path in paths):
        return False
    diff = subprocess.check_output(
        ['git', 'diff', '--no-renames', '--unified=0', base, '--'], cwd=cwd
    ).decode(errors='replace')
    changed = [line[1:].strip() for line in diff.splitlines()
               if line.startswith(('+', '-')) and not line.startswith(('+++', '---'))]
    return bool(changed) and all(not line or line.startswith(('#', '//', ';')) for line in changed)


def gut_relevant_paths(base, cwd=ROOT):
    paths = changed_paths(base, cwd)
    if comment_only_diff(base, cwd):
        return [path for path in paths if path in HARNESS_PATHS or (path.endswith('.md')
                and path not in {'RANDOM_EVENTS.md'} and not path.startswith('game_story/'))
                or not_game_input(path)]
    return paths


def functional_categories():
    return [name for name, config in CATEGORIES.items() if not config.get('opt_in')]


def catalog():
    groups = {name: [] for name in CATEGORIES}
    for path in sorted(ROOT.glob('tests/**/test_*.gd')):
        relative = path.relative_to(ROOT).as_posix()
        groups[category_of(relative)].append(relative)
    return groups


def suite_seconds(path):
    """A suite's measured seconds; a suite not yet measured counts as default_seconds."""
    return SUITE_TIMES['suites'].get(path, SUITE_TIMES['default_seconds'])


def batches(files, count):
    """Deal a category's scripts into `count` batches by measured time: longest first,
    each to the batch with the least time so far (then the fewest scripts, then the lower
    index), so no batch is empty while scripts remain. Each batch
    keeps sorted order. Deterministic for a given file set and times."""
    loads, dealt = [0.0] * count, [[] for _ in range(count)]
    for path in sorted(files, key=lambda p: (-suite_seconds(p), p)):
        i = min(range(count), key=lambda b: (loads[b], len(dealt[b]), b))
        dealt[i].append(path)
        loads[i] += suite_seconds(path)
    return [sorted(batch) for batch in dealt]


def changed_paths(base, cwd=ROOT):
    # --no-renames represents a rename as delete + add, preserving BOTH routing scopes.
    raw = subprocess.check_output(['git', 'diff', '--name-only', '--no-renames', '-z', base, '--'], cwd=cwd)
    return [path for path in raw.decode().split('\0') if path]


def result(categories, groups):
    names = sorted(name for name in categories if groups[name])
    files = sorted({path for name in names for path in groups[name]})
    jobs = [{'category': name, 'batch': batch}
            for name in names for batch in range(1, CATEGORIES[name].get('ci_batches', 1) + 1)]
    return {'categories': names, 'files': files, 'matrix': {'include': jobs}, 'run_gut': bool(files)}


def select(paths, groups, include=()):
    selected = set(include)
    functional = set(functional_categories())
    # Harness behavior is validated by the dedicated Python/shell self-checks.
    if paths and all(path in HARNESS_PATHS or (path.endswith('.md') and path not in {'RANDOM_EVENTS.md'}
                     and not path.startswith('game_story/'))
                     or not_game_input(path) for path in paths):
        return result(selected, groups)
    for path in paths:
        if path in HARNESS_PATHS:
            continue
        if path.startswith('tests/') and (path.endswith('.gd') or path.endswith('.gd.uid')) and Path(path.removesuffix('.uid')).name.startswith('test_'):
            categories = test_categories(path)
            selected.update(categories & functional if categories else functional)
            continue
        if path.startswith('tests/fixtures/'):
            selected.update(fixture_categories(path))
            continue
        # Runtime prose is data, even though it uses Markdown.
        if path == 'RANDOM_EVENTS.md' or path.startswith(('game_story/', 'data/', 'tests/')):
            selected.update(functional)
        elif path in HARNESS_PATHS:
            continue
        elif path.endswith('.md') or not_game_input(path):
            continue
        else:
            for route in MANIFEST['routes']:
                if matches(path, route['patterns']):
                    selected.update(route['categories'])
                    break
            else:
                # Shared kernel/data/assets and unknown runtime changes can reach every consumer.
                selected.update(functional)
    return result(selected, groups)


def requested_categories(text):
    names = []
    for line in re.findall(r'^GUT_INCLUDE:[ \t]*(.*)$', text, re.MULTILINE):
        names.extend(name.strip() for name in line.split(',') if name.strip())
    unknown = set(names) - set(CATEGORIES)
    if unknown:
        raise ValueError(f'Unknown GUT categories: {sorted(unknown)}')
    return names


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument('--functional', action='store_true', help='All functional categories (manual runs).')
    scope.add_argument('--base', help='Compare this Git revision with the current worktree (includes deletions).')
    parser.add_argument('--include', action='append', choices=CATEGORIES, default=[], help='Explicit plan/PR/manual category request, including expensive suites.')
    parser.add_argument('--category', action='append', choices=CATEGORIES, default=[], help='Run exactly this explicitly requested category.')
    parser.add_argument('--test', action='append', default=[], help='Run exactly this explicitly requested test script.')
    parser.add_argument('--batch', type=int, help='One CI batch of a single explicit category (count from manifest).')
    parser.add_argument('--format', choices=['json', 'files'], default='json')
    parser.add_argument('--request-text', default='', help='PR body containing a GUT_INCLUDE: category,... line.')
    parser.add_argument('--github-output', type=Path, help='Write the CI matrix and run-gut decision here.')
    args = parser.parse_args()
    args.include.extend(requested_categories(args.request_text))
    groups = catalog()
    if args.category or args.test:
        if args.base or args.functional or args.include:
            parser.error('--category/--test cannot be mixed with --base/--include')
        chosen = result(args.category, groups)
        for path in args.test:
            if path not in groups[category_of(path)]:
                parser.error(f'Missing test script: {path}')
        chosen['files'] = sorted(set(chosen['files']) | set(args.test))
        chosen['run_gut'] = bool(chosen['files'])
    else:
        base = args.base or 'origin/main'
        paths = ['project.godot'] if args.functional else gut_relevant_paths(base)
        chosen = select(paths, groups, args.include)
    if args.batch is not None:
        if len(args.category) != 1 or args.test or args.base or args.functional or args.include:
            parser.error('--batch requires exactly one --category and no other scope')
        count = CATEGORIES[args.category[0]].get('ci_batches', 1)
        if not 1 <= args.batch <= count or count > len(chosen['files']):
            parser.error('--batch is outside the nonempty manifest batches')
        chosen['files'] = batches(chosen['files'], count)[args.batch - 1]
    if args.github_output:
        with args.github_output.open('a') as output:
            output.write(f"run-gut={str(chosen['run_gut']).lower()}\n")
            output.write(f"matrix={json.dumps(chosen['matrix'])}\n")
    print(json.dumps(chosen) if args.format == 'json' else '\n'.join(chosen['files']))


if __name__ == '__main__':
    main()
