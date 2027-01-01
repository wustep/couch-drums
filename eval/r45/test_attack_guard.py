"""Run with python3 -B -m unittest discover -s eval/r45."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from attack_guard import EVAL, measure, mic, read
from check_scrapes import audit


class GuardTest(unittest.TestCase):
    def test_complete_paired_grid(self):
        totals = audit(read(EVAL / "r40/mic.csv"))
        pending = {(*key, level) for key in totals for level in (.009, .036)}
        for row in read(EVAL / "r45/guard.csv"):
            key = row["dataset"], row["mode"], int(row["q"])
            level = float(row["threshold"])
            pending.remove((*key, level))
            n = {k: int(v) for k, v in row.items() if k not in ("dataset", "mode", "threshold")}
            self.assertEqual(n["usual"], totals[key]["hit_usual"])
            if level == .036:
                self.assertEqual(n["trial"], totals[key]["hit_trial"])
            self.assertEqual(n["both"] + n["lost"], n["usual"])
            self.assertEqual(n["both"] + n["gained"], n["trial"])
            self.assertTrue(0 <= n["moved"] <= n["both"] <= n["taps"])
            self.assertTrue(n["wide_moved"] <= n["wide_both"] <= n["isolated"] <= n["taps"])
            self.assertLessEqual(n["early"] + n["late"], min(n["lost"], n["wide_moved"]))
        self.assertFalse(pending)

    def test_strict_shift_within_assignments(self):
        a = np.array([1., 2., 3.])
        b = a + np.array([.005, .0050000005, -.005001])
        c = measure([(t, "hit") for t in a], (a, b), 0, 4)
        self.assertEqual((c["both"], c["moved"], c["wide_moved"]), (3, 1, 1))

    def test_touching_and_incomplete_windows(self):
        a = np.array([.1, 1., 1.6, 2.7])
        c = measure([(t, "hit") for t in a], (a, a), 0, 3)
        self.assertEqual((c["both"], c["isolated"]), (4, 0))

    def test_later_crossing_and_earlier_extra(self):
        marks = [(1., "hit"), (1.12, "scratch"), (2., "hit"), (3., "hit")]
        a = np.array([1., 1.12, 2., 2.8])
        b = np.array([1.12, 1.9, 2., 3.])
        c = measure(marks, (a, b), 0, 4)
        self.assertEqual((c["wide_both"], c["wide_moved"], c["late"]), (3, 3, 1))
        self.assertEqual((c["still_present"], c["now_on_target"]), (1, 1))
        self.assertEqual((c["lost"], c["gained"], c["moved"]), (1, 1, 0))

    def test_same_mic_clip_both_trial_directions(self):
        # A quiet initial strike can be replaced by a stronger later
        # contact. Reversing the order tests an earlier extra instead.
        rate = 48000
        pcm = np.zeros(3*rate, dtype="f4")
        pcm[[rate, rate+5760, 2*rate-5760, 2*rate]] = [.027, .18, .013, .18]
        with TemporaryDirectory() as tmp:
            callback = mic.detector(Path("Sources/DrumDSP"), Path(tmp))
            for q in (64, 32):
                for trial in (.009, .036):
                    streams = mic.compare(callback, pcm, rate, q, 0, 3, trial)
                    c = measure([(1., "hit"), (2., "hit")], streams, 0, 3)
                    self.assertEqual(c["wide_both"], 2)
                    self.assertEqual(c["late"], int(trial == .036))
                    self.assertEqual(c["still_present"], int(trial == .009))
