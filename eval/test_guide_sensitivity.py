from pathlib import Path
import unittest

from guide_sensitivity import LEDGER, stuck, totals
from played_examples import UNFINISHED
from round13 import read


class GuideSensitivity(unittest.TestCase):
    def setUp(self):
        self.rows = read(LEDGER)

    def test_usual_arm_matches_round_47(self):
        budget = {(r["scene"], r["quantum"]): r for r in read(Path("eval/r47/budget.csv"))}
        real = [r for r in self.rows if r["kind"] == "real" and r["lag_ms"] == "0"]
        self.assertEqual({(r["scene"], r["quantum"]) for r in real}, set(budget))
        for r in real:
            ref = budget[r["scene"], r["quantum"]]
            self.assertEqual((r["targets"], r["correct"], int(r["heard"])),
                             (ref["targets"], ref["correct"], int(ref["correct"])+int(ref["wrong"])))

    def test_only_the_known_recordings_get_stuck(self):
        self.assertEqual({r["scene"] for r in self.rows if stuck(r["accepted"])}, set(UNFINISHED))

    def test_counts_are_consistent(self):
        keys = {(r["kind"], r["scene"], r["quantum"], r["lag_ms"]) for r in self.rows}
        self.assertEqual(len(keys), len(self.rows))
        for r in self.rows:
            n = totals([r])
            self.assertTrue(0 <= n["correct"] <= n["heard"] <= n["targets"])
            self.assertTrue(0 <= n["softer_correct"] <= n["softer_heard"] <= n["targets"])


if __name__ == "__main__":
    unittest.main()
