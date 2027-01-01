from pathlib import Path
import plistlib
import unittest

from check_bundles import undeclared


class PrivacyManifest(unittest.TestCase):
    def setUp(self):
        self.manifest = plistlib.loads(Path("Apps/PrivacyInfo.xcprivacy").read_bytes())

    def test_declared_apis_pass(self):
        self.assertEqual(undeclared(["_mach_absolute_time", "_OBJC_CLASS_$_NSUserDefaults", "_memcpy"], self.manifest), [])

    def test_a_new_restricted_api_is_named(self):
        self.assertEqual(undeclared(["_stat", "_statfs"], self.manifest), ["DiskSpace", "FileTimestamp"])

    def test_an_entry_without_a_reason_does_not_count(self):
        empty = {"NSPrivacyAccessedAPITypes": [{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults"}]}
        self.assertEqual(undeclared(["_OBJC_CLASS_$_NSUserDefaults"], empty), ["UserDefaults"])


if __name__ == "__main__":
    unittest.main()
