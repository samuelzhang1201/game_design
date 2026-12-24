#!/usr/bin/env python3
"""Each GUT suite's run time, by which the scripts are dealt to machines and Godots (tests/suite_times.json).

  python3 tools/suite_times.py --print JUNIT.xml        # run_tests.sh: one `suite_time` line per suite
  gh run view RUN --log | python3 tools/suite_times.py --update -   # refresh from a CI run's logs
  python3 tools/suite_times.py --update a.log b.xml ...  # from saved logs or GUT JUnit files
  python3 tools/suite_times.py --average run1.log run2.log ...  # each suite's mean over several runs (daily-report.yml)

The JSON keeps seconds of GUT time per suite, as a CI runner measured it. A suite
`--update` does not see keeps its old time; a suite that no longer exists is dropped.
"""
import argparse
import json
import re
import sys
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
TIMES = ROOT / 'tests/suite_times.json'
LINE = re.compile(r'suite_time (\d+(?:\.\d+)?) (tests/\S+\.gd)')


def junit_times(path):
    """{suite path: seconds} from one GUT JUnit file."""
    return {suite.get('name'): float(suite.get('time') or 0)
            for suite in ET.parse(path).getroot().iter('testsuite')}


def log_times(text):
    """{suite path: seconds} from the `suite_time` lines of run_tests.sh's output."""
    return {m.group(2): float(m.group(1)) for m in LINE.finditer(text)}


def mean_times(runs):
    """{suite path: mean seconds} over the runs that ran the suite."""
    seconds = {}
    for run in runs:
        for path, time in run.items():
            seconds.setdefault(path, []).append(time)
    return {path: sum(times) / len(times) for path, times in seconds.items()}


def load():
    return json.loads(TIMES.read_text())


def update(found):
    data = load()
    suites = {p: s for p, s in data['suites'].items() if (ROOT / p).exists()}
    suites.update({p: round(s, 1) for p, s in found.items() if (ROOT / p).exists()})
    data['suites'] = dict(sorted(suites.items()))
    TIMES.write_text(json.dumps(data, indent=1) + '\n')
    return len(found)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--print', metavar='JUNIT', help='Print one suite_time line per suite of a GUT JUnit file.')
    group.add_argument('--update', nargs='+', metavar='FILE', help='CI logs, run_tests.sh output or JUnit files ("-" reads stdin).')
    group.add_argument('--average', nargs='+', metavar='RUN', help='One log a run: takes the mean over the runs.')
    args = parser.parse_args()
    if args.print:
        for path, seconds in sorted(junit_times(args.print).items()):
            print(f'suite_time {seconds:.1f} {path}')
        return
    found = mean_times([log_times(Path(name).read_text(errors='replace')) for name in args.average or []])
    for name in args.update or []:
        if name.endswith('.xml'):
            found.update(junit_times(name))
        else:
            found.update(log_times(sys.stdin.read() if name == '-' else Path(name).read_text(errors='replace')))
    print(f'updated {update(found)} suite times in {TIMES.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
