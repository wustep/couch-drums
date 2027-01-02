from pathlib import Path
import unittest

from clap_timing import ARMS, LEDGER, total, usable
from round13 import read


class ClapTiming(unittest.TestCase):
    def setUp(self):
        self.rows = read(LEDGER)
        self.real = [r for r in self.rows if r["kind"] == "real"]

    def test_automatic_arm_matches_round_47(self):
        budget = {(r["scene"], r["quantum"]): r for r in read(Path("eval/r47/budget.csv"))}
        still = {(r["scene"], r["quantum"]): r for r in self.real if r["lag_ms"] == "0"}
        self.assertEqual(still.keys(), budget.keys())
        for key, r in still.items():
            self.assertEqual((r["targets"], r["auto_right"]), (budget[key]["targets"], budget[key]["correct"]))

    def test_arms_hear_the_same_notes(self):
        # Camera delay changes the pad, never what the mic heard.
        for r in usable(self.real):
            self.assertEqual(len({(r[arm+"_heard"], r[arm+"_extra"]) for arm in ARMS}), 1)

    def test_claps_never_gain_more_than_two_real_notes(self):
        gains = [total([r], "claps_right")-total([r], "auto_right") for r in usable(self.real)]
        self.assertEqual((len(gains), min(gains), max(gains)), (68, -9, 2))


if __name__ == "__main__":
    unittest.main()
