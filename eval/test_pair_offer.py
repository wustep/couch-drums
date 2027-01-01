from itertools import product
from pathlib import Path
import unittest

from pair_offer import invitation, jobs
from round13 import read


class PairOfferTests(unittest.TestCase):
    def test_distinguishes_an_invitation_from_an_uncertain_guide(self):
        self.assertEqual(invitation(2, "6|6", 6, 6, -1), "neutral")
        self.assertEqual(invitation(2, "6|6", 6, 3, -1), "weak")
        self.assertEqual(invitation(2, "6|6", 6, 1, 0), "conflict")
        self.assertEqual(invitation(1, "6|6", 0, 0, -1), "unfinished")
        self.assertEqual(invitation(1, "6|5", 0, 0, -1), "unfinished")

    def test_reviews_use_the_same_camera_assignments_as_round_31(self):
        grid = {(group, name, q, lag): trace for group, name, q, _, _, refs in jobs(Path("."))
                for lag, trace in refs.items()}
        rows = read(Path("eval/r32/pair-offer.csv"))
        self.assertEqual(len(grid), 192)
        for r in rows:
            self.assertEqual(r["trace"], grid.pop((r["kind"], r["scene"], int(r["q"]), int(r["ms"]))))
            vote = 0 if int(r["rival_votes"]) else -1
            self.assertEqual(r["invitation"], invitation(int(r["profiles"]), r["accepted"], int(r["reviewed"]),
                                                         int(r["right"]), vote))
            for side in ("first", "second"):
                self.assertLessEqual(int(r[side+"_correct"]), int(r[side+"_targets"]))
        self.assertFalse(grid)

        for kind, q in product(("private", "generated"), ("64", "32")):
            neutral = [r for r in rows if r["kind"] == kind and r["ms"] == "0"
                       and r["q"] == q and r["invitation"] == "neutral"]
            counts = tuple(sum(int(r["first_"+field])+int(r["second_"+field]) for r in neutral)
                           for field in ("correct", "targets"))
            if kind == "private":
                self.assertEqual(counts, (66 if q == "64" else 65, 129))
            else:
                self.assertEqual(counts, (435, 490))


if __name__ == "__main__":
    unittest.main()
