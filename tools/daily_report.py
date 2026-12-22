#!/usr/bin/env python3
"""Turns a red full run on `main` into one open issue (docs/architecture/CI.md, "The full run").

  python3 tools/daily_report.py --failed JUNIT.xml        # run_tests.sh: one `failed_test` line per failed test
  python3 tools/daily_report.py --run RUN_ID [--dry-run]  # after a scheduled run: open, update or close the issue

An issue a collaborator wrote covers a failure by a line `Covers: tests/kernel/test_siege.gd`
(a whole file, or `file::test`; several with commas). A covered failure is not reported.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

FAILED = re.compile(r'failed_test (tests/\S+\.gd::\w+)')
COVERS = re.compile(r'^Covers:[ \t]*(.+)$', re.MULTILINE)
MERGE = re.compile(r'Merge pull request #(\d+)')
MARK = '<!-- daily-run'
BLOCK = re.compile(r'<!-- daily-run (\{.*?\}) -->.*?<!-- /daily-run -->', re.DOTALL)
TRUSTED = {'OWNER', 'MEMBER', 'COLLABORATOR'}   # the repository is public: anyone else's Covers line would hide failures
TITLE = 'The full run on main fails'


def junit_failures(path):
    """`file::test` for every failed test of a GUT JUnit file."""
    return sorted({f"{suite.get('name')}::{case.get('name')}"
                   for suite in ET.parse(path).getroot().iter('testsuite')
                   for case in suite.iter('testcase') if case.find('failure') is not None})


def job_failures(jobs):
    """([failure], complete) from [(name, conclusion, log)]. A job that failed without naming a
    test (a crash, a deadline, a script error) is itself the failure, and the run is not complete."""
    found, complete = set(), True
    for name, conclusion, log in jobs:
        if conclusion in ('success', 'skipped') or name == 'gut-tests':   # gut-tests only repeats the others
            continue
        tests = FAILED.findall(log)
        found.update(tests or [f'job {name}'])
        complete = complete and bool(tests)
    return found, complete


def covered_by(issues):
    """Every file and `file::test` the trusted open issues cover."""
    out = set()
    for issue in issues:
        if issue['author_association'] in TRUSTED:
            for line in COVERS.findall((issue['body'] or '').replace('\r', '')):
                out.update(part.strip(' `.') for part in line.split(','))
    return out - {''}


def next_state(old, failures, complete, covered, seen):
    """{failure: where it was first seen}. A failure keeps its first sighting; one that is gone
    leaves only when the run is complete, since a crashed job says nothing of its tests."""
    now = {f for f in failures if f not in covered and f.split('::')[0] not in covered}
    keep = {f: s for f, s in old.items() if f in now or (not complete and f not in covered
                                                         and f.split('::')[0] not in covered)}
    return {**{f: seen for f in now}, **keep}


def block(state, repo, merged):
    """The part of the issue this tool owns; `merged(seen)` lists the PRs of a sighting."""
    lines = [f'{MARK} {json.dumps(state, sort_keys=True)} -->']
    sightings = {json.dumps(s, sort_keys=True): s for s in state.values()}
    for key, seen in sorted(sightings.items(), key=lambda kv: kv[1]['run']):
        lines += [f"**First failed in [this run](https://github.com/{repo}/actions/runs/{seen['run']})** "
                  f"(`{seen['sha'][:9]}`):", '']
        lines += [f'- `{f}`' for f in sorted(state) if json.dumps(state[f], sort_keys=True) == key]
        lines += ['', 'Merged since the run before it:', '', *(merged(seen) or ['- none found']), '']
    return '\n'.join(lines + ['<!-- /daily-run -->'])


def new_body(text):
    return ('## Goal\n\nThe full run on `main` is green again.\n\n## What fails\n\n' + text + '\n\n## Status\n\n'
            'Free to take. The list above is rewritten after every full run, and the issue is closed when all of it '
            'passes; write below it, not in it. If a failure belongs to another issue, give that issue a line '
            '`Covers: <file>` or `Covers: <file>::<test>`.\n')


def gh(*args, text=None):
    done = subprocess.run(['gh', *args], input=text, capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(f"gh {' '.join(args[:4])}: {done.stderr.strip()}")
    return done.stdout


def pages(path, pick):
    out = []
    for page in range(1, 21):
        got = pick(json.loads(gh('api', f"{path}{'&' if '?' in path else '?'}per_page=100&page={page}")))
        out += got
        if len(got) < 100:
            break
    return out


def report(repo, run_id, dry):
    api = f'repos/{repo}'
    run = json.loads(gh('api', f'{api}/actions/runs/{run_id}'))
    jobs = []
    for job in pages(f'{api}/actions/runs/{run_id}/jobs', lambda r: r['jobs']):
        bad = job['conclusion'] not in ('success', 'skipped') and job['name'] != 'gut-tests'
        try:
            log = gh('run', 'view', '-R', repo, '--job', str(job['id']), '--log') if bad else ''
        except RuntimeError as error:   # a cancelled job may have no log
            print(error)
            log = ''
        jobs.append((job['name'], job['conclusion'], log))
    failures, complete = job_failures(jobs)
    issues = [i for i in pages(f'{api}/issues?state=open', lambda r: r) if 'pull_request' not in i]
    mine = next((i for i in issues if i['user']['login'] == 'github-actions[bot]' and BLOCK.search(i['body'] or '')), None)
    earlier = [r for r in json.loads(gh('api', f'{api}/actions/workflows/tests.yml/runs?event=schedule&status=completed'
                                                '&per_page=30'))['workflow_runs'] if r['created_at'] < run['created_at']]
    seen = {'run': run['id'], 'sha': run['head_sha'], 'before': earlier[0]['head_sha'] if earlier else ''}
    old = json.loads(BLOCK.search(mine['body']).group(1)) if mine else {}
    state = next_state(old, failures, complete, covered_by(issues), seen)
    print(f'failed: {sorted(failures)}\ncomplete: {complete}\nreported: {sorted(state)}')

    def merged(s):
        if not s['before']:
            return []
        commits = pages(f"{api}/compare/{s['before']}...{s['sha']}", lambda r: r['commits'])
        return [f'- #{n}' for n in dict.fromkeys(m.group(1) for c in commits for m in [MERGE.match(c['commit']['message'])] if m)]

    if not state:
        if mine and not dry:
            gh('issue', 'close', str(mine['number']), '-R', repo, '--comment',
               f"Everything on the list passed, or belongs to another issue: {run['html_url']}")
        print(f"close #{mine['number']}" if mine else 'nothing to report')
        return
    text = block(state, repo, merged)
    body = BLOCK.sub(lambda _: text, mine['body']) if mine else new_body(text)
    if dry:
        print(body)
    elif mine:
        gh('issue', 'edit', str(mine['number']), '-R', repo, '--body-file', '-', text=body)
        print(f"updated #{mine['number']}")
    else:
        number = gh('issue', 'create', '-R', repo, '--title', TITLE, '--label', 'bug', '--body-file', '-',
                    text=body).strip().rsplit('/', 1)[-1]
        print(f'opened #{number}')
        try:   # statuses are in preview on GitHub: the issue matters more than its status
            gh('api', '-X', 'PATCH', f'{api}/issues/{number}', '-f', 'status=Todo')
        except RuntimeError as error:
            print(error)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    what = parser.add_mutually_exclusive_group(required=True)
    what.add_argument('--failed', metavar='JUNIT')
    what.add_argument('--run', type=int)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    if args.failed:
        for failure in junit_failures(args.failed):
            print(f'failed_test {failure}')
        return
    report(os.environ['GH_REPO'], args.run, args.dry_run)


if __name__ == '__main__':
    sys.exit(main())
