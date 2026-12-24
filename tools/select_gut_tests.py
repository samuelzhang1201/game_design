#!/usr/bin/env python3
"""Select functional GUT categories; expensive content requires an explicit request."""
import argparse
import ast
from fnmatch import fnmatchcase
import functools
import importlib.util
import json
import math
import re
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = json.loads((ROOT / 'tests/categories.json').read_text())
CATEGORIES = MANIFEST['categories']
# Each suite's measured GUT seconds on a CI runner (tools/suite_times.py refreshes it).
SUITE_TIMES = json.loads((ROOT / 'tests/suite_times.json').read_text())
# The seconds of GUT one CI machine is given, more or less: its four Godots (TEST_PROCESSES) share them.
MACHINE_SECONDS = 1400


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
    '.github/workflows/tests.yml', '.github/workflows/import-cache.yml',
    '.github/workflows/pr-caches.yml', 'run_tests.sh', 'tests/categories.json',
    'tools/select_gut_tests.py', 'tools/test_select_gut_tests.py',
    'tools/test_run_tests.py', 'tools/run_with_timeout.py', 'tools/suite_times.py',
    'tests/suite_times.json',
    'tools/test_run_with_timeout.py', '.github/workflows/daily-report.yml',
    'tools/daily_report.py', 'tools/test_daily_report.py',
    'tools/side_by_side.py', 'tools/test_side_by_side.py', 'tools/requirements-tests.txt',
}


def not_game_input(path):
    """Repository plumbing the game never reads, so it selects no GUT."""
    return path in ('.github/pull_request_template.md', '.github/CODEOWNERS', '.gitignore') or path.startswith(('.superpowers/', '.claude/'))


# A string is matched before a comment, so a comment sign inside one is code: shader text held in a
# GDScript string, or the path of an #include.
GDSCRIPT = re.compile(r'''(?P<string>"""(?:\\.|[^\\])*?"""|\'{3}(?:\\.|[^\\])*?\'{3}|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|\#[^\n]*''', re.DOTALL)
SHADER = re.compile(r'''(?P<string>"(?:\\.|[^"\\\n])*")|//[^\n]*|/\*.*?\*/''', re.DOTALL)
# Here only a line that holds nothing but a comment is told from code.
WHOLE_LINE = re.compile(r'^[ \t]*\#(?!!)[^\n]*', re.MULTILINE)
# What Godot writes into an .import file by itself: where the imported copies lie, and in which formats.
GENERATED = re.compile(r'^(?:path[\w.]*|dest_files)=[^\n]*|^metadata=\{.*?^\}', re.MULTILINE | re.DOTALL)
COMMENTS = {'.import': GENERATED, '.gd': GDSCRIPT, '.gdshader': SHADER, '.gdshaderinc': SHADER, '.glsl': SHADER,
            '.sh': WHOLE_LINE, '.yml': WHOLE_LINE, '.yaml': WHOLE_LINE, '.toml': WHOLE_LINE}


def python_code(text):
    """The syntax tree without its docstrings: the game never reads them."""
    tree = ast.parse(text)
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) \
                and ast.get_docstring(node, clean=False) is not None:
            node.body[0].value.value = ''
    return ast.dump(tree)


def code_of(suffix, text):
    """`text` without its comments and blank lines, line by line; a line break inside a string is kept."""
    if suffix == '.py':
        return python_code(text)

    def replace(match):
        string = match.groupdict().get('string')
        return ' ' if string is None else string.replace('\n', '\0')
    lines = COMMENTS[suffix].sub(replace, text).split('\n')
    return [line.rstrip() for line in lines if line.strip()]


def comments_only(path, base, cwd=ROOT):
    """Whether `path` differs from `base` in its comments and blank lines alone, or in what Godot generates there."""
    suffix, now = Path(path).suffix, Path(cwd, path)
    if suffix != '.py' and suffix not in COMMENTS or not now.is_file():
        return False
    before = subprocess.run(['git', 'show', f'{base}:{path}'], cwd=cwd, capture_output=True)
    if before.returncode != 0:  # a new file
        return False
    try:
        return code_of(suffix, before.stdout.decode()) == code_of(suffix, now.read_text(encoding='utf-8'))
    except (SyntaxError, ValueError):  # not to be read: it counts as code
        return False


def gut_relevant_paths(base, cwd=ROOT):
    paths = changed_paths(base, cwd)
    read = [path for path in paths if Path(path).suffix in {'.py', *COMMENTS}]
    if read:
        # A checkout without the base's files (CI's) gets them here in one request; comments_only would ask file by file.
        subprocess.run(['git', 'diff', '--shortstat', '--no-renames', base, '--', *read], cwd=cwd, check=True, stdout=subprocess.DEVNULL)
    return [path for path in paths if not comments_only(path, base, cwd)]


def functional_categories():
    return [name for name, config in CATEGORIES.items() if not config.get('opt_in')]


# The tests that read scripts and shaders as text, such as the guards of the layers and of the kernel's
# state. A change to any code can fail one, wherever the code is. They are found by how they read, not
# listed; each is in its own category as well. They read through SourceCode (tests/source_code.gd), which
# takes the comments out, so a change to comments alone needs none of them.
SOURCE_SCAN = 'source-scan'
SOURCES = ('.gd', '.gdshader', '.gdshaderinc', '.glsl')
READS_SOURCE = re.compile(r'SourceCode\.')


