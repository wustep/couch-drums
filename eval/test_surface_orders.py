"""Pure generated checks on transition scoring and clean eight-tap coverage."""
from pathlib import Path
import unittest

from round13 import read

from pair_orders import windows
from surface_orders import compare, routing


def notes(word, offset=0):
    return [dict(time=i*.8+.1+offset, zone=z, velocity=0) for i, z in enumerate(word)]


def scores(camera, sound, ordinary, corrected, fixed, spoiled, *, active=1, labels=None, played=None):
    labels = labels or notes("ABABAABB")
    order = windows(labels)[0]
    trial = dict(correct=ordinary, matched=len(labels))
    meta = dict(correct=corrected, fixed=fixed, spoiled=spoiled, active=active, profiles=2*active,
                triggers=len(labels), matched=len(labels), singles=len(labels), truncated=0,
                rerouted=sum(a != b for a, b in zip(camera, sound, strict=True)),
                delayed_matched=len(labels) if played is None else played, delayed_correct=corrected if played is None else played)
    return compare(labels, order, trial, meta, camera, sound, .005)


class SurfaceOrdersTests(unittest.TestCase):
    def test_mixed_order_uses_requested_transitions_and_preserves_both_sides(self):
        fields, routes, support = scores(notes("BABABBAA"), notes("ABABAABB"), 0, 8, 8, 0)
        self.assertEqual((fields["repeat_fixed"], fields["switch_fixed"], fields["other_fixed"]), (2, 5, 1))
        self.assertEqual((fields["paired_both_improved"], routes["changed_single"]), (1, 8))
        self.assertEqual(support["clean_also_three_per_pad"], 1)
        self.assertEqual([support[k] for k in ("exact_order", "ready_order", "ready_clean",
                                             "ready_cadence", "clean_both_kinds_and_pads_improved")], [1]*5)

    def test_equal_totals_hide_repeat_loss_and_switch_gain(self):
        fields, routes, support = scores(notes("AAABAABB"), notes("ABABABBB"), 7, 7, 1, 1)
        self.assertEqual((fields["repeat_spoiled"], fields["switch_fixed"], fields["balanced_changes"]), (1, 1, 1))
        self.assertEqual((routes["changed_single"], support["clean_both_improved"]), (2, 0))

    def test_clean_gain_still_needs_three_correct_responses_per_pad(self):
        _, _, weak = scores(notes("BABABBAA"), notes("BBBBBBBB"), 0, 4, 4, 0)
        self.assertEqual((weak["clean_two_without_losses"], weak["clean_also_three_per_pad"]), (1, 0))
        _, _, single = scores(notes("BBABAABB"), notes("ABABAABB"), 7, 8, 1, 0)
        self.assertEqual(single["clean_two_without_losses"], 0)
        _, _, loss = scores(notes("BABABABB"), notes("ABABAAAB"), 3, 7, 5, 1)
        self.assertEqual(loss["clean_two_without_losses"], 0)

    def test_chords_and_silence_stay_separate(self):
        before = {1: ("A",), 2: ("A", "B"), 3: ("B",)}
        after = {1: ("A", "B"), 2: ("A", "B"), 4: ("A",)}
        meta = dict(truncated=0, triggers=5, singles=2, rerouted=3)
        result = routing(before, after, meta)
        self.assertEqual([result[k] for k in ("silent_both", "same_chord", "single_chord",
                                             "single_silent", "silent_single", "changed_single")], [1]*5+[0])
        with self.assertRaises(ValueError):
            routing(before, after, dict(meta, triggers=3))

    def test_playback_wait_can_spoil_a_correct_same_onset_choice(self):
        nr = notes("A", .034)
        fields, _, _ = scores(nr, nr, 1, 1, 0, 0, labels=notes("A"), played=0)
        self.assertEqual((fields["wait_spoiled"], fields["spoiled"]), (1, 0))
        fields, _, _ = scores(nr, nr, 1, 1, 0, 0, active=0, labels=notes("A"))
        self.assertEqual((fields["wait_spoiled"], fields["ready_expected"]), (0, 0))

    def test_exact_order_without_a_usable_guide_is_not_evidence_for_a_check(self):
        x = notes("ABABAABB")
        _, _, support = scores(x, x, 8, 8, 0, 0, active=0)
        self.assertEqual((support["exact_order"], support["ready_order"], support["ready_clean"]), (1, 0, 0))

    def test_rapid_mixed_runs_and_extra_voices_cannot_establish_live_support(self):
        labels = [dict(n, time=n["time"]/4) for n in notes("ABABAABB")]
        _, _, support = scores(labels, labels, 8, 8, 0, 0, labels=labels)
        self.assertEqual((support["ready_order"], support["ready_clean"], support["ready_cadence"]), (1, 1, 0))
        extra = [*labels[:1], dict(labels[0], zone="B"), *labels[1:]]
        trial = dict(matched=8, correct=8)
        meta = dict(correct=8, fixed=0, spoiled=0, active=1, profiles=2, triggers=8, matched=8,
                    singles=8, truncated=0, rerouted=1, delayed_matched=8, delayed_correct=8)
        _, routes, support = compare(labels, windows(labels)[0], trial, meta, labels, extra, .005)
        self.assertEqual((routes["single_chord"], support["ready_clean"]), (1, 0))

    def test_aggregate_routes_and_scores_reconcile_without_recordings(self):
        path = Path("eval/r36")
        def table(stem):
            rows = read(path/(stem+".csv"))
            result = {(r["family"], int(r["q"]), int(r["ms"])):
                      {k: int(v) for k, v in r.items() if k not in ("family", "q", "ms")} for r in rows}
            self.assertEqual((len(rows), len(result)), (40, 40))
            return result
        scores, routes, mixed = map(table, ("scores", "routes", "mixed"))
        coverage = {r["family"]: r for r in read(path/"coverage.csv")}
        runs = read(Path("eval/r35/order-support.csv"))
        ordinary = read(Path("eval/r35/orders.csv"))
        prior = {f: read(Path(f"eval/r33/{f}.csv")) for f in coverage if f != "private"}
        prior["private"] = [r for r in read(Path("eval/r31/surface.csv"))
                            if r["pattern"] == "constant" and r["mode"] == "assisted"]
        for family, summary in coverage.items():
            exercises = [r for r in runs if r["family"] == family]
            for k in summary.keys() - {"family", "takes"}:
                self.assertEqual(int(summary[k]), sum(int(r[k]) for r in exercises))
            self.assertEqual(int(summary["takes"]), len(exercises))
        for key, r in scores.items():
            f, q, ms = key
            camera = [o for o in ordinary if (o["family"], int(o["q"]), int(o["ms"])) == key]
            fields = ("quantum", "lag_ms", "after", "played_after") if f == "private" else (
                "q", "ms", "assisted_candidate", "played_candidate")
            assisted = [a for a in prior[f] if (int(a[fields[0]]), int(a[fields[1]])) == (q, ms)]
            self.assertEqual((len(camera), len(assisted)), (r["takes"], r["takes"]))
            for k in ("expected", "emitted", "matched", "vision"):
                self.assertEqual(r[k], sum(int(o["ordinary" if k == "vision" else k]) for o in camera))
            for k, name in zip(("assisted", "played"), fields[2:]):
                self.assertEqual(r[k], sum(int(a[name]) for a in assisted))
            self.assertEqual(r["assisted"], r["vision"]+r["fixed"]-r["spoiled"])
            self.assertEqual(r["played"], r["vision"]+r["played_fixed"]-r["played_spoiled"])
            self.assertEqual(r["played"], r["assisted"]+r["wait_fixed"]-r["wait_spoiled"])
            for k in ("targets", "vision", "assisted", "fixed", "spoiled"):
                self.assertEqual(sum(r[group+"_"+k] for group in ("repeat", "switch", "other")),
                                 r["expected" if k == "targets" else k])
            v = routes[key]
            self.assertEqual(v["triggers"], sum(n for k, n in v.items() if k not in ("triggers", "changes")))
            self.assertEqual(v["changes"], v["triggers"]-v["same_chord"]-v["same_single"]-v["silent_both"])
            m = mixed[key]
            self.assertEqual(int(coverage[f]["ABABAABB"]), m["exact_order"])
            self.assertTrue(m["exact_order"] >= m["ready_order"] >= m["ready_clean"]
                            >= m["clean_two_without_losses"] >= m["clean_also_three_per_pad"])
