"""Check the frozen screen, paired rows and audit without downloading recordings."""
import base64
from collections import Counter
import hashlib
import json
from pathlib import Path
import unittest

from r10_data import DATA, OLD, roster, training
from r10_review import separated
from release import read
from round10_summary import VERSIONS, checked, controls, manifest


class IndoorComparisonTests(unittest.TestCase):
    def test_fit_excludes_all_prospective_and_previous_recordings(self):
        fit = training()
        self.assertEqual(len(fit), 68)
        self.assertEqual(len(set(s[:19] for s in fit)), 60)
        avoid = {r["stem"][:19] for r in OLD + roster()}
        self.assertTrue(avoid.isdisjoint(s[:19] for s in fit))
        weights = Path("Sources/CouchDrumsCore/ContactNetworkWeights.swift").read_text()
        blob = base64.b64decode(weights.split('"""')[1])
        self.assertEqual(len(blob), 43968 * 2)
        self.assertEqual(hashlib.sha256(blob).hexdigest(),
                         "0f12f5afe7022d527a4606ba3f268689394a91806520035527db4b5380f78108")

    def test_guide_decisions_and_geometry_are_bound_to_the_manifest(self):
        screen = read(DATA/"guide-screen.csv")
        selected = {r["name"]: r for r in json.loads((DATA/"indoor.json").read_text())}
        self.assertEqual(Counter(r["decision"] for r in screen),
                         {"include": 9, "ambiguous": 7, "geometry": 2})
        for row in screen:
            boxes = json.loads(row["rectangles"])
            if row["decision"] == "include":
                self.assertEqual(boxes, [z["rect"] for z in selected[row["scene"]]["zones"]])
                self.assertLessEqual(float(row["shift"]), .03)
            if boxes:
                self.assertEqual(separated([dict(rect=b) for b in boxes]), row["decision"] == "include")

    def test_every_operating_point_and_crossing_is_paired(self):
        for part, takes, notes in [("home", 11, 264), ("indoor", 9, 43)]:
            expected = manifest(part)
            self.assertEqual(len(expected), takes)
            self.assertEqual(sum(sum(z.values()) for z in expected.values()), notes)
            rows = {v: checked(DATA, part, v) for v in VERSIONS}
            for _, scene in expected:
                controls([r for v in VERSIONS[1:] for r in rows[v] if r["scene"] == scene], shared=True)
        with self.assertRaises(ValueError):
            controls([rows["r10"][0], dict(rows["r10"][0], triggers="99")])

    def test_each_audit_stratum_has_twelve_unique_judgments(self):
        cases = read(DATA/"audit.csv")
        self.assertEqual(len({(r["scene"], r["kind"], r["time"]) for r in cases}), 48)
        self.assertEqual(Counter((r["part"], r["kind"]) for r in cases),
                         {(a, b): 12 for a in ("fixed", "blind") for b in ("zone", "extra")})
        self.assertTrue(all(r["note"] and r["judgment"] for r in cases))

    def test_trace_counts_reconcile_to_original_r9_tables(self):
        counts = read(DATA/"audit-counts.csv")
        self.assertEqual(len(counts), 38)
        for part in ("fixed", "blind"):
            original = read(DATA.parent/"r9"/f"r9-{part}.csv")
            primary = {r["scene"]: r for r in original if r["mode"] == "vision"
                       and (r["quantum"], r["lag_ms"], r["lookahead_ms"]) == ("64", "0", "0")}
            for row in (r for r in counts if r["part"] == part):
                reference = primary.pop(row["scene"])
                self.assertEqual(int(row["wrong_zone"]), int(reference["matched"]) - int(reference["correct"]))
                self.assertEqual(int(row["extra_crossing"]),
                                 int(reference["triggers"]) - int(reference["onsets_matched"]))
            self.assertFalse(primary)

    def test_wave_inventory_excludes_rejected_candidates(self):
        guides = set((DATA/"guide.sha256").read_text().splitlines())
        play = (DATA/"play.sha256").read_text().splitlines()
        self.assertEqual(len(guides), 36)
        self.assertEqual(len(play), 27)
        self.assertTrue(all(line in guides for line in play if not line.endswith(".wav")))
        self.assertEqual({Path(line.split()[-1]).name.split("_")[0] for line in play if line.endswith(".wav")},
                         {r["stem"] for r in json.loads((DATA/"indoor.json").read_text())})
