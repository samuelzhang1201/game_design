"""The attribution guard catches a person credited as "the owner" or a named review round, and leaves the game's
own owners and ordinary rounding alone."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).parent))
import check_attribution_wording as guard


class PhraseTests(unittest.TestCase):
    def test_person_phrases_are_caught(self):
        for line in ("# (owner 2026-09-14: x)", "## the owner asked for it", "# owner: 中文",
                     "the owner's Blender", "IN the OWNER's Blender", "owner ruling 2026-10-04"):
            self.assertTrue(guard.PERSON.search(line), line)

    def test_game_and_code_owners_are_left_alone(self):
        for line in ("A manor's owner is a family-name string.", "owner → crown", "func bucket(owner: StringName)",
                     "add_child(mi)  # no owner: never saved", "A table has owners; other systems call the owner's function.",
                     "The owner's bucket, made empty on first ask."):
            self.assertIsNone(guard.PERSON.search(line), line)

    def test_review_rounds_are_caught(self):
        for text in ("## (fix round 1, 2026-09-18)", "# Fix round 2: the frame", "// fix-round 3",
                     "## its tip (Task 6 fix\n## round 3)", "# board art fix rounds 1-2", "x\n\t# (fix\n\t# round 4)"):
            self.assertTrue(guard.ROUND.search(text), text)

    def test_rounding_and_quoted_examples_are_left_alone(self):
        for text in ("// Fix rounding errors", "a round fix", "fixed. Round the value", "(`fix round 1`, a quoted instruction)",
                     "fix the round trip", "a fixed round count"):
            self.assertIsNone(guard.ROUND.search(text), text)

    def test_repository_is_clean(self):
        self.assertEqual(guard.offences(Path(__file__).resolve().parent.parent), [])


if __name__ == "__main__":
    unittest.main()
