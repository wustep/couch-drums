"""Exercise the replay comparator without any local recordings."""
import unittest

from check_replay import compare
from r13_summary import DATA
from round13 import read


class ReplayComparisonTests(unittest.TestCase):
    def test_catches_assignment_changes_when_totals_stay_equal(self):
        rows = [r for r in read(DATA/"scores.csv") if r["version"] in {"default", "ensemble"}]
        self.assertEqual(len(rows), 140)
        reordered = [dict(r, lag_ms=int(r["lag_ms"])) for r in reversed(rows)]
        self.assertFalse(compare(rows, reordered))
        reordered[0]["trace_sha256"] = "0" * 64
        self.assertEqual(list(compare(rows, reordered).values()), [["trace_sha256"]])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            compare(rows, rows+[rows[0]])
        with self.assertRaisesRegex(ValueError, "Different conditions"):
            compare(rows, rows[1:])
        with self.assertRaisesRegex(ValueError, "Different score columns"):
            compare(rows, [dict(rows[0], extra=1)]+rows[1:])
