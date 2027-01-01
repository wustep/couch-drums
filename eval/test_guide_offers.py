from pathlib import Path
import unittest

from guide_offers import LEDGER, audit, offer, reviews, votes_offer
from round13 import LAGS, read

CLEAR = dict(used="4|4", reversed="4|3", frame_0="0|1", frame_1="1|2", frame_2="4|4", frame_3="4|3",
             reviewed="6|6", review_correct="3|2")
# Private results are never pooled with generated ones.
ROWS = {"real": 72, "real-four-tap": 16, "standard": 120, "rebound": 120, "window": 160, "sticking": 192,
        "rooms": 30}


class GuideOfferTests(unittest.TestCase):
    def change(self, kind, rule):
        shown = [r for r in self.rows if r["kind"] == kind and int(r[rule])]
        gains = [int(r["earlier"]) - int(r["usual"]) for r in shown]
        return len(gains), sum(g > 0 for g in gains), sum(g < 0 for g in gains), sum(gains)

    @classmethod
    def setUpClass(cls):
        cls.rows = read(Path(LEDGER))

    def test_both_signals_are_required(self):
        self.assertEqual(offer(CLEAR), 2)
        for field, value in (("used", "4|3"), ("reversed", "4|2"), ("review_correct", "4|2"),
                             ("review_correct", "3|6"), ("reviewed", "6|3"), ("reviewed", "0|0")):
            with self.subTest(field=field, value=value):
                self.assertEqual(offer(CLEAR | {field: value}), 0)
        self.assertEqual(votes_offer(CLEAR | dict(review_correct="6|6")), 2)
        self.assertEqual(votes_offer(CLEAR | dict(frame_1="4|4")), 1, "Prefer the fresher picture in a tie")

    def test_reads_the_review_made_with_both_pads_learned(self):
        text = "first,30,0,6,0,0,0,-1,0\nrepeat,30,0,6,6,2,1,1,3\nrepeat,30,1,6,6,5,1,-1,0\nplay,30,0,7,7,0\n"
        self.assertEqual(reviews(text), {30: {0: (6, 2), 1: (6, 5)}})

    def test_ledger_is_complete_and_consistent(self):
        audit(self.rows)
        self.assertEqual({k: sum(r["kind"] == k for r in self.rows) for k in ROWS}, ROWS)
        self.assertEqual(len(self.rows), sum(ROWS.values()))
        for r in self.rows:
            self.assertIn(int(r["lag_ms"]), (0,) if r["kind"] == "rooms" else LAGS)
            self.assertIn(r["quantum"], ("64", "32"))

    def test_audit_rejects_edited_rows(self):
        # The votes select a timing for wood. Its finished review withholds the offer.
        wood = next(r for r in self.rows if "wood" in r["scene"] and int(r["votes_offer"]))
        self.assertEqual((wood["reviewed"], wood["offer"]), ("6|6", "0"))
        for field, value in (("offer", "1"), ("earlier", "0"), ("review_correct", "0|0")):
            with self.subTest(field=field), self.assertRaises(ValueError):
                audit([wood | {field: value}])

    def test_reported_totals(self):
        """Counts are replay conditions. They repeat the same performances."""
        self.assertEqual(self.change("real", "votes_offer"), (10, 8, 2, 128))
        self.assertEqual(self.change("real-four-tap", "offer"), (8, 8, 0, 72))
        self.assertEqual(self.change("window", "votes_offer"), (4, 2, 2, 6))
        self.assertEqual(self.change("sticking", "offer"), (4, 4, 0, 28))
        for kind in ("real", "standard", "rebound", "window", "rooms"):
            self.assertEqual(self.change(kind, "offer"), (0, 0, 0, 0))


if __name__ == "__main__":
    unittest.main()
