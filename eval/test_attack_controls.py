"""Check splits, matching and frozen results without private recordings or playback."""
import csv
from collections import Counter, defaultdict
import io
from pathlib import Path
import tempfile
import unittest
import wave

import numpy as np

import attack_controls as controls


class AttackControlTests(unittest.TestCase):
    def test_excludes_every_related_control_and_training_clip(self):
        names = controls.roster()
        prefixes = {name[:19] for name in names}
        self.assertEqual((len(names), len(prefixes)), (29, 15))
        self.assertFalse(prefixes.intersection(s[:19] for s in controls.training()))
        self.assertFalse(prefixes.intersection(r["stem"][:19] for r in controls.ROSTER + controls.HOME))
        hashes = controls.hashes()
        for name in names:
            for suffix in ("_times.txt", "_mic.wav"):
                self.assertIn(controls.ROOT/(name+suffix), hashes)

    def test_marks_cannot_hide_duplicate_or_unclassified_triggers(self):
        marks = [(1, "hit"), (2, "scratch"), (3, "None"), (4, "hit")]
        result = controls.tally(marks, [.965, 1.035, 1.036, 2, 3, 3.99])
        self.assertEqual(result, dict(hits=2, hits_triggered=2, scratches=1, scratches_triggered=1,
                                      unknown=1, unknown_triggered=1, repeated=1, outside=1, emitted=6))
        self.assertEqual(controls.tally([], [.1])["outside"], 1)
        for invalid in ([(0, "hit"), (.060, "scratch")], [(0, "tap")]):
            with self.assertRaises(ValueError):
                controls.tally(invalid, [])

    def test_no_automatic_gain_or_right_channel_leakage(self):
        for width in (2, 4):
            with self.subTest(width=width):
                out = io.BytesIO()
                scale = 2**(8*width-1)
                with wave.open(out, "wb") as dest:
                    dest.setparams((2, width, 96000, 0, "NONE", "NONE"))
                    dest.writeframes(np.array([0, -scale, -scale, 0, scale//4, 0], f"<i{width}").tobytes())
                pcm = controls.left_pcm(out.getvalue(), 2, 96000)
                np.testing.assert_array_equal(pcm, [0, -1, .25])
                self.assertEqual(pcm.dtype, np.float32)
                with self.assertRaises(ValueError):
                    controls.left_pcm(out.getvalue(), 1, 96000)

    def test_detects_source_change(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)/"mic.wav"
            path.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "Changed input"):
                controls.checked(path, {path: "0"*64})

    def test_paired_ledgers_have_every_recording_and_account_for_every_trigger(self):
        prior = None
        for study in ("mean", "late"):
            with Path(f"eval/r21/{study}.csv").open() as stream:
                rows = list(csv.DictReader(stream))
            fixed = [r for r in rows if r["version"] == "r20"]
            if prior is not None:
                self.assertEqual(fixed, prior)
            prior = fixed
            groups = defaultdict(list)
            for row in rows:
                groups[row["dataset"], row["take"], row["quantum"]].append(row)
                counted = sum(int(row[k] or 0) for k in (
                    "hits_triggered", "scratches_triggered", "unknown_triggered", "repeated", "outside"))
                self.assertEqual(counted, int(row["emitted"]))
                for k in ("hits", "scratches", "unknown"):
                    self.assertLessEqual(int(row[k+"_triggered"] or 0), int(row[k] or 0))
            self.assertEqual(Counter(k[0] for k in groups), dict(field=58, rolls=8, synthetic=22))
            for (dataset, take, quantum), pair in groups.items():
                self.assertEqual([r["version"] for r in pair], ["r20", "candidate"])
                self.assertIn(int(quantum), controls.QUANTA)
                for k in ("hits", "scratches", "unknown", "rate"):
                    self.assertEqual(pair[0][k], pair[1][k])
                if dataset == "field":
                    self.assertIn(take, controls.roster())

    def test_indoor_error_breakdown_matches_the_retained_replays(self):
        with Path("eval/r13/scores.csv").open() as stream:
            reference = {(r["dataset"], r["scene"]): r for r in csv.DictReader(stream)
                         if r["version"] == "default" and r["mode"] == "vision"
                         and r["dataset"] in {"all", "confirm"}}
        with Path("eval/r21/indoor.csv").open() as stream:
            rooms = list(csv.DictReader(stream))
        self.assertEqual(len(rooms), 15)
        kinds = ("hit", "other", "scrape", "bounce", "unknown")
        for r in rooms:
            retained = reference.pop((r["split"], r["scene"]))
            self.assertEqual((r["targets"], r["hit"], r["emitted"]),
                             (retained["expected"], retained["matched"], retained["detected"]))
            self.assertEqual(sum(int(r[k]) for k in kinds), int(r["emitted"]))
            for k in kinds:
                self.assertLessEqual(int(r["fast_"+k]), int(r[k]))
        self.assertFalse(reference)
        with Path("eval/r21/vetoes.csv").open() as stream:
            for r in csv.DictReader(stream):
                self.assertEqual(sum(int(r[k]) for k in kinds), int(r["rejected"]))
                self.assertLessEqual(max(int(r[k]) for k in ("lost_vision", "lost_assisted")), int(r["hit"]))
