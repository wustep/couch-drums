"""Audit the paired ledger without private clips, decoding tools or Swift binaries."""
from collections import defaultdict
from pathlib import Path
import tempfile
import unittest

from r13_summary import DATA, INDOOR, NEW, metrics, summarize
from round13 import LAGS, VERSIONS, read, write


class Round13Tests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = read(DATA/"scores.csv")

    def test_complete_matched_conditions_and_reproducible_pooling(self):
        pooled = summarize(self.rows)
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "pooled.csv"
            write(path, pooled)
            self.assertEqual(read(path), read(DATA/"pooled.csv"))
        for dataset in NEW:
            rows = [r for r in self.rows if r["dataset"] == dataset]
            roster = {r["scene"] for r in rows}
            expected = ({"lounge", "night-sofa", "side-desk", "sunroom", "workbench"}
                        if dataset == "synthetic" else {"board-center", "board-edges", "desk-paper", "pen-table"})
            self.assertEqual(roster, expected)
            self.assertEqual(len(rows), len(roster) * len(VERSIONS) * len(LAGS))
            for scene in roster:
                hashes = {r["input_sha256"] for r in rows if r["scene"] == scene}
                self.assertEqual(len(hashes), 1)
                self.assertRegex(hashes.pop(), "^[a-f0-9]{64}$")
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            summarize(self.rows[1:])
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            summarize([*self.rows[:-1], dict(self.rows[-1], input_sha256="changed")])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            summarize([*self.rows, self.rows[-1]])

    def test_control_traces_and_private_fallbacks(self):
        traces = defaultdict(set)
        for row in self.rows:
            if row["dataset"] in INDOOR:
                traces[row["scene"], row["mode"]].add(row["trace_sha256"])
            if row["dataset"] == "private":
                self.assertEqual(row["chords"], "0")
                self.assertEqual(int(row["profiles"]), 0 if row["scene"] == "pen-table" else 2)
        self.assertEqual(len(traces), 30)
        self.assertTrue(all(len(values) == 1 for values in traces.values()))

    def test_archive_fidelity_and_assignment_accounting(self):
        counts = defaultdict(int)
        for row in self.rows:
            part, version = row["dataset"], row["version"]
            def n(key):
                return int(row[key])
            self.assertLessEqual(n("correct"), n("matched"))
            self.assertLessEqual(n("matched"), n("expected"))
            self.assertEqual(n("detected"), n("unmatched")+n("wrong")+n("correct"))
            self.assertEqual(n("groups"), n("singles")+n("chords"))
            self.assertLessEqual(n("complete"), n("chords"))
            self.assertLessEqual(n("single_correct"), n("singles"))
            self.assertLessEqual(n("onsets_matched"), min(n("groups"), n("triggers")))
            self.assertRegex(row["trace_sha256"], "^[a-f0-9]{64}$")
            for field, score in metrics(row).items():
                self.assertAlmostEqual(float(row[field]), score)
            if part in NEW:
                self.assertLessEqual(n("single_extras"), n("unmatched"))
            if part == "couch":
                self.assertEqual((n("groups"), n("chords"), n("expected")), (184, 24, 210))
            if part in INDOOR:
                counts[version, row["mode"]] += n("expected")
            if part not in NEW and version in ("r11", "r12"):
                previous = read(Path("eval/r12")/f"{version}-{part}.csv")
                [old] = [r for r in previous if r["scene"] == row["scene"] and r.get("span", "full") == "full"
                         and r.get("mode", "vision") == row["mode"] and r.get("lag_ms", "0") == row["lag_ms"]]
                for key in ("expected", "detected", "matched", "correct", "accepted", "playback_correct"):
                    self.assertEqual(row[key], old[key])
        self.assertEqual(counts, {(v, m): 242 for v in VERSIONS for m in ("vision", "assisted")})
