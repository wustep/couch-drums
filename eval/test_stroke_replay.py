"""Check the Round 30 aggregate ledgers without access to the private inputs."""
from itertools import product
from pathlib import Path
import unittest

from check_replay import compare, current_scores
from pair_delivery import PATTERNS
from round13 import LAGS, read
from stroke_replay import STRESS, controls, paired
from two_pad_replay import outcomes

ROOT = Path("eval/r30")


class OpposingStrokeTests(unittest.TestCase):
    def test_changes_cannot_hide_a_trade_or_an_extra(self):
        old = [dict(time=t, velocity=80, zone="a") for t in (1, 2, 3)]
        new = [dict(r, zone="b") for r in old]
        labels = [(1, "a"), (2, "b")]
        result = paired(old, new, labels, 3, 2, 1, 1)
        self.assertEqual((result["fixed"], result["spoiled"], result["rerouted"]), (1, 1, 3))
        for update in (dict(time=1.002), dict(velocity=79)):
            with self.assertRaisesRegex(ValueError, "timing or velocity"):
                paired(old, [dict(new[0], **update), *new[1:]], labels, 3, 2, 1, 1)

    def test_simultaneous_voices_favor_the_matching_pad(self):
        chord = [dict(time=1, velocity=80, zone=z) for z in ("a", "b")]
        paired(chord, chord, [(1, "b")], 2, 1, 1, 1)
        with self.assertRaisesRegex(ValueError, "chord"):
            paired(chord, list(reversed(chord)), [(1, "b")], 2, 1, 1, 1)
        self.assertEqual(outcomes(chord, [dict(time=1, zone="b")]), (1, {(1, "b")}))
        self.assertEqual(outcomes(chord, chord), (2, {(1, "a"), (1, "b")}))

    def assert_grid(self, rows, fields, expected):
        keys = {tuple(r[k] for k in fields) for r in rows}
        self.assertEqual(len(rows), len(keys))
        self.assertEqual(keys, {tuple(map(str, key)) for key in expected})

    def assert_corrections(self, rows):
        for r in rows:
            n, m, a, b, f, s, c = (int(r[k]) for k in
                                    ("expected", "matched", "before", "after", "fixed", "spoiled", "rerouted"))
            self.assertTrue(0 <= s <= a <= m <= min(n, int(r["emitted"])))
            self.assertTrue(0 <= f <= m-a and f+s <= c <= int(r["emitted"]))
            self.assertEqual(a+f-s, b)
            self.assertEqual(s, 0)

    def test_fixed_delays_have_the_same_references_as_round_29(self):
        rows = read(ROOT/"fixed.csv")
        self.assert_corrections(rows)
        refs = {q:controls(q)[0] for q in (64, 32)}
        self.assert_grid(rows, ["quantum", "scene", "lag_ms", "mode"],
                         ((q, scene, ms, mode) for q in refs for scene, ms in refs[q]
                          for mode in ("vision", "assisted")))
        for r in rows:
            self.assertEqual(r["old_trace"] != r["new_trace"], int(r["rerouted"]) > 0)
            self.assertGreaterEqual(int(r["played_after"]), int(r["played_before"]))
            if r["mode"] == "vision":
                ref = refs[int(r["quantum"])][r["scene"], int(r["lag_ms"])]
                for k in ("accepted", "expected", "matched", "emitted"):
                    self.assertEqual(r[k], ref[k])
                self.assertEqual(r["before"], ref["original"])
                self.assertEqual(r["old_trace"], ref["vision_trace"])
        for q in refs:
            private = [r for r in rows if r["quantum"] == str(q) and r["lag_ms"] == "0"
                       and r["mode"] == "vision" and refs[q][r["scene"], 0]["dataset"] == "private"]
            self.assertEqual(sum(int(r["expected"]) for r in private), 160)
            self.assertEqual(sum(int(r["after"]) for r in private), 68 if q == 64 else 63)

    def test_reference_update_only_changes_one_visual_condition_per_size(self):
        for q, path in [(64, "r22/scores.csv"), (32, "r24/scores32.csv")]:
            updates = compare(read(Path("eval")/path), current_scores(q))
            self.assertEqual(set(updates), {("private", "board-edges", "vision", "0", "default")})
            self.assertEqual(set(next(iter(updates.values()))), {"correct", "single_correct", "precision", "recall",
                                                                   "f1", "wrong", "playback_correct", "zones", "trace_sha256"})

    def test_delivery_grid_covers_every_phase_on_the_same_notes(self):
        rows = read(ROOT/"delivery.csv")
        self.assert_corrections(rows)
        self.assert_grid(rows, ["quantum", "scene", "pattern", "phase", "lag_ms", "mode"],
                         ((q, name, pattern, phase, ms, mode)
                          for q, name, (pattern, phase), ms, mode in
                          product((64, 32), STRESS, PATTERNS, LAGS, ("vision", "earlier"))))
        fixed = {(r["quantum"], r["scene"], r["lag_ms"]): r for r in read(ROOT/"fixed.csv")
                 if r["mode"] == "vision"}
        for r in rows:
            if r["pattern"] == "constant" and r["mode"] == "vision":
                ref = fixed[r["quantum"], r["scene"], r["lag_ms"]]
                self.assertTrue(all(r[k] == ref[k] for k in r.keys() & ref.keys()))
            if r["scene"].startswith("paper-"):
                self.assertEqual(r["rerouted"], "0")

    def test_generated_ledger_keeps_all_three_families(self):
        inputs = read(ROOT/"two-frozen.csv")
        rows = read(ROOT/"two-paired.csv")
        self.assertEqual(len({r["sha256"] for r in inputs}), 15)
        self.assert_grid(rows, ["scene", "q", "ms"], product([r["scene"] for r in inputs], (64, 32), LAGS))
        for family, n in (("pair-", 270), ("adjacent-", 180), ("parallel-", 190)):
            self.assertEqual(sum(int(r["expected"]) for r in inputs if r["scene"].startswith(family)), n)
        for r in rows:
            for mode in ("vision", "assisted"):
                self.assertEqual(r[mode+"_changes"], "0")
                self.assertEqual(r[mode+"_old_digest"], r[mode+"_new_digest"])
                self.assertEqual(r[mode+"_old"], r[mode+"_candidate"])
            self.assertEqual(r["played_old"], r["played_candidate"])


if __name__ == "__main__":
    unittest.main()
