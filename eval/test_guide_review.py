"""The public, aggregate guide ledger must be complete without local media."""
import unittest

from guide_review import LEDGER, audit, baseline, parse
from round13 import read


class GuideReviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = read(LEDGER)
        cls.checks = baseline()

    def test_all_default_camera_replays_have_both_reviews(self):
        self.assertEqual(len(self.checks), 59)
        audit(self.rows, self.checks)
        for dataset in ("all", "confirm", "private", "synthetic", "holdout", "tile"):
            self.assertTrue(any(row["dataset"] == dataset for row in self.rows))

    def test_cannot_omit_or_duplicate_hard_cases(self):
        with self.assertRaisesRegex(ValueError, "Missing"):
            audit(self.rows[1:], self.checks)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            audit(self.rows + [self.rows[0]], self.checks)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            parse("play,0,0,1,1,0\nplay,0,0,1,1,0")

    def test_rejects_unsupported_votes_and_mismatched_assignments(self):
        chosen = next(r for r in self.rows if int(r["votes"]) and int(r["reviewed"]) == 6)
        for update in (dict(votes=3), dict(rival=chosen["pad"]), dict(reviewed=3),
                       dict(expected=int(chosen["expected"]) + 1)):
            with self.subTest(update=update), self.assertRaises(ValueError):
                audit([dict(row, **update) if row is chosen else row for row in self.rows], self.checks)

    def test_parse_does_not_treat_unrelated_stderr_as_a_vote(self):
        self.assertEqual(parse("camera warming up\nfirst,30,0,6,0,0,0,-1,0\n"),
                         {("first", 30, 0): [6, 0, 0, 0, -1, 0]})
