"""Check assignment, block phase and the aggregate tables without recording access."""
from collections import Counter, defaultdict
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import numpy as np

import holdout
from indoor_errors import classify
from onset_stability import PHASES, QUANTA, THRESHOLDS, detector, matches, scan, summary
from r13_summary import metrics
from round13 import read


class OnsetStabilityTests(unittest.TestCase):
    def test_each_attack_can_match_once_in_overlapping_windows(self):
        marks = np.array([.1, .15, .19])
        np.testing.assert_array_equal(matches(marks, [.134]), [False, True, False])
        np.testing.assert_array_equal(matches(marks, [.134, .136, .225]), [False, True, True])
        np.testing.assert_array_equal(matches(marks, [.065, .11, .20]), [True, False, True])

    def test_phase_changes_preserve_physical_time_and_final_partial_block(self):
        rate = 48000
        with TemporaryDirectory() as temp:
            run = detector(Path("Sources/DrumDSP"), Path(temp))
            sound = np.zeros(48003, dtype="f4")
            sound[[0, 4800, 48002]] = 1
            padded = np.pad(sound, (64, 0))
            for q in QUANTA:
                for phase in range(PHASES):
                    ts = scan(run, padded, rate, q, .018, phase)
                    np.testing.assert_allclose(ts, [0, .1, 48002/rate], atol=1.e-12, rtol=0)

    def test_unstable_marks_and_extras_are_separate(self):
        table = summary([np.array([1, 0, 0, 1], bool), np.array([0, 0, 1, 1], bool)],
                        [3, 2], np.array(["hit", "hit", "scratch", "None"]))
        self.assertEqual((table["hit_always"], table["hit_never"], table["hit_zero"]), (0, 1, 1))
        self.assertEqual((table["scrape_matched"], table["other_always"], table["outside_or_repeat"]), (1, 1, 1))

    def test_cold_study_keeps_every_condition_and_reproduces_r21_on_aligned_blocks(self):
        groups = defaultdict(set)
        reference = {(r["dataset"], r["take"], r["quantum"]): r for r in read(Path("eval/r21/mean.csv"))
                     if r["version"] == "r20" and r["dataset"] in ("field", "rolls")}
        for row in read(Path("eval/r24/stability.csv")):
            part, name, block = row["dataset"], row["scene"], row["quantum"]
            setting = int(block), float(row["threshold"])
            group = groups[part, name]
            self.assertNotIn(setting, group)
            group.add(setting)
            n = int(row["phases"])
            self.assertEqual(n, PHASES)
            counted = int(row["outside_or_repeat"])
            self.assertGreaterEqual(counted, 0)
            for kind in ("hit", "scrape", "other"):
                total, always, never, aligned, found = (int(row[kind+k]) for k in
                                                        ("", "_always", "_never", "_zero", "_matched"))
                self.assertTrue(0 <= always <= aligned <= total - never <= total)
                mixed = total - never - always
                self.assertTrue(n*always + mixed <= found <= n*always + (n-1)*mixed)
                counted += found
            self.assertEqual(counted, int(row["emitted"]))
            if part in ("field", "rolls") and setting[1] == .018:
                prior = reference.pop((part, name, block))
                self.assertEqual(prior["hits_triggered"], row["hit_zero"])
                if part == "field":
                    self.assertEqual(prior["scratches_triggered"], row["scrape_zero"])
                    self.assertEqual(prior["unknown_triggered"], row["other_zero"])
        self.assertFalse(reference)
        self.assertEqual(Counter(k[0] for k in groups),
                         dict(private=4, synthetic=5, holdout=1, tile=1, rolls=4, field=29))
        for settings in groups.values():
            self.assertEqual(settings, {(q, t) for q in QUANTA for t in THRESHOLDS})

    def test_attribution_prioritizes_targets_and_never_reuses_a_scrape(self):
        notes = [dict(time=t, zone="left") for t in (1.0, 1.01, 1.02, 2.0)]
        counts = classify(notes, [(1.016, "left")], [(1.0, "scrape"), (2.0, "noise")])
        self.assertEqual(counts, dict(hit=1, correct=1, scrape=1, unknown=2))

    def test_indoor_breakdown_accounts_for_every_emission(self):
        scores = {r["scene"]: r for r in read(Path("eval/r24/scores32.csv"))
                  if r["dataset"] in ("all", "confirm") and r["version"] == "default" and r["mode"] == "vision"}
        self.assertEqual(len(scores), 15)
        for row in read(Path("eval/r24/indoor32.csv")):
            ref = scores.pop(row["scene"])
            self.assertEqual((row["hit"], row["correct"], row["emitted"], row["expected"]),
                             (ref["matched"], ref["correct"], ref["detected"], ref["expected"]))
            self.assertEqual(sum(int(row[k]) for k in ("other", "scrape", "bounce", "unknown")), int(ref["unmatched"]))
        self.assertFalse(scores)

    def test_short_blocks_share_the_64_frame_inputs_and_score_definitions(self):
        def index(path):
            rows = read(Path(path))
            keyed = {(r["dataset"], r["scene"], r["mode"], r["lag_ms"], r["version"]): r for r in rows}
            self.assertEqual(len(rows), len(keyed))
            return keyed

        previous = index("eval/r22/scores.csv")
        short = index("eval/r24/scores32.csv")
        self.assertEqual(len(short), 140)
        self.assertEqual(previous.keys(), short.keys())
        for case in holdout.EXERCISES.values():
            rows = read(Path(f"eval/r24/{case.dataset}32.csv"))
            holdout.audit(rows, case, ("default", "ensemble"))
        for k, row in short.items():
            for field in ("expected", "groups", "chords", "singles", "fps", "input_sha256"):
                self.assertEqual(previous[k][field], row[field])
            self.assertRegex(row["trace_sha256"], r"^[0-9a-f]{64}$")
            self.assertTrue(0 <= int(row["correct"]) <= int(row["matched"]) <= min(int(row["expected"]), int(row["detected"])))
            for name, score in metrics(row).items():
                self.assertEqual(float(row[name]), score)
