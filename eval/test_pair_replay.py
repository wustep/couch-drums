"""Check the two-pad replay tables without reading private media."""
from math import comb
from pathlib import Path
import unittest

import holdout
from camera_timing import references
from pair_replay import verify_selection
from round13 import LAGS, VERSIONS, read
from wood_replay import WOOD

ROOT = Path("eval/r28")


class PairReplayTests(unittest.TestCase):
    def test_frozen_wood_comparison_includes_main_and_architecture_change(self):
        for q in (32, 64):
            rows = read(ROOT/f"wood{q}.csv")
            holdout.audit(rows, WOOD, VERSIONS if q == 64 else ("default", "ensemble"))
            for ms in LAGS:
                self.assertEqual(len({r["trace_sha256"] for r in rows if int(r["lag_ms"]) == ms}), 1)

    def test_all_conditions_are_paired_and_conserve_notes(self):
        for q in (32, 64):
            refs = references(q)
            for r in read(ROOT/f"wood{q}.csv"):
                if r["version"] == "default":
                    refs[WOOD.dataset, WOOD.scene, "vision", "default", int(r["lag_ms"])] = r
            previous = read(Path(f"eval/r27/timing{q}.csv")) + read(ROOT/f"timingWood{q}.csv")
            prior = {(r["dataset"], r["scene"], r["lag_ms"]): r for r in previous}
            self.assertEqual(len(prior), 51)
            for name, size in (("pair", 32), ("wood-pair", 4), ("rooms", 15)):
                rows = read(ROOT/f"{name}{q}.csv")
                self.assertEqual(len(rows), size)
                for r in rows:
                    key = r["dataset"], r["scene"], r["lag_ms"]
                    ref = refs.pop((*key[:2], "vision", "default", int(key[2])))
                    past = prior.pop(key)
                    self.assertEqual(int(r["quantum"]), q)
                    for field, base in (("vision_trace", "trace_sha256"), ("accepted", "accepted"),
                                        ("original", "correct"), ("emitted", "detected"),
                                        ("matched", "matched"), ("expected", "expected")):
                        self.assertEqual(r[field], ref[base])
                    self.assertEqual(past["vision_trace"], r["vision_trace"])
                    for field in ("shift", "corrected"):
                        self.assertEqual(r["prior_"+field], past[field])
                    verify_selection(r, r["accepted"])
                    fixed, spoiled, changed, matched, before, after = (
                        int(r[k]) for k in ("fixed", "spoiled", "rerouted", "matched", "original", "corrected"))
                    self.assertTrue(0 <= spoiled <= before <= matched)
                    self.assertTrue(0 <= fixed <= matched - before)
                    self.assertTrue(fixed + spoiled <= changed <= int(r["emitted"]))
                    self.assertEqual(before + fixed - spoiled, after)
                    if r["shift"] == "0":
                        self.assertEqual(changed, 0)
            self.assertFalse(prior or refs)

    def test_a_missing_or_tied_vote_is_not_a_reversal(self):
        base = dict(used="4|4", eligible="1", reversed="4|3", frame_0="0|1", frame_1="4|3",
                    frame_2="3|4", frame_3="4|2", shift="1")
        verify_selection(base, "5|6")
        for k, value in (("eligible", "0"), ("frame_0", "1|1"), ("frame_3", "4|4"),
                         ("reversed", "4|2"), ("used", "4|3"), ("shift", "2")):
            with self.subTest(k=k), self.assertRaises(ValueError):
                verify_selection(dict(base, **{k:value}), "5|6")
        verify_selection(dict(base, shift="0", reversed="4|2"), "5|6")

    def test_equal_guides_choose_identical_timing_before_play(self):
        for q in (32, 64):
            rows = read(ROOT/f"pair{q}.csv")
            for ms in LAGS:
                pair = [r for r in rows if r["dataset"] in ("paper", "return") and int(r["lag_ms"]) == ms]
                self.assertEqual(len(pair), 2)
                for field in ("accepted", "eligible", "used", "reversed", "frame_0", "frame_1",
                              "frame_2", "frame_3", "shift"):
                    self.assertEqual(pair[0][field], pair[1][field])

    def test_guide_sensitivity_includes_every_subset(self):
        for q in (32, 64):
            rows = read(ROOT/f"subsets{q}.csv")
            self.assertEqual(sum(int(r["selections"]) for r in rows), comb(6, 4)**2)
            self.assertEqual({int(r["shift"]): int(r["selections"]) for r in rows}, {0:165, 1:12, 2:48})
            self.assertTrue(all(int(r["quantum"]) == q and int(r["emitted"]) == 31 for r in rows))
            self.assertEqual([int(r["correct"]) for r in rows], [12, 23, 23])


if __name__ == "__main__":
    unittest.main()
