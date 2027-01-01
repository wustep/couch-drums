"""Aggregate and synthetic checks, independent of local exercise media."""
from collections import Counter
from itertools import product
from pathlib import Path
import unittest

from pair_orders import compare, windows
from pair_replay import verify_selection
from round13 import LAGS, read

ROOT = Path("eval/r35")


class PairOrderTests(unittest.TestCase):
    def test_cost_of_requiring_evidence_on_both_kinds_of_transition(self):
        # A set bit means the requested pad was correct. Consider all
        # ordinary and earlier choices after a qualifying first check.
        order = "ABABAABB"

        def mask(indices):
            return sum(1 << i for i in indices)

        pads = [mask(i for i, zone in enumerate(order) if zone == side) for side in "AB"]
        repeats = mask(i for i in range(1, 8) if order[i-1] == order[i])
        switches = mask(range(1, 8)) ^ repeats
        outcomes = Counter()
        for old, new in product(range(256), repeat=2):
            def gain(subset):
                return (subset & new).bit_count() - (subset & old).bit_count()
            if any((new & side).bit_count() < 3 or gain(side) <= 0 for side in pads):
                continue
            smaller = min(gain(repeats), gain(switches))
            if smaller <= 0:
                outcomes["flat" if smaller == 0 else "loss"] += 1
            else:
                outcomes["keep"] += 1
                self.assertFalse(repeats & old & ~new)
                if switches & old & ~new:
                    outcomes["kept_with_a_switch_loss"] += 1
        self.assertEqual(outcomes, dict(keep=2105, flat=1132, loss=244, kept_with_a_switch_loss=680))

    def test_windows_preserve_the_requested_order_and_the_mic_clock(self):
        for pattern in ("ABABAABB", "BABABBAA"):
            marks = [dict(zone=z, time=i*.8) for i, z in enumerate(pattern)]
            order, support = windows(marks)
            self.assertEqual(list(order.values()), ["other", "switch", "switch", "switch",
                                                    "switch", "repeat", "switch", "repeat"])
            self.assertEqual(support, dict(runs=1, ABABABAB=0, ABABAABB=1, cadence=1))
            self.assertEqual(windows([dict(m, time=m["time"]/4) for m in marks])[1]["cadence"], 0)
            order, support = windows(marks+[dict(zone=pattern[2], time=marks[3]["time"])])
            self.assertEqual(support["runs"], 0)
            self.assertEqual(list(order.values())[3:5], ["other", "other"])

    def test_a_missed_target_does_not_change_the_next_requested_transition(self):
        marks = [dict(time=i, zone=z) for i, z in enumerate("AABBA")]
        notes = [dict(time=i, zone="A", velocity=70) for i in (0, 1, 3, 4)]
        changed = [dict(n, zone="B") if n["time"] in (1, 3) else n.copy() for n in notes]
        review = dict(corrected=3, fixed=1, spoiled=1)
        row = compare(marks, windows(marks)[0], notes, changed, review)
        self.assertEqual((row["repeat_targets"], row["repeat_fixed"], row["repeat_spoiled"]), (2, 1, 1))
        self.assertEqual((row["switch_targets"], row["switch_matched"]), (2, 1))
        changed[-1]["time"] += .001
        with self.assertRaises(ValueError):
            compare(marks, windows(marks)[0], notes, changed, review)

    def test_frozen_grid_and_motion_support(self):
        rows = read(ROOT/"orders.csv")
        support = read(ROOT/"order-support.csv")
        names = {(r["family"], r["scene"]) for r in support}
        self.assertEqual(len(names), len(support))
        self.assertEqual(Counter(g for g, _ in names),
                         dict(private=9, standard=15, rebound=15, window=20, sticking=24))
        self.assertTrue(all(r["cadence"] == r["guide_cadence"] == "0" for r in support))
        left = {(group, name, q, ms) for (group, name), q, ms in product(names, (64, 32), LAGS)}
        for row in rows:
            left.remove((row["family"], row["scene"], int(row["q"]), int(row["ms"])))
            verify_selection(row, row["accepted"])
            taps = sum(map(int, row["used"].split("|")))
            self.assertEqual(int(row["prefix_repeats"])+int(row["prefix_switches"]), max(0, taps-1))
            for k in ("targets", "matched", "ordinary", "earlier", "fixed", "spoiled"):
                self.assertEqual(sum(int(row[g+"_"+k]) for g in ("repeat", "switch", "other")),
                                 int(row["expected" if k == "targets" else k]))
            self.assertEqual(int(row["earlier"])-int(row["ordinary"]), int(row["fixed"])-int(row["spoiled"]))
            if row["shift"] == "0":
                self.assertEqual((row["fixed"], row["spoiled"], row["rerouted"]), ("0", "0", "0"))
        self.assertFalse(left)

    def test_enough_guide_taps_do_not_imply_a_correction_or_a_gain(self):
        rows = read(ROOT/"orders.csv")
        for q in ("32", "64"):
            for private, expected in ((True, (28, 5, 5, 1)), (False, (296, 37, 4, 1))):
                cases = [r for r in rows if r["q"] == q and (r["family"] == "private") == private]
                ready = [r for r in cases if r["eligible"] == "1"]
                reversed_ = [r for r in ready if min(map(int, r["reversed"].split("|"))) >= 3]
                earlier = [r for r in reversed_ if int(r["shift"])]
                losses = [r for r in earlier if int(r["spoiled"]) > int(r["fixed"])]
                self.assertEqual(tuple(map(len, (ready, reversed_, earlier, losses))), expected)
                self.assertTrue(any(int(r["repeat_spoiled"]) > int(r["repeat_fixed"])
                                    and int(r["switch_fixed"]) > int(r["switch_spoiled"]) for r in earlier))


if __name__ == "__main__":
    unittest.main()
