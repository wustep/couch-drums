from pathlib import Path
import unittest

from played_examples import LEDGER, UNFINISHED, after_phrase, collect, compare
from round13 import read


class PlayedExamples(unittest.TestCase):
    def test_phrase_counts_heard_notes_only(self):
        notes = [(0, "a", "a", 9), (1, "b", "", 1), (2, "a", "b", 1), (3, "b", "", 1), (4, "b", "b", 1)]
        self.assertEqual(list(after_phrase(notes, 2)), [3, 4])
        self.assertEqual(list(after_phrase(notes, 3)), [])

    def test_compare_pairs_the_same_targets(self):
        old = [(0, "a", "a", 9), (1, "b", "a", 1), (2, "a", "a", 1)]
        new = [(0, "a", "b", 9), (1, "b", "b", 1), (2, "a", "a", 1)]
        total = compare(old, new, range(3))
        self.assertEqual([total[k] for k in ("targets", "before", "after", "fixed", "lost")], [3, 2, 2, 1, 1])
        with self.assertRaises(ValueError):
            compare(old, new[:2], range(2))

    def test_families_are_summed_and_real_excerpts_are_not(self):
        score = compare([(0, "a", "a", 9)], [(0, "a", "b", 9)], [0])
        rows = collect([[((kind, name, 64, 0, "phrase", "x"), score)] for kind in ("real", "window")
                        for name in ("one", "two")])
        self.assertEqual([(r["kind"], r["scene"], r["scenes"], r["worse"], r["lost"]) for r in rows],
                         [("real", "one", 1, 1, 1), ("real", "two", 1, 1, 1), ("window", "all", 2, 2, 2)])

    def test_ledger_matches_round_47(self):
        budget = {(r["scene"], r["quantum"]): r for r in read(Path("eval/r47/budget.csv"))}
        rows = read(LEDGER)
        seen = set()
        for r in rows:
            n = {k: int(r[k]) for k in ("targets", "heard", "before", "after", "fixed", "lost")}
            self.assertEqual(n["after"], n["before"] + n["fixed"] - n["lost"])
            if (r["kind"], r["study"], r["lag_ms"]) == ("real", "averages-all", "0"):
                ref = budget[r["scene"], r["quantum"]]
                self.assertEqual((n["targets"], n["before"]), (int(ref["targets"]), int(ref["correct"])))
                seen.add((r["scene"], r["quantum"]))
        self.assertEqual(seen, set(budget))
        # Only recordings with six accepted taps on both pads have a guide to review.
        self.assertEqual({s for (s, _), r in budget.items() if r["guide_tested"] == "0"}, set(UNFINISHED))


if __name__ == "__main__":
    unittest.main()
