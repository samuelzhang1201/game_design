#!/usr/bin/env python3
"""Each GUT suite's run time, by which the scripts are dealt to machines and Godots (tests/suite_times.json).

  python3 tools/suite_times.py --print JUNIT.xml        # run_tests.sh: one `suite_time` line per suite
  python3 tools/suite_times.py --record run.log         # suite-times.yml: what one CI run measured
  gh run view RUN --log | python3 tools/suite_times.py --record -   # the same by hand

The JSON keeps the last KEEP times of each suite, in seconds of GUT on a CI runner, and their mean,
which is what counts. A run changes only the suites it ran; one that no longer exists is dropped.
"""
import argparse
import json
import re
import sys
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
TIMES = ROOT / 'tests/suite_times.json'
KEEP = 5
LINE = re.compile(r'suite_time (\d+(?:\.\d+)?) (tests/\S+\.gd)')


def junit_times(path):
    """{suite path: seconds} from one GUT JUnit file."""
    return {suite.get('name'): float(suite.get('time') or 0)
            for suite in ET.parse(path).getroot().iter('testsuite')}


def log_times(text):
    """{suite path: seconds} from the `suite_time` lines of run_tests.sh's output."""
    return {m.group(2): float(m.group(1)) for m in LINE.finditer(text)}


def record(data, found, exists=lambda path: (ROOT / path).exists()):
    """Adds one run's times to `data`, the content of suite_times.json."""
    history = {path: times for path, times in data.get('history', {}).items() if exists(path)}
    suites = {path: time for path, time in data['suites'].items() if exists(path)}
    for path in filter(exists, found):
        history[path] = [*history.get(path, []), round(found[path], 1)][-KEEP:]
        suites[path] = round(sum(history[path]) / len(history[path]), 1)
    return {**data, 'suites': dict(sorted(suites.items())), 'history': dict(sorted(history.items()))}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument('--print', metavar='JUNIT', help='Print one suite_time line per suite of a GUT JUnit file.')
    group.add_argument('--record', metavar='LOG', help="One CI run's log, or run_tests.sh's output (\"-\" reads stdin).")
    args = parser.parse_args()
    if args.print:
        for path, seconds in sorted(junit_times(args.print).items()):
            print(f'suite_time {seconds:.1f} {path}')
        return
    found = log_times(sys.stdin.read() if args.record == '-' else Path(args.record).read_text(errors='replace'))
    TIMES.write_text(json.dumps(record(json.loads(TIMES.read_text()), found), indent=1) + '\n')
    print(f'recorded {len(found)} suite times in {TIMES.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
