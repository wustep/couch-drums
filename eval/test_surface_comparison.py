"""Check acoustic routing against the published references without requiring any media."""
from pathlib import Path
import unittest

import holdout
from paper_replay import PAPER
from round13 import LAGS, VERSIONS, read
from surface_comparison import MODES, audit, baseline


def scores(q, stem="surface"):
    return read(Path(f"eval/r26/{stem}{q}.csv"))


class SurfaceComparisonTests(unittest.TestCase):
    def test_new_setup_has_its_own_frozen_frame_rate_and_archived_engines(self):
        for q, modes in ((64, VERSIONS), (32, MODES)):
            rows = scores(q, "paper")
            holdout.audit(rows, PAPER, modes)
            for delay in LAGS:
                subset = [r for r in rows if int(r["lag_ms"]) == delay]
                self.assertEqual(len({r["trace_sha256"] for r in subset}), 1)
            with self.assertRaises(ValueError):
                holdout.audit([dict(rows[0], fps=30), *rows[1:]], PAPER, modes)

    def test_real_and_generated_conditions_are_paired_in_both_modes(self):
        for q in (32, 64):
            rows = scores(q)
            self.assertEqual(len(rows), 134)
            audit(rows, baseline(q), q)
            self.assertEqual(sum(r["dataset"] == "synthetic" for r in rows), 40)
            self.assertEqual(sum(r["dataset"] == "private" for r in rows), 32)
            self.assertEqual(sum(r["dataset"] in ("all", "confirm") for r in rows), 30)
            self.assertTrue(all(r["active"] == "0" for r in rows if r["dataset"] in ("paper", "holdout")))
            self.assertTrue(any(r["correct"] != r["delayed_correct"] for r in rows))

    def test_missing_duplicate_or_edited_pairs_fail(self):
        rows = scores(64)
        refs = baseline(64)
        for invalid in (rows[:-1], rows + rows[:1], rows[:1] + rows[:-1]):
            with self.assertRaises(ValueError):
                audit(invalid, refs, 64)
        for key in ("vision", "expected", "visual_matched", "vision_trace", "assisted_trace", "quantum",
                    "active", "fixed", "spoiled", "rerouted", "delayed_correct", "complete"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                audit([dict(rows[0], **{key: "9999"}), *rows[1:]], refs, 64)

    def test_incomplete_guide_cannot_be_helped_or_delayed(self):
        rows = scores(32)
        i = next(i for i, r in enumerate(rows) if r["dataset"] == "paper")
        for k, value in (("rerouted", 1), ("delayed_correct", 1), ("emitted", 26)):
            with self.subTest(key=k), self.assertRaisesRegex(ValueError, "inactive"):
                audit([*rows[:i], dict(rows[i], **{k: value}), *rows[i+1:]], baseline(32), 32)

    def test_assisted_control_identity_is_independently_checked(self):
        rows = scores(64)
        i = next(i for i, r in enumerate(rows) if r["dataset"] == "confirm")
        rows[i]["assisted_trace"] = "0"*64
        with self.assertRaisesRegex(ValueError, "assisted room"):
            audit(rows, baseline(64), 64)

    def test_direction_experiment_preserves_crossings_and_only_affects_one_performance(self):
        for q in (32, 64):
            candidate = scores(q, "variant")
            audit(candidate, baseline(q, ("default",)), q)
            actual = [r for r in scores(q) if r["version"] == "default"]
            changed = set()
            for a, b in zip(actual, candidate, strict=True):
                for key in ("dataset", "scene", "lag_ms", "vision_trace", "profiles", "emitted", "matched",
                            "delayed_matched", "triggers", "complete"):
                    self.assertEqual(a[key], b[key])
                if a["dataset"] != "synthetic" and a["assisted_trace"] != b["assisted_trace"]:
                    changed.add(a["scene"])
            self.assertEqual(changed, {"board-center", "board-edges"})
