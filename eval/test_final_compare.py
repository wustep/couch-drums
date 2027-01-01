"""Audit the published comparison using only tracked aggregates and input manifests."""
from itertools import product
from pathlib import Path
import unittest

from final_compare import FAMILIES, roster
from round13 import read
from stroke_replay import controls


class FinalComparisonTests(unittest.TestCase):
    def test_native_pairs(self):
        rows = read(Path("eval/r46/paired.csv"))
        private, fingerprints = controls(64)
        targets = {name: r["expected"] for (name, ms), r in private.items() if ms == 0}
        private_names = set(targets)
        for r in roster():
            targets[r["scene"]] = r["expected"]
            if r["input_sha256"]:
                fingerprints[r["scene"]] = r["input_sha256"]
        generated = {}
        for family, manifest in FAMILIES.items():
            for r in read(Path(f"eval/{manifest}-frozen.csv")):
                targets[r["scene"]] = r["expected"]
                fingerprints[r["scene"]] = r["sha256"]
            for r in read(Path(f"eval/r33/{family}.csv")):
                if r["ms"] == "0":
                    generated[r["scene"], r["q"]] = family, r

        grid = {(r["scene"], r["quantum"], r["route"]): r for r in rows}
        self.assertEqual(len(rows), 416)
        self.assertEqual(len(grid), len(rows))
        self.assertEqual(set(grid), set(product(targets, ("64", "32"), ("camera", "surface"))))
        # One scene trades a correct note for another and would pass a net-only check.
        losses = {"window22-sunroom": 0, "window24-workbench": 0, "window22-night-sofa": 1}
        self.assertEqual({key: (int(r["fixed"]), int(r["spoiled"])) for key, r in grid.items()
                          if int(r["spoiled"])},
                         {(name, q, "camera"): (n, 1) for name, n in losses.items() for q in ("64", "32")})
        earlier = {(r["scene"], r["quantum"], r["mode"]): r for r in read(Path("eval/r30/fixed.csv"))
                   if r["lag_ms"] == "0"}
        later = {(r["scene"], r["quantum"], r["mode"]): r for r in read(Path("eval/r31/surface.csv"))
                 if r["pattern"] == "constant" and r["lag_ms"] == "0"}
        controls_by_scene = {(r["scene"], q): r for q in ("64", "32")
                             for r in read(Path(f"eval/r26/surface{q}.csv"))
                             if r["version"] == "default" and r["lag_ms"] == "0"}
        for (name, q, route), row in grid.items():
            with self.subTest(scene=name, frames=q, route=route):
                self.assertEqual(row["targets"], targets[name])
                self.assertRegex(row["input_sha256"], r"^[0-9a-f]{64}$")
                self.assertEqual(row["input_sha256"], fingerprints.setdefault(name, row["input_sha256"]))
                self.assertEqual(row["accepted_before"], row["accepted_after"])
                self.assertEqual(row["surface_before"], row["surface_after"])
                fallback = name in ("paper-lines", "paper-return", "pen-table", "pen-patterns")
                self.assertEqual(row["surface_after"], "0" if fallback else "1")
                if name in ("paper-lines", "paper-return"):
                    self.assertEqual(row["accepted_after"], "4|6")
                before, after, fixed, spoiled = (int(row[k]) for k in ("before", "after", "fixed", "spoiled"))
                self.assertTrue(0 <= spoiled <= before <= int(targets[name]))
                self.assertTrue(0 <= fixed <= int(targets[name]) - before)
                self.assertEqual(after, before + fixed - spoiled)
                mode = "vision" if route == "camera" else "assisted"
                if (name, q) in generated:
                    family, ref = generated[name, q]
                    self.assertEqual(row["family"], family)
                    self.assertEqual(row["after"], ref[mode+"_candidate"])
                elif name in private_names:
                    ref = earlier[name, q, mode]
                    self.assertEqual(row["before"], ref["before"])
                    self.assertEqual(row["after"], later[name, q, mode]["after"])
                else:
                    ref = controls_by_scene[name, q]
                    self.assertEqual(row["after"], ref["vision" if route == "camera" else "correct"])
                    self.assertEqual((fixed, spoiled), (0, 0))
                prefix = "visual_" if route == "camera" and "visual_emitted" in ref else ""
                extras = int(ref[prefix+"emitted"]) - int(ref[prefix+"matched"])
                self.assertEqual((int(row["extra_before"]), int(row["extra_after"])), (extras, extras))
