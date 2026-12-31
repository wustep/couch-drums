"""Check paired Round 12 evidence without access to any recordings."""
from collections import defaultdict
import json
from pathlib import Path
import unittest

from release import read
from round11 import DATA as CONTROL
from round12 import VERSIONS

DATA = Path("eval/r12")
COSTS = {"video_p50_ms", "video_p95_ms", "audio_p95_ms"}


class Round12Tests(unittest.TestCase):
    def test_continuous_rows_include_every_take_and_match_the_archive(self):
        for part, takes in (("all", 9), ("confirm", 6)):
            historical = read(CONTROL/f"r11-{part}.csv")
            for version in VERSIONS:
                rows = read(DATA/f"{version}-{part}.csv")
                self.assertEqual(rows, historical)
                full = [r for r in rows if r["span"] == "full"]
                self.assertEqual(len(full), 2 * takes)
                self.assertEqual(len({r["scene"] for r in full}), takes)
                self.assertTrue(all(r["accepted"] == "6|6" for r in full))

    def test_dense_pairing_and_chord_assignments(self):
        labels = json.loads(Path("eval/labels/couch-drums-labels.json").read_text())
        groups = defaultdict(list)
        for h in sorted(labels, key=lambda h: h["time"])[-210:]:
            groups[h["time"]].append(h["zone"])
        expected = {t: sorted(v) for t, v in groups.items() if len(v) > 1}
        ledger = read(DATA/"chords.csv")
        self.assertEqual(len(ledger), 24)
        self.assertEqual({float(r["time"]): r["required"].split("|") for r in ledger}, expected)
        changes = read(DATA/"changes.csv")
        self.assertEqual([r["lag_ms"] for r in changes], ["0", "30", "50", "80", "55"])
        historical = read(CONTROL/"r11-couch.csv")
        for version in VERSIONS:
            rows = read(DATA/f"{version}-couch.csv") + read(DATA/f"{version}-varying.csv")
            for i, (row, delta) in enumerate(zip(rows, changes, strict=True)):
                lag = delta["lag_ms"]
                self.assertEqual(row["lag_ms"], lag)
                self.assertEqual(row["scene"], "fixture-varying" if lag == "55" else "fixture")
                anchor = historical[i] if i < 4 else historical[0]
                for k in ("split", "trigger", "quantum", "model", "predict", "expected", "groups", "chords",
                          "lookahead_ms", "surface_audio", "retrigger_ms", "accepted", "visual_profiles",
                          "audio_profiles", "raw_onsets", "onsets_matched"):
                    self.assertEqual(row[k], anchor[k], k)
                if version == "r11" and i < 4:
                    self.assertEqual({k: v for k, v in row.items() if k not in COSTS},
                                     {k: v for k, v in anchor.items() if k not in COSTS})
                complete = 0
                for chord in ledger:
                    voices = chord[f"{version}_{lag}"]
                    self.assertEqual(len(voices.split("|")), len(chord["required"].split("|")))
                    complete += voices == chord["required"]
                self.assertEqual(int(row["complete"]), complete)
                correct = int(delta["both"]) + int(delta["lost" if version == "r11" else "gained"])
                self.assertEqual(int(row["correct"]), correct)
                self.assertEqual(int(row["playback_correct"]), correct)
                self.assertEqual(correct + sum(int(row[k]) for k in ("wrong_zone", "no_onset", "missing_voice")), 210)
                self.assertAlmostEqual(float(row["zoned_precision"]), correct/int(row["detected"]), places=5)
                self.assertAlmostEqual(float(row["zoned_recall"]), correct/210, places=5)
