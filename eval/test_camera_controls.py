"""Audit the extra room pairs, including changes concealed by pooled scores."""
from collections import Counter
from pathlib import Path
import unittest

from camera_controls import paired, select
from check_replay import compare
from round13 import read


class CameraControlsTests(unittest.TestCase):
    def test_rejects_mismatched_guides_and_preserves_tied_score_changes(self):
        source = dict(scene="test", mode="vision", expected=2, accepted="6|6", quantum=64,
                      lookahead_ms=0, lag_ms=0, detected=2, matched=2, correct=1, playback_correct=1)
        header = b"kind,time,reference,prediction,crossing\n"
        before = ([source], header + b"zone,1,a,b,1.003")
        after = ([dict(source)], header + b"zone,2,a,b,2.003")
        row, = paired("fixed", before, after)
        self.assertEqual((row["same_scores"], row["same_errors"]), (1, 0))
        self.assertEqual((row["removed_errors"], row["new_errors"]), (1, 1))
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            list(paired("fixed", before, ([dict(source, accepted="6|4")], header)))

    def test_both_paths_on_all_disjoint_scenes(self):
        rooms = select()
        self.assertEqual(Counter(part for part, _, _ in rooms), dict(fixed=14, blind=15))
        expected = {(part, name, mode) for part, name, _ in rooms for mode in ("vision", "assisted")}
        pairs = read(Path("eval/r22/rooms.csv"))
        for r in pairs:
            expected.remove((r["split"], r["scene"], r["mode"]))
            self.assertEqual(r["same_scores"], "1")
            for key in ("matched", "detected", "correct", "playback_correct"):
                self.assertEqual(r["before_"+key], r["after_"+key])
        self.assertFalse(expected)
        swaps = [(r["scene"], r["removed_errors"], r["new_errors"]) for r in pairs if r["same_errors"] == "0"]
        self.assertEqual(swaps, [("take05", "1", "1")])

    def test_r22_changes_only_learned_single_assignments_in_paired_ledger(self):
        before = [r for r in read(Path("eval/r13/scores.csv")) if r["version"] in {"default", "ensemble"}]
        after = read(Path("eval/r22/scores.csv"))
        changes = compare(before, after)
        self.assertEqual(Counter(key[0] for key in changes), dict(private=5, synthetic=8))
        for (_, _, _, _, version), fields in changes.items():
            self.assertEqual(version, "default")
            self.assertIn("trace_sha256", fields)
            self.assertTrue(set(fields) <= {"correct", "single_correct", "wrong", "precision", "recall", "f1",
                                               "trace_sha256", "zones", "playback_correct"})
        swaps = read(Path("eval/r22/swaps.csv"))
        self.assertEqual({(r["part"], r["scene"], "vision", r["lag_ms"], "default") for r in swaps},
                         set(changes))
        for row in swaps:
            self.assertEqual(int(row["gains"])-int(row["losses"]),
                             int(row["candidate_correct"])-int(row["base_correct"]))
        for dataset, deltas in [("private", [3, 2, 0, 0]), ("synthetic", [7, 2, 5, -1])]:
            def total(rows, lag):
                return sum(int(r["correct"]) for r in rows if r["dataset"] == dataset
                           and r["lag_ms"] == str(lag) and r["version"] == "default")
            self.assertEqual([total(after, ms)-total(before, ms) for ms in (0, 30, 50, 80)], deltas)
