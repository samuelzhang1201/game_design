"""Tests for tools/po_insert.py (run in harness-checks)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import po_insert  # noqa: E402

HEAD = 'msgid ""\nmsgstr ""\n"Content-Type: text/plain; charset=UTF-8\\n"'
TABLE = HEAD + '\n\nmsgid "a.first"\nmsgstr "First"\n\nmsgid "c.third"\nmsgstr "Third"\n'


class PoInsertTest(unittest.TestCase):
    def test_a_line_goes_in_at_its_place_in_key_order(self):
        out = po_insert.insert(TABLE, {"b.second": "Second"})
        self.assertLess(out.index('"a.first"'), out.index('"b.second"'))
        self.assertLess(out.index('"b.second"'), out.index('"c.third"'))
        self.assertTrue(out.startswith(HEAD))

    def test_quotes_backslashes_and_line_breaks_are_escaped(self):
        out = po_insert.insert(TABLE, {"b.x": 'He said "go"\\now\nnext line'})
        self.assertIn('msgstr "He said \\"go\\"\\\\now\\nnext line"', out)
        self.assertNotIn("\nnext line", out.split('msgid "b.x"')[1].split("\n\n")[0])

    def test_a_plural_line_has_both_forms(self):
        out = po_insert.insert(TABLE, {"b.days": {"one": "{n} day", "other": "{n} days"}})
        self.assertIn('msgid "b.days"\nmsgid_plural "b.days"\nmsgstr[0] "{n} day"\nmsgstr[1] "{n} days"', out)

    def test_a_note_comes_before_its_line(self):
        out = po_insert.insert(TABLE, {"b.n": ["what it is", "Words"]})
        self.assertIn('#. what it is\nmsgid "b.n"\nmsgstr "Words"', out)

    def test_the_lines_already_there_keep_their_order(self):
        unsorted = HEAD + '\n\nmsgid "z.last"\nmsgstr "Z"\n\nmsgid "a.first"\nmsgstr "A"\n'
        self.assertEqual(po_insert.insert(unsorted, {}), unsorted)

    def test_a_key_the_table_holds_is_refused(self):
        with self.assertRaises(ValueError):
            po_insert.insert(TABLE, {"a.first": "Again", "b.new": "New"})


if __name__ == "__main__":
    unittest.main()
