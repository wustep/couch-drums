"""Camera delivery clocks can be checked without a camera, app or private files."""
import unittest

from camera_freshness import association, measure, schedule


class CameraFreshnessTests(unittest.TestCase):
    def test_delivery_age_and_age_between_pictures_are_distinct(self):
        stamps, arrivals = schedule(28, 25, 0, 30, "constant", 0)
        data = measure(stamps, arrivals, 0.04, 1.04)
        self.assertAlmostEqual(data["receipt_ms"], 30)
        self.assertAlmostEqual(data["available_ms"], 50)
        self.assertAlmostEqual(data["longest_gap_ms"], 40)
        self.assertAlmostEqual(data["fps"], 25)
        del stamps[10], arrivals[10]
        gap = measure(stamps, arrivals, 0.04, 1.04)
        self.assertAlmostEqual(gap["receipt_ms"], 30)
        self.assertAlmostEqual(gap["available_ms"], 51.6)
        self.assertAlmostEqual(gap["longest_gap_ms"], 80)
        self.assertLess(gap["fps"], 25)

    def test_schedule_clamps_negative_delay_and_queues_after_a_stall(self):
        stamps, arrivals = schedule(100, 25, 0, 0, "stall", 0)
        self.assertEqual(stamps[1], arrivals[1])
        self.assertAlmostEqual(arrivals[13] - stamps[13], 0.057)
        self.assertAlmostEqual(arrivals[14] - arrivals[13], 0.001)
        kept, _ = schedule(100, 25, 0, 0, "skip", 5)
        self.assertNotIn(2/25, kept)
        self.assertIn(3/25, kept)

    def test_step_changes_only_after_guide_boundary(self):
        stamps, base = schedule(30, 20, 0.45, 30, "jitter", 5)
        _, shift = schedule(30, 20, 0.45, 30, "step", 5)
        for t, a, b in zip(stamps, base, shift, strict=True):
            self.assertAlmostEqual(b - a, 0.04 if t > 0.5 else 0)
        with self.assertRaises(ValueError):
            measure(stamps, base, 0, 1)

    def test_associations_center_within_each_exercise(self):
        cases = [dict(scene=name, lag_ms=lag, correct=start - lag, expected=50, age=delay + lag)
                 for name, start, delay in (("a", 50, 40), ("b", 12, 5)) for lag in (0, 10)]
        self.assertEqual(association(cases, "age"), -1)
        self.assertEqual(association(cases, "age", same_lag=True), "")


if __name__ == "__main__":
    unittest.main()
