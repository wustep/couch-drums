"""Audit the frozen timing comparisons without opening a private recording."""
from pathlib import Path
import unittest

import numpy as np

from camera_timing import RETURN, audit, choose, measure, movement, timing
from round13 import read
from surface_comparison import digest


class CameraTimingTests(unittest.TestCase):
    def test_earlier_frame_requires_evidence_from_both_pads(self):
        good = [[0, 1], [3, 4], [4, 6], [4, 6]]
        self.assertEqual(choose([4, 6], good), 2)
        self.assertEqual(choose([4, 6], [[0, 1], [3, 6], [4, 5], [4, 4]]), 2)
        self.assertEqual(choose([3, 6], good), 0)
        self.assertEqual(choose([4, 6], [[0, 2], [4, 6]]), 0)
        self.assertEqual(choose([4, 6], [[0, 0], [2, 6], [4, 4]]), 0)
        self.assertEqual(choose([4, 6, 6], good), 0)

    def test_no_future_or_stale_frame_can_vote(self):
        clocks = np.array([0, .04, .08, .12, .4, .44])
        _, _, vote = timing(lambda i: i, clocks, [[], []])
        self.assertIsNone(vote(-.1, 0))
        self.assertIsNone(vote(.01, 0))
        self.assertEqual(vote(.08, 0), 2)
        self.assertEqual(vote(.1199, 0), 2)
        self.assertEqual(vote(.12, 2), 1)
        self.assertIsNone(vote(.28, 0))
        self.assertIsNone(vote(.40, 0))
        self.assertIsNone(vote(.40, 1))
        self.assertIsNone(vote(.40, 2))

    def test_equal_motion_and_nine_level_changes_abstain(self):
        frames = np.zeros((5, 4, 4), dtype="u1")
        frames[1, :, :2] = 9
        frames[2, :, 2:] = 50
        frames[3, :, :2] = 50
        frames[4, :, :2] = 180
        zones = [{"rect": [0, 0, .5, 1]}, {"polygon": [[.5, 0], [1, 0], [1, 1], [.5, 1]]}]
        side = movement(frames, zones)
        self.assertIsNone(side(0))
        self.assertIsNone(side(1))
        self.assertEqual(side(2), 1)
        self.assertIsNone(side(3))
        self.assertEqual(side(4), 0)

    def test_two_simultaneous_voices_stay_intact(self):
        notes = [dict(time=1.6, zone="b"), dict(time=1.6, zone="a")]
        ref = dict(dataset="test", scene="two", lag_ms=0, trace_sha256=digest(notes),
                   accepted="4|4", expected=1, detected=2, matched=1, correct=1)
        clocks = np.arange(48)/25
        guides = [[.081, .241, .401, .561], [.161, .321, .481, .641]]
        # The guide has the wrong side at every deadline, and the right side one frame earlier.
        row = measure(ref, 64, guides, clocks, lambda i: int(i % 4 in (2, 3)),
                      [{"id": "a"}, {"id": "b"}], notes, [(1.6, "a")])
        self.assertGreater(row["shift"], 0)
        self.assertEqual(row["rerouted"], 0)
        self.assertEqual(row["corrected"], 1)

    def test_ledgers_include_all_clips_and_indoor_controls(self):
        for q in (32, 64):
            rows = read(Path(f"eval/r27/timing{q}.csv"))
            audit(rows, q)
            self.assertEqual(len(rows), 47)
            self.assertEqual({(r["dataset"], int(r["lag_ms"])) for r in rows if int(r["shift"])},
                             {(part, ms) for part in ("paper", "return") for ms in (0, 30)})
            later = read(RETURN.ledger.with_name(f"return{q}.csv"))
            for ms in {r["lag_ms"] for r in later}:
                self.assertEqual(len({r["trace_sha256"] for r in later if r["lag_ms"] == ms}), 1)

    def test_reject_changed_guides_or_unpaired_claims(self):
        rows = read(Path("eval/r27/timing64.csv"))
        for k in ("frame_0", "frame_1", "shift", "scene", "accepted", "corrected", "vision_trace", "rerouted"):
            with self.subTest(key=k), self.assertRaises(ValueError):
                audit([dict(rows[0], **{k: "999"}), *rows[1:]], 64)
        for changed in (rows[:-1], rows + rows[:1]):
            with self.assertRaises(ValueError):
                audit(changed, 64)


class AuxiliaryStudyTests(unittest.TestCase):
    def test_other_real_recordings_do_not_validate_the_acoustic_rank_change(self):
        rows = read(Path("eval/r27/history.csv"))
        self.assertEqual((len(rows), len({r["session"] for r in rows})), (29, 15))
        self.assertTrue(all(r["assisted"] == r["candidate"] and r["changed_routes"] == "0" for r in rows))
        self.assertEqual(sum(int(r["targets"]) for r in rows), 791)
        self.assertEqual(sum(int(r["changed_margins"]) for r in rows), 116)

    def test_handling_enrollment_only_scores_after_the_examples(self):
        for q in ("32", "64"):
            rows = [r for r in read(Path("eval/r27/handling.csv")) if r["q"] == q]
            self.assertEqual(len(rows), 9)
            self.assertEqual(sum(int(r["expected"]) for r in rows), 32)
            self.assertEqual(sum(int(r["scrape"]) for r in rows), 27)
            self.assertEqual(sum(int(r["enabled"]) for r in rows), 1)
            for r in rows:
                self.assertTrue(all(int(r[k]) == 0 for k in r if k.endswith("Lost")))

    def test_rejected_direction_trial_is_paired_with_the_original_scorer(self):
        from surface_comparison import baseline
        refs = {q: baseline(q) for q in (32, 64)}
        seen = set()
        for r in read(Path("eval/r27/opposing.csv")):
            q = int(r["quantum"])
            key = r["dataset"], r["scene"], r["mode"], "default", int(r["lag_ms"])
            self.assertNotIn((q, key), seen)
            seen.add((q, key))
            ref = refs[q][key]
            self.assertEqual((r["expected"], r["emitted"], r["original"]),
                             (ref["expected"], ref["detected"], ref["correct"]))
            if r["same_trace"] == "1":
                self.assertEqual(r["original"], r["candidate"])
        self.assertEqual(len(seen), 106)
