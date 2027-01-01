import unittest

from check_scrapes import ROOT, audit, read
from scrape_replay import scored


class ScrapeAuditTests(unittest.TestCase):
    def setUp(self):
        self.rows = read(ROOT / "r40/mic.csv")

    def test_field_tradeoff(self):
        result = audit(self.rows)
        for q, removed, losses, fewer, both in [(64, 22, 19, 13, 5), (32, 25, 34, 15, 11)]:
            field = result["field", "raw", q]
            self.assertEqual((removed, losses), (field["scrape_lost"], field["hit_lost"]))
            self.assertEqual((fewer, both), (field["fewer_scrape"], field["fewer_scrape_loses_hit"]))

    def test_requires_each_condition_once(self):
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            audit(self.rows[:-1])
        with self.assertRaisesRegex(ValueError, "Repeated"):
            audit(self.rows + self.rows[:1])

    def test_pairs_have_identical_targets(self):
        self.rows[1]["hit"] = str(int(self.rows[1]["hit"]) + 1)
        with self.assertRaisesRegex(ValueError, "annotations"):
            audit(self.rows)

    def test_inconsistent_retained_or_joint_counts(self):
        self.rows[0]["fewer_scrape_preserves_hits"] = "1"
        with self.assertRaisesRegex(ValueError, "tradeoff"):
            audit(self.rows)
        self.rows[0]["hit_retimed"] = "9999"
        with self.assertRaisesRegex(ValueError, "retained"):
            audit(self.rows)

    def test_nearby_indoor_targets_and_extra(self):
        marks = [(1, "scratch"), (1.03, "hit")]
        pair = ([1, 1.004, 1.01], [1])
        indoor = scored(marks, pair, True)
        raw = scored(marks, pair, False)
        self.assertEqual(1, indoor["usual_outside_or_repeat"])
        self.assertEqual(1, indoor["fewer_scrape_preserves_hits"])
        self.assertEqual(1, raw["hit_lost"])
        self.assertEqual(0, raw["fewer_scrape"])

    def test_count_tie_does_not_hide_substitution(self):
        pair = ([1.0, 3.0], [1.001, 2.0])
        result = scored([(1, "hit"), (2, "hit"), (3, "hit")], pair, False)
        self.assertEqual([1, 1, 1], [result["hit_"+k] for k in ("retimed", "lost", "new")])
