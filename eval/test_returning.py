"""Retain the repeated-hit controls and all unchanged outcomes from each generated family."""
from collections import Counter
from itertools import product
from pathlib import Path
import unittest

from round13 import LAGS, read
import sticking_pairs
import window_pairs


ROOT = Path("eval/r33")


def key(r):
    return r["scene"], int(r["q"]), int(r["ms"])


class ReturningHandTests(unittest.TestCase):
    def test_prior_assignments_reproduced_before_testing_the_change(self):
        for name, previous, manifest in (("standard", "standard", "r30/two"), ("rebound", "rebound-vs30", "r31/rebound"),
                                         ("window", "window-vs30", "r31/window")):
            old = {key(r): r for r in read(Path("eval/r31")/(previous+".csv"))}
            rows = read(ROOT/(name+".csv"))
            self.verify(rows, read(Path("eval")/(manifest+"-frozen.csv")))
            for r in rows:
                ref = old.pop(key(r))
                for mode in ("vision", "assisted"):
                    self.assertEqual(r[mode+"_old_digest"], ref[mode+"_new_digest"])
                    if name != "window":
                        self.assertEqual(r[mode+"_changes"], "0")
            self.assertFalse(old)

    def test_each_new_performance_contributes_both_versions(self):
        inputs = read(ROOT/"sticking-frozen.csv")
        self.assertEqual(len(inputs), 24)
        self.assertEqual(Counter(r["scene"].rsplit("-", 1)[1] for r in inputs), {"free": 12, "mark": 12})
        paired = {r["scene"] for r in inputs}
        for r in inputs:
            take = r["scene"].rsplit("-", 1)[0]
            self.assertTrue({take+"-free", take+"-mark"} <= paired)
        self.verify(read(ROOT/"sticking.csv"), inputs)

    def test_changes_are_repeats_and_count_paired_renders_once(self):
        for family, inputs, source in (("window", Path("eval/r31/window-frozen.csv"), window_pairs),
                                       ("sticking", ROOT/"sticking-frozen.csv", sticking_pairs)):
            performances = {}
            for i, row in enumerate(read(inputs)):
                room, _, _, hits, gestures, cut, _ = source.choreography(i)
                self.assertEqual(int(row["fps"]), room.fps)
                performances[row["scene"]] = [s.limb for s in hits if s.time >= cut]
                if family == "sticking":
                    # Only the non-contact gestures after the guide may differ.
                    control = (room, hits, cut, [s for s in gestures if s.time < cut])
                    if i % 2 == 0:
                        first = control
                    else:
                        self.assertEqual(control, first)
            expected = Counter()
            for row in read(ROOT/(family+".csv")):
                for mode in ("vision", "assisted"):
                    for outcome in ("fixed", "spoiled"):
                        expected[key(row), mode, outcome] = int(row[mode+"_"+outcome])
            observed = Counter()
            unique = set()
            native = {32: set(), 64: set()}
            for row in read(ROOT/(family+"-cues.csv")):
                scene, q, ms = key(row)
                i = int(row["cue"])-1
                mode, outcome = row["mode"], row["outcome"]
                entry = key(row), mode, outcome
                self.assertNotIn((entry, i), unique)
                unique.add((entry, i))
                observed[entry] += 1
                self.assertTrue(0 < i < 48 and i % 12 != 0)
                self.assertEqual(performances[scene][i-1], performances[scene][i])
                if ms == 0 and mode == "vision" and family == "sticking":
                    native[q].add((scene.rsplit("-", 1)[0], i))
            self.assertEqual(observed, expected)
            if family == "sticking":
                self.assertEqual(native[64], native[32])
                self.assertEqual(len(native[64]), 12)
                self.assertEqual(len({name for name, _ in native[64]}), 5)

    def verify(self, rows, inputs):
        expected = {(r["scene"], q, ms): r for r, q, ms in product(inputs, (64, 32), LAGS)}
        self.assertEqual(len(expected), len(inputs)*8)
        for row in rows:
            src = expected.pop(key(row))
            self.assertEqual(row["expected"], src["expected"])
            for mode in ("vision", "assisted"):
                before, after, fixed, spoiled, changes = [int(row[mode+"_"+f]) for f in
                                                          ("old", "candidate", "fixed", "spoiled", "changes")]
                self.assertEqual(spoiled, 0)
                self.assertEqual(after, before+fixed)
                self.assertTrue(0 <= fixed <= changes <= int(row["emitted"]))
                self.assertEqual(row[mode+"_old_digest"] == row[mode+"_new_digest"], changes == 0)
                if int(row["ms"]) >= 50 or 1/float(src["fps"]) < 0.030:
                    self.assertEqual(changes, 0)
            self.assertGreaterEqual(int(row["played_candidate"]), int(row["played_old"]))
        self.assertFalse(expected)

    def test_native_and_delayed_gains_are_separate(self):
        for family, native, late in (("window", (8, 2), (2, 1)), ("sticking", (18, 5), (11, 5))):
            rows = read(ROOT/(family+".csv"))
            for q in (32, 64):
                for ms, counts in ((0, native), (30, late)):
                    group = [r for r in rows if key(r)[1:] == (q, ms)]
                    self.assertEqual(tuple(sum(int(r[mode+"_fixed"]) for r in group)
                                           for mode in ("vision", "assisted")), counts)


if __name__ == "__main__":
    unittest.main()
