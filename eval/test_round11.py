"""Validate the recorded continuous comparisons without local audio, video or Swift."""
from collections import Counter
from pathlib import Path
import tempfile
import unittest

from release import read
from r10_data import training
from round11 import CONFIRM, DATA, HOME, ROSTER
from round11_summary import ENGINES, MODES, checked, dense, totals, write


class ContinuousTests(unittest.TestCase):
    def test_reference_and_recording_isolation(self):
        self.assertEqual([r["name"] for r in HOME], CONFIRM)
        prefixes = {r["stem"][:19] for r in ROSTER + HOME}
        self.assertEqual(len(prefixes), 15)
        self.assertTrue(prefixes.isdisjoint(n[:19] for n in training()))
        for records, file, expected in [(ROSTER, "review", (47, 3)), (HOME, "confirmation", (20, 11))]:
            ledger = read(DATA/f"{file}.csv")
            self.assertEqual(len({(r["scene"], r["time"]) for r in ledger}), len(ledger))
            counts = Counter(r["kind"] for r in ledger)
            self.assertEqual((counts["hit"], counts["other"]), expected)
            zones = {r["name"]: {z["id"] for z in r["zones"]} for r in records}
            for r in ledger:
                self.assertIn(r["scene"], zones)
                self.assertTrue(r["evidence"])
                self.assertEqual(r["target"] in zones[r["scene"]], r["kind"] == "hit")
        files = {Path(line.split()[1]).name for line in (DATA/"confirmation.sha256").read_text().splitlines()}
        self.assertEqual(files, {r["stem"]+s for s in ("_mic.wav", "_mic.mp4", "_times.txt") for r in HOME})

    def test_continuous_counts_include_the_gaps(self):
        for part, support, counts in [("all", 90, [(176, 87), (154, 87)]),
                                      ("confirm", 152, [(228, 151), (211, 147)])]:
            tables = checked(DATA, part)
            for v, (emitted, matched) in zip(ENGINES, counts, strict=True):
                for mode in MODES:
                    rows = [r for (_, span, m), r in tables[v].items() if span == "full" and m == mode]
                    t = totals(rows)
                    self.assertEqual((t["expected"], t["detected"], t["matched"]), (support, emitted, matched))
                    self.assertEqual(t["unmatched"] + t["wrong"] + t["correct"], emitted)
                    self.assertTrue(all(r["accepted"] == "6|6" for r in rows))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for v in ENGINES:
                rows = read(DATA/f"{v}-all.csv")
                if v == "r11":
                    rows[0]["end"] = str(float(rows[0]["end"])-0.1)
                write(root/f"{v}-all.csv", rows)
            with self.assertRaisesRegex(ValueError, "Unpaired"):
                checked(root, "all")

    def test_movie_audit_matches_the_same_source_clock(self):
        table = checked(DATA, "all")
        audit = read(DATA/"demo-audit.csv")
        self.assertEqual(len(audit), 28)
        self.assertTrue(all(r["mp4_lag_samples"] == "0" and float(r["correlation"]) > .99 for r in audit))
        for name, extra, added in [("room01", 5, 5), ("room02", 9, 3)]:
            notes = [r for r in audit if r["scene"] == name]
            self.assertEqual(sum(r["range_mark"] == "0" for r in notes), extra)
            for v in ENGINES:
                row = table[v][name, "demo", "vision"]
                self.assertEqual((int(row["original"]), int(row["added"])), (7, added))
                self.assertEqual(int(row["detected"]), sum(bool(r[v+"_zone"]) for r in notes))
                self.assertEqual(int(row["matched"]), 7 + added)

    def test_dense_sweep_reproduces_every_score_and_guide(self):
        tables = dense(DATA)
        for a, b in zip(tables["r10"], tables["r11"], strict=True):
            for field in a:
                if field not in {"video_p50_ms", "video_p95_ms", "audio_p95_ms"}:
                    self.assertEqual(a[field], b[field], field)
            self.assertEqual((int(a["expected"]), int(a["groups"]), int(a["chords"])), (210, 184, 24))
