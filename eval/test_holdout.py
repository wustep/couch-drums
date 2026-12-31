"""Audit the public aggregate table and exercise pairing failures without private data."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import holdout
from r13_summary import metrics
from round13 import LAGS, MEDIA, VERSIONS, input_digest, read


class HoldoutTests(unittest.TestCase):
    def setUp(self):
        counts = dict(expected=23, groups=23, singles=23, chords=0, complete=0,
                      triggers=19, onsets_matched=17, detected=18, matched=16, correct=11,
                      single_correct=11, single_extras=1, unmatched=2, wrong=5, zoned_false_hits=7)
        self.rows = [dict(dataset="holdout", scene=holdout.SCENE, mode="vision", fps=30,
                          lag_ms=ms, version=v, input_sha256=holdout.FROZEN,
                          profiles=1, accepted="6|5", **counts, **metrics(counts))
                     for v in VERSIONS for ms in LAGS]

    def test_ledger_is_complete_and_only_includes_aggregates(self):
        rows = read(holdout.LEDGER)
        holdout.audit(rows)
        for row in rows:
            self.assertEqual(set(row), set(self.rows[0]) | {"trace_sha256"})
            self.assertRegex(row["trace_sha256"], "^[0-9a-f]{64}$")

    def test_new_replay_leaves_historical_ledger_untouched(self):
        self.assertNotEqual(holdout.OUTPUT.resolve(), holdout.LEDGER.resolve())
        with (patch.object(holdout, "collect", return_value=self.rows) as collect,
              patch.object(holdout, "write") as write, patch("builtins.print")):
            holdout.run()
            collect.assert_called_once_with(VERSIONS)
            write.assert_called_once_with(holdout.OUTPUT, self.rows)

    def test_reject_partial_or_duplicate_conditions(self):
        holdout.audit(self.rows)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            holdout.audit([*self.rows, self.rows[0]])
        for partial in ([], self.rows[1:], [r for r in self.rows if r["lag_ms"] != 80],
                        [r for r in self.rows if r["version"] != "r12"]):
            with self.assertRaisesRegex(ValueError, "Missing"):
                holdout.audit(partial)

    def test_reject_unpaired_guides_inputs_and_inconsistent_counts(self):
        for change in (dict(input_sha256="0"*64), dict(accepted="5|6"), dict(profiles=2),
                       dict(expected=24), dict(onsets_matched=20), dict(matched=17),
                       dict(unmatched=3), dict(zoned_false_hits=2), dict(f1=0.5)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                holdout.audit([dict(self.rows[0], **change), *self.rows[1:]])

    def test_missing_and_mid_run_changed_inputs_prevent_publication(self):
        with TemporaryDirectory() as temp:
            folder = Path(temp)
            with self.assertRaisesRegex(ValueError, "Missing"):
                holdout.check_input(folder, holdout.FROZEN)
            for name in MEDIA:
                (folder/name).write_bytes(b"synthetic placeholder")

            def change_input(folder, version):
                (folder/MEDIA[1]).write_bytes(b"replaced")
                return [r for r in self.rows if r["version"] == version]

            with (patch.object(holdout, "FOLDER", folder),
                  patch.object(holdout, "FROZEN", input_digest(folder)),
                  patch.object(holdout, "replay", side_effect=change_input) as replay,
                  patch.object(holdout, "write") as write):
                with self.assertRaisesRegex(ValueError, "Changed"):
                    holdout.run()
                replay.assert_called_once_with(folder, VERSIONS[0])
                write.assert_not_called()
