"""Guard the paired protocol against missing scenes and invalid comparisons."""
from pathlib import Path
import unittest
from unittest.mock import patch

import r9_data
import release
import round9_gate
import round9_summary


class PairedEvaluationTests(unittest.TestCase):
    def test_real_support_and_disjoint_training(self):
        train, blind = r9_data.membership()
        fixed = {r["stem"] for r in r9_data.records("fixed")}
        self.assertEqual(len(set(train) | set(blind) | fixed), 150)
        for part, n, marks in (("fixed", 22, 704), ("blind", 16, 281)):
            data = round9_gate.support(part)
            self.assertEqual(len(data), n)
            self.assertEqual(sum(sum(x.values()) for x in data.values()), marks)

    def test_guide_cannot_overlap_play(self):
        data = r9_data.records("blind")
        data[0]["zones"][0]["play"][0] = data[0]["zones"][0]["guide"][0]
        with patch.object(round9_gate, "records", return_value=data):
            with self.assertRaises(ValueError):
                round9_gate.support("blind")

    def test_full_matrix_and_playback_are_checked(self):
        rows = release.read(Path("eval/r9/r9-blind.csv"))
        for invalid in (rows[1:], rows[:-1] + rows[:1],
                        [dict(rows[0], lookahead_ms="5")] + rows[1:],
                        [dict(rows[0], playback_correct="1000")] + rows[1:]):
            with patch.object(release, "read", return_value=invalid):
                with self.assertRaises(ValueError):
                    round9_gate.audit(Path("eval/r9"), "r9", "blind")

    def test_paired_comparison_refuses_different_denominators(self):
        a = dict(scene="take", correct=3, expected=4, detected=5)
        with self.assertRaises(ValueError):
            round9_summary.paired([a], [dict(a, expected=5)])
        with self.assertRaises(ValueError):
            round9_summary.paired([a], [dict(a, scene="other")])

    def test_archived_replay_and_both_layouts(self):
        root = Path("eval/r9")
        self.assertEqual(round9_gate.historical(root, "r7"), 320)
        self.assertEqual(round9_gate.historical(root, "r8"), 448)
        round9_gate.couch(root)


if __name__ == "__main__":
    unittest.main()
