# SPDX-License-Identifier: GPL-3.0-or-later
"""Installing a Mac app again keeps the one there until the new one is whole,
and an app with % in its name can be opened.

    python3 -m unittest discover -s shell/tests
"""
import os
import plistlib
import shutil
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import macapps  # noqa: E402


class Reinstall(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        self.apps = os.path.join(self.root, "Applications")
        for patcher in (mock.patch.object(macapps, "places", lambda _s: (self.apps, os.path.join(self.root, "data"))),
                        mock.patch.object(macapps, "refresh")):
            patcher.start()
            self.addCleanup(patcher.stop)

    def app(self, version, name="Thing.app"):
        contents = os.path.join(self.root, version, name, "Contents")
        os.makedirs(contents)
        with open(os.path.join(contents, "Info.plist"), "wb") as f:
            plistlib.dump({"CFBundleName": "Thing", "CFBundleShortVersionString": version}, f)
        return os.path.join(self.root, version, name)

    def installed(self):
        with open(os.path.join(self.apps, "Thing.app", "Contents", "Info.plist"), "rb") as f:
            return plistlib.load(f)["CFBundleShortVersionString"]

    def test_new_version(self):
        macapps.install(self.app("1"))
        macapps.install(self.app("2"))
        self.assertEqual((self.installed(), os.listdir(self.apps)), ("2", ["Thing.app"]))

    def test_disk_full(self):
        macapps.install(self.app("1"))
        new = self.app("2")
        with mock.patch.object(shutil, "copytree", side_effect=OSError("No space left on device")):
            with self.assertRaises(OSError):
                macapps.install(new)
        self.assertEqual((self.installed(), os.listdir(self.apps)), ("1", ["Thing.app"]))

    def test_percent(self):
        macapps.install(self.app("1", "100% Fun.app"))
        folder = os.path.join(self.root, "data", "applications")
        with open(os.path.join(folder, os.listdir(folder)[0])) as f:
            line = next(l for l in f if l.startswith("Exec="))
        self.assertIn('/100%% Fun.app" %F', line)


if __name__ == "__main__":
    unittest.main()
