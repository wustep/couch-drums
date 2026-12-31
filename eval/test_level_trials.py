"""The level experiment must use the same contacts and calibration for both settings."""
from pathlib import Path
import unittest

from level_trials import COUNTS, DIRECTIONS, baseline, key, paired
from round13 import read


class LevelTrialTests(unittest.TestCase):
    def test_cannot_credit_a_different_guide_input_or_contact_set(self):
        row = baseline(32)[0]
        for column in ("accepted", "profiles", "input_sha256", "expected", "groups", "chords", "singles"):
            with self.subTest(column=column), self.assertRaisesRegex(ValueError, "Changed"):
                list(paired([row], [dict(row, **{column: "edited"})], 32, "lower"))
        for invalid in ([], [row, row], [dict(row, lag_ms=999)]):
            with self.assertRaisesRegex(ValueError, "Missing or duplicate"):
                list(paired([row], invalid, 32, "lower"))

    def test_all_temporal_and_zone_counts_are_paired(self):
        for q in (32, 64):
            before = {key(r): r for r in baseline(q)}
            self.assertEqual(len(before), 78)
            pending = {(d, k) for d in DIRECTIONS for k in before}
            for row in read(Path(f"eval/r25/paired{q}.csv")):
                condition = key(row)
                pending.remove((row["sensitivity"], condition))
                self.assertEqual(int(row["quantum"]), q)
                ref = before[condition]
                for column in COUNTS:
                    self.assertEqual(row["saved_"+column], ref[column])
                self.assertEqual(row["saved_trace"], ref["trace_sha256"])
                self.assertRegex(row["trial_trace"], r"^[0-9a-f]{64}$")
                for column in ("expected", "chords"):
                    self.assertEqual(row["trial_"+column], ref[column])
                n = {c: int(row["trial_"+c]) for c in COUNTS}
                self.assertTrue(0 <= n["correct"] <= n["matched"] <= min(n["detected"], n["expected"]))
                self.assertTrue(0 <= n["complete"] <= n["chords"])
                self.assertTrue(0 <= n["onsets_matched"] <= min(int(ref["groups"]), n["triggers"]))
            self.assertFalse(pending)

    def test_every_indoor_extra_is_accounted_for(self):
        for q in (32, 64):
            play = {(r["sensitivity"], r["scene"]): r for r in read(Path(f"eval/r25/paired{q}.csv"))
                    if r["dataset"] in ("all", "confirm") and r["mode"] == "vision"}
            self.assertEqual(len(play), 30)
            for row in read(Path(f"eval/r25/rooms{q}.csv")):
                ref = play.pop((row["sensitivity"], row["scene"]))
                self.assertEqual(int(row["quantum"]), q)
                self.assertEqual((row["hit"], row["correct"], row["emitted"], row["expected"]),
                                 (ref["trial_matched"], ref["trial_correct"], ref["trial_detected"], ref["trial_expected"]))
                self.assertEqual(sum(int(row[k]) for k in ("hit", "other", "scrape", "bounce", "unknown")),
                                 int(row["emitted"]))
            self.assertFalse(play)