def source_scans(groups):
    return sorted(path for name in functional_categories() for path in groups[name]
                  if READS_SOURCE.search((ROOT / path).read_text(encoding='utf-8')))


def catalog():
    groups = {name: [] for name in CATEGORIES}
    for path in sorted(ROOT.glob('tests/**/test_*.gd')):
        relative = path.relative_to(ROOT).as_posix()
        groups[category_of(relative)].append(relative)
    return groups


def suite_seconds(path):
    """A suite's measured seconds; a suite not yet measured counts as default_seconds."""
    return SUITE_TIMES['suites'].get(path, SUITE_TIMES['default_seconds'])


def batches(items, count, seconds=suite_seconds):
    """Deal scripts, or whole categories, into `count` batches by measured time: longest first,
    each to the batch with the least time so far (then the fewest items, then the lower
    index), so no batch is empty while items remain. Each batch
    keeps sorted order. Deterministic for given items and times."""
    loads, dealt = [0.0] * count, [[] for _ in range(count)]
    for item in sorted(items, key=lambda i: (-seconds(i), i)):
        i = min(range(count), key=lambda b: (loads[b], len(dealt[b]), b))
        dealt[i].append(item)
        loads[i] += seconds(item)
    return [sorted(batch) for batch in dealt]


def changed_paths(base, cwd=ROOT):
    # --no-renames represents a rename as delete + add, preserving BOTH routing scopes.
    raw = subprocess.check_output(['git', 'diff', '--name-only', '--no-renames', '-z', base, '--'], cwd=cwd)
    return [path for path in raw.decode().split('\0') if path]


def result(categories, groups):
    if SOURCE_SCAN in categories:
        groups = {**groups, SOURCE_SCAN: source_scans(groups)}
    names = sorted(name for name in categories if groups[name])
    files = sorted({path for name in names for path in groups[name]})
    # A CI machine runs whole categories and is called by them; small ones share a machine.
    seconds = {name: sum(map(suite_seconds, groups[name])) for name in names}
    machines = min(len(names), max(1, math.ceil(sum(seconds.values()) / MACHINE_SECONDS)))
    jobs = [{'name': ', '.join(batch), 'scope': ' '.join(f'--category {name}' for name in batch)}
            for batch in (batches(names, machines, seconds.get) if names else [])]
    return {'categories': names, 'files': files, 'matrix': {'include': jobs}, 'run_gut': bool(files)}


def select(paths, groups, include=()):
    selected = set(include) | routed(paths)
    if any(path.endswith(SOURCES) for path in paths) and not selected.issuperset(functional_categories()):
        selected.add(SOURCE_SCAN)
    return result(selected, groups)


def routed(paths):
    selected = set()
    functional = set(functional_categories())
    # Harness behavior is validated by the dedicated Python/shell self-checks.
    if paths and all(path in HARNESS_PATHS or (path.endswith('.md')
                     and not path.startswith('game_story/'))
                     or not_game_input(path) for path in paths):
        return selected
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
        if path.startswith(('game_story/', 'data/', 'tests/')):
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
    return selected


@functools.lru_cache(maxsize=1)
def bake_reads():
    """The files a bake of the map reads, as tools/map3d/bake_inputs.py names them."""
    spec = importlib.util.spec_from_file_location('bake_inputs', ROOT / 'tools/map3d/bake_inputs.py')
    bake_inputs = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bake_inputs)
    return frozenset(bake_inputs.paths_read())


def tool_tests_needed(paths):
    """Whether a change can reach the Python tests of the tools or the check of the map's bake."""
    return any(path in bake_reads() or matches(path, MANIFEST['tool_tests']['patterns']) for path in paths)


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
    parser.add_argument('--category', action='append', choices=[*CATEGORIES, SOURCE_SCAN], default=[], help='Run exactly this explicitly requested category.')
    parser.add_argument('--test', action='append', default=[], help='Run exactly this explicitly requested test script.')
    parser.add_argument('--part', action='append', default=[], help='K/N: the K-th of N parts of the chosen scripts, dealt by time (run_tests.sh gives each to a Godot of its own). Given again, a part of that part.')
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
        chosen['tool_tests'] = args.functional or tool_tests_needed(paths)
    for share in args.part:
        part, parts = map(int, share.split('/'))
        if not 1 <= part <= parts <= len(chosen['files']):
            parser.error('--part K/N needs K from 1 to N, and N scripts to share')
        chosen['files'] = batches(chosen['files'], parts)[part - 1]
    if args.github_output:
        with args.github_output.open('a') as output:
            output.write(f"run-gut={str(chosen['run_gut']).lower()}\n")
            output.write(f"matrix={json.dumps(chosen['matrix'])}\n")
            groups[SOURCE_SCAN] = source_scans(groups)
            for job in chosen['matrix']['include']:
                times = [suite_seconds(path) for name in job['name'].split(', ') for path in groups[name]]
                print(f"GUT {job['name']}: {sum(times):.0f} s of tests, the longest file {max(times):.0f} s", file=sys.stderr)
            output.write(f"tool-tests={str(chosen.get('tool_tests', False)).lower()}\n")
    print(json.dumps(chosen) if args.format == 'json' else '\n'.join(chosen['files']))


if __name__ == '__main__':
    main()
