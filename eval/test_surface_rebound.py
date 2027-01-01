"""Audit the two-pad crossing guard ledgers without access to private recordings."""
from itertools import product
from pathlib import Path
import unittest

from round13 import LAGS, read
from surface_rebound import audit


ROOT = Path("eval/r31")


class ReboundReplayTests(unittest.TestCase):
    def test_reference_onsets_and_scores_across_all_schedules(self):
        rows = read(ROOT/"surface.csv")
        audit(rows)
        for r in rows:
            self.assertEqual(len(r["old_trace"]), 64)
            self.assertEqual(len(r["new_trace"]), 64)
            if r["mode"] != "assisted":
                self.assertEqual(r["old_trace"], r["new_trace"])
                for field in ("matched", "before", "after", "fixed", "spoiled"):
                    self.assertEqual(r[field], r["played_"+field])
        for q, fixes in (("64", 3), ("32", 1)):
            variable = [r for r in rows if r["quantum"] == q and r["pattern"] != "constant"]
            for prefix in ("", "played_"):
                self.assertEqual(sum(int(r[prefix+"spoiled"]) for r in variable), 0)
                self.assertEqual(sum(int(r[prefix+"fixed"]) for r in variable), 18 if q == "64" else 8)
            native = [r for r in rows if r["quantum"] == q and r["lag_ms"] == "0"
                      and r["pattern"] == "constant"]
            changed = [r for r in native if int(r["rerouted"])]
            self.assertEqual([(r["scene"], r["mode"], int(r["fixed"]), int(r["spoiled"])) for r in changed],
                             [("board-edges", "assisted", fixes, 0)])

    def test_stale_or_missing_pairs_do_not_pass_the_audit(self):
        rows = read(ROOT/"surface.csv")
        for bad in (rows[1:], [*rows, rows[0]], [dict(rows[0], after="0"), *rows[1:]],
                    [dict(rows[0], old_trace="0"*64), *rows[1:]]):
            with self.assertRaises(ValueError):
                audit(bad)

    def generated(self, path, inputs):
        rows = read(path)
        expected = {(r["scene"], str(q), str(ms)): int(r["expected"])
                    for r, q, ms in product(inputs, (64, 32), LAGS)}
        checks = {}
        for r in rows:
            key = r["scene"], r["q"], r["ms"]
            self.assertEqual(int(r["expected"]), expected.pop(key))
            for mode in ("vision", "assisted"):
                before, after, fixed, spoiled, changed = (int(r[mode+"_"+field]) for field in
                                                         ("old", "candidate", "fixed", "spoiled", "changes"))
                self.assertEqual(after, before+fixed-spoiled)
                self.assertTrue(0 <= fixed+spoiled <= changed <= int(r["emitted"]))
                self.assertEqual(changed == 0, r[mode+"_old_digest"] == r[mode+"_new_digest"])
                if int(r["ms"]) >= 50:
                    self.assertEqual(changed, 0)
            checks[key] = tuple(r[k] for k in ("accepted", "expected", "emitted", "matched", "chords", "complete",
                                               "vision_candidate", "vision_new_digest", "assisted_candidate",
                                               "assisted_new_digest", "played_candidate"))
        self.assertFalse(expected)
        return rows, checks

    def test_frozen_stress_sets_match_both_predecessors_on_the_same_targets(self):
        for family, count, notes in (("rebound", 15, 540), ("window", 20, 960)):
            inputs = read(ROOT/f"{family}-frozen.csv")
            self.assertEqual(len({r["sha256"] for r in inputs}), count)
            self.assertEqual(sum(int(r["expected"]) for r in inputs), notes)
            _, previous = self.generated(ROOT/f"{family}-vs29.csv", inputs)
            rows, recent = self.generated(ROOT/f"{family}-vs30.csv", inputs)
            self.assertEqual(previous, recent)
            for q in ("64", "32"):
                for ms in ("0", "30"):
                    group = [r for r in rows if r["q"] == q and r["ms"] == ms]
                    # The slower, delayed repeat that got worse is part of the result.
                    counts = tuple(sum(int(r[k]) for r in group) for k in
                                   ("vision_fixed", "vision_spoiled", "assisted_fixed", "assisted_spoiled"))
                    expected = {("rebound", "0"): (7, 0, 0, 0), ("rebound", "30"): (23, 0, 9, 0),
                                ("window", "0"): (15, 0, 7, 0), ("window", "30"): (14, 1, 6, 0)}
                    self.assertEqual(counts, expected[family, ms])

    def test_original_pair_exercises_still_match_the_frozen_traces(self):
        prev = Path("eval/r30")
        inputs = read(prev/"two-frozen.csv")
        rows, current = self.generated(ROOT/"standard.csv", inputs)
        _, saved = self.generated(prev/"two-paired.csv", inputs)
        self.assertEqual(current, saved)
        self.assertTrue(all(r["vision_changes"] == r["assisted_changes"] == "0" for r in rows))


if __name__ == "__main__":
    unittest.main()
