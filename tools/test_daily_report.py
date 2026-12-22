import json
from pathlib import Path
import tempfile
import unittest

import daily_report as d

SIEGE = 'tests/kernel/test_siege.gd'
A, B = {'run': 1, 'sha': 'a' * 40, 'before': 'z' * 40}, {'run': 2, 'sha': 'b' * 40, 'before': 'a' * 40}


class DailyReportTests(unittest.TestCase):
    def test_junit_names_failed_tests_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, 'r.xml')
            path.write_text(f'<testsuites><testsuite name="{SIEGE}"><testcase name="test_a"><failure message="x"/></testcase>'
                            '<testcase name="test_b"/></testsuite></testsuites>')
            self.assertEqual(d.junit_failures(path), [f'{SIEGE}::test_a'])

    def test_a_job_that_names_no_test_is_the_failure(self):
        log = f'2026-12-22T00:00:00Z failed_test {SIEGE}::test_a\n'
        self.assertEqual(d.job_failures([('ui', 'success', ''), ('g', 'failure', log), ('gut-tests', 'failure', '')]),
                         ({f'{SIEGE}::test_a'}, True))
        self.assertEqual(d.job_failures([('g', 'cancelled', '')]), ({'job g'}, False))
        self.assertEqual(d.job_failures([('g', 'success', '')]), (set(), True))

    def test_only_a_collaborators_issue_covers(self):
        body = f'x\r\nCovers: `{SIEGE}`, tests/a.gd::test_b\r\ny'
        self.assertEqual(d.covered_by([{'author_association': 'MEMBER', 'body': body}]), {SIEGE, 'tests/a.gd::test_b'})
        self.assertEqual(d.covered_by([{'author_association': 'NONE', 'body': body}, {'author_association': 'OWNER', 'body': None}]), set())

    def test_covered_failures_are_not_reported(self):
        found = {f'{SIEGE}::test_a', 'tests/b.gd::test_b', 'tests/b.gd::test_c'}
        self.assertEqual(set(d.next_state({}, found, True, {SIEGE, 'tests/b.gd::test_b'}, A)), {'tests/b.gd::test_c'})

    def test_a_failure_keeps_its_first_sighting_and_leaves_when_it_passes(self):
        first = d.next_state({}, {'t::a', 't::b'}, True, set(), A)
        second = d.next_state(first, {'t::a', 't::c'}, True, set(), B)
        self.assertEqual(second, {'t::a': A, 't::c': B})
        self.assertEqual(d.next_state(second, set(), True, set(), B), {})

    def test_a_crashed_job_clears_nothing(self):
        self.assertEqual(d.next_state({'t::a': A}, {'job g'}, False, set(), B), {'t::a': A, 'job g': B})

    def test_the_state_survives_the_issue_and_the_text_round_it_stays(self):
        body = d.new_body(d.block({'t::a': A}, 'o/r', lambda s: ['- #7'])) + 'a note\n'
        self.assertEqual(json.loads(d.BLOCK.search(body).group(1)), {'t::a': A})
        again = d.BLOCK.sub(lambda _: d.block({'t::c': B}, 'o/r', lambda s: []), body)
        self.assertIn('a note', again)
        self.assertNotIn('t::a', again)
        self.assertEqual(again.count(d.MARK), 1)


if __name__ == '__main__':
    unittest.main()
