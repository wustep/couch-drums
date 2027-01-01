"""Audit target accounting using only checked-in totals."""
from pathlib import Path
import unittest

from error_budget import BUCKETS, MISSES
from round13 import read


class ErrorBudgetTests(unittest.TestCase):
    def test_every_target_has_one_outcome(self):
        camera = {(r["scene"], r["quantum"]): r for r in read(Path("eval/r46/paired.csv"))
                  if r["route"] == "camera" and r["family"] in ("tabletop", "wood", "pen", "tile", "notebook")}
        heard = {(r["scene"], r["quantum"]): int(r["matched"]) for r in read(Path("eval/r31/surface.csv"))
                 if r["pattern"] == "constant" and r["lag_ms"] == "0" and r["mode"] == "vision"}
        rows = read(Path("eval/r47/budget.csv"))
        self.assertEqual(len(rows), 18)
        self.assertCountEqual([(r["scene"], r["quantum"]) for r in rows], camera.keys())
        for row in rows:
            key = row["scene"], row["quantum"]
            with self.subTest(scene=key[0], quantum=key[1]):
                ref = camera[key]
                n = {k: int(v) for k, v in row.items() if k != "scene"}
                self.assertGreaterEqual(min(n.values()), 0)
                self.assertEqual(n["targets"], int(ref["targets"]))
                self.assertEqual(n["correct"], int(ref["after"]))
                self.assertEqual(n["correct"] + n["wrong"], heard[key])
                self.assertEqual(heard[key] + sum(n[k] for k in MISSES), n["targets"])
                self.assertLessEqual(n["near"], int(ref["extra_after"]))
                self.assertLessEqual(n["blocked_hard"], n["blocked"])
                for outcome in ("correct", "wrong"):
                    self.assertEqual(sum(n[f"{bucket}_{outcome}"] for bucket in BUCKETS), n[outcome])
                self.assertLessEqual(n["first_correct"] + n["first_wrong"], 1)
                self.assertLessEqual(sum(n[k] for k in n if "_under250_" in k), n["play_under250"])
                self.assertEqual(n["guide_accepted"], sum(map(int, ref["accepted_after"].split("|"))))
                self.assertTrue(n["guide_right"] <= n["guide_tested"] <= n["guide_accepted"])
                self.assertLess(n["guide_under250"], n["guide_accepted"])
                self.assertLess(n["play_under250"], n["targets"])
                votes = [n[f"vote_{k}"] for k in range(4)]
                losses = [n[f"loss_{k}"] for k in range(4)]
                self.assertLessEqual(max(votes), n["wrong"])
                self.assertLessEqual(max(losses), n["correct"])
                self.assertEqual(n["best_offset"], votes.index(max(votes)))
                self.assertEqual(n["ceiling"], max(votes))
                self.assertEqual(n["best_losses"], losses[n["best_offset"]])
