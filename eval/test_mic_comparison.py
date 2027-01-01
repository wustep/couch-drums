"""Exercise the actual input callback with generated samples and no audio devices."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

from mic_comparison import HIGH, LOW, QUANTA, compare, detector, score


class MicComparisonTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.run_comparison = detector(Path("Sources/DrumDSP"), Path(temp.name))

    def test_both_arms_inherit_ordinary_guard_before_switch_and_finish_partial_block(self):
        rate = 48000
        x = np.zeros(48003, dtype="f4")
        # The ordinary hit before the window suppresses an immediate rebound,
        # even when the trial threshold would have rejected the first hit.
        x[[4656, 4896, 12001, 24002, 48002]] = [.025, .05, .013, .025, .8]
        for q in QUANTA:
            for threshold, expected in ((LOW, [12001, 24002, 48002]), (HIGH, [48002])):
                with self.subTest(q=q, trial=threshold):
                    a, b = compare(self.run_comparison, x, rate, q, .1, len(x)/rate, threshold)
                    np.testing.assert_allclose(a*rate, [24002, 48002], atol=1e-9, rtol=0)
                    np.testing.assert_allclose(b*rate, expected, atol=1e-9, rtol=0)

    def test_lower_threshold_does_not_rewrite_prefix_or_include_end(self):
        rate = 48000
        x = np.zeros(14000, dtype="f4")
        x[[4656, 4896, 12000]] = [.013, .2, .8]
        for q in QUANTA:
            for events in compare(self.run_comparison, x, rate, q, .1, .25, LOW):
                np.testing.assert_allclose(events*rate, [4896], atol=1e-9, rtol=0)

    def test_each_stream_keeps_its_own_sample_offset_in_a_shared_block(self):
        rate = 48000
        x = np.zeros(14000, dtype="f4")
        x[[12001, 12004, 12007]] = [.012, .025, .08]
        for q in QUANTA:
            for threshold, expected in ((LOW, 12001), (HIGH, 12007)):
                a, b = compare(self.run_comparison, x, rate, q, .25, len(x)/rate, threshold)
                np.testing.assert_allclose(a*rate, [12004], atol=1e-9, rtol=0)
                np.testing.assert_allclose(b*rate, [expected], atol=1e-9, rtol=0)

    def test_equal_totals_can_hide_lost_and_new_matches(self):
        marks = [(.1, "hit"), (.2, "hit"), (.3, "scratch"), (.4, "None")]
        row = score(marks, [.1, .107, .3, .4], [.2, .205, .4, .55])
        self.assertEqual([row["hit_"+key] for key in ("usual", "trial", "new", "lost")], [1]*4)
        self.assertEqual((row["scrape_new"], row["scrape_lost"], row["other_trial"]), (0, 1, 1))
        self.assertEqual((row["usual_outside_or_repeat"], row["trial_outside_or_repeat"]), (1, 2))
