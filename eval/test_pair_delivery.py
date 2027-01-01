"""Audit the delivery study independently of the local camera recordings."""
from collections import Counter
from pathlib import Path
import unittest

from pair_delivery import audit
from round13 import read


class PairDeliveryTests(unittest.TestCase):
    def test_complete_grid_and_shared_guide(self):
        for q in (32, 64):
            rows = read(Path(f"eval/r29/delivery{q}.csv"))
            audit(rows, q)
            selected = Counter(r["pattern"] for r in rows if int(r["shift"]))
            self.assertEqual(selected, dict(constant=5, jitter=15, skip=8, stall=15, step=15))
            self.assertTrue(all(r["age_changed"] == "0" for r in rows if r["pattern"] in ("jitter", "stall")))

    def test_rejects_stale_guides_missing_rows_and_unbalanced_counts(self):
        rows = read(Path("eval/r29/delivery64.csv"))
        for table in (rows[1:], rows + [rows[0]]):
            with self.assertRaises(ValueError):
                audit(table, 64)
        for col, value in (("accepted", "5|6"), ("matched", "30"), ("fixed", "0"),
                           ("age_spoiled", "1"), ("changed_offset", "1"), ("dropped", "2")):
            with self.subTest(col=col), self.assertRaises(ValueError):
                audit([dict(rows[0], **{col:value}), *rows[1:]], 64)

    def test_dropped_frames_expose_losses_despite_improvement_on_step(self):
        for q in (32, 64):
            rows = read(Path(f"eval/r29/delivery{q}.csv"))
            def net(pattern):
                return sum(int(r["age_fixed"]) - int(r["age_spoiled"]) for r in rows if r["pattern"] == pattern)
            self.assertEqual(net("skip"), -6)
            self.assertEqual(net("step"), 39 if q == 64 else 42)
            self.assertTrue(any(int(r["original"]) > int(r["corrected"]) for r in rows))


if __name__ == "__main__":
    unittest.main()
