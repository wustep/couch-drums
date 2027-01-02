import unittest

from click_return import LOUDNESS, SPEAKERS, read


class ClickReturn(unittest.TestCase):
    def setUp(self):
        self.rows = read()

    def test_every_condition_is_saved(self):
        keys = {(r["sound"], r["speaker"], r["loudness"]) for r in self.rows}
        self.assertEqual((len(keys), len(self.rows)), (2*(1+len(SPEAKERS)*len(LOUDNESS)),)*2)

    def test_room_sound_alone(self):
        quiet = [(r["takes"], r["old_heard"], r["heard"]) for r in self.rows if r["speaker"] == "none"]
        self.assertEqual(quiet, [(754, 754, 0), (488, 488, 0)])

    def test_new_check_is_right_more_often_everywhere(self):
        for r in self.rows:
            if r["speaker"] != "none": self.assertGreater(r["right"], r["old_right"])

    def test_the_rule_was_missed_on_fresh_sound(self):
        # The plan asked for 99% at 0.2 and up. Keep the miss on record.
        heard = {g: min(r["heard"]/r["takes"] for r in self.rows if r["sound"] == "fresh" and r["loudness"] == g) for g in ("0.2", "0.4")}
        self.assertLess(heard["0.2"], 0.99)
        self.assertEqual(heard["0.4"], 1)


if __name__ == "__main__":
    unittest.main()
