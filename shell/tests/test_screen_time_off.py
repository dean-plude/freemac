# SPDX-License-Identifier: GPL-3.0-or-later
"""Deleting an account takes its Screen Time with it. freemac-users-helper
deletes the account first and then asks freemac-screen-time-helper to turn
Screen Time off, which refused a name with no account, so the limits, the
day's grants and the usage history stayed for a new account of the same
name. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import importlib.machinery
import importlib.util
import os
import sys
import tempfile
import unittest
from unittest import mock

HELPER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay",
                      "usr", "libexec", "freemac-screen-time-helper")


def load():
    # No __pycache__ beside the helper in the image's overlay.
    sys.dont_write_bytecode = True
    loader = importlib.machinery.SourceFileLoader("screen_time_helper", HELPER)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class Off(unittest.TestCase):
    def setUp(self):
        self.helper = load()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.settings = os.path.join(tmp.name, "etc")
        self.shared = os.path.join(tmp.name, "var")
        os.makedirs(os.path.join(self.shared, "sam"))
        os.makedirs(self.settings)
        for path in (os.path.join(self.settings, "sam.json"), os.path.join(self.shared, "sam.grants.json"),
                     os.path.join(self.shared, "sam", "2026-12-01.json")):
            open(path, "w").close()
        for name, value in (("SETTINGS", self.settings), ("SHARED", self.shared)):
            patcher = mock.patch.object(self.helper, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        patcher = mock.patch.object(self.helper.os, "geteuid", return_value=0)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_after_the_account_is_deleted(self):
        with mock.patch.object(self.helper.pwd, "getpwnam", side_effect=KeyError("sam")):
            self.helper.main(["off", "sam"])
        self.assertEqual((os.listdir(self.settings), os.listdir(self.shared)), ([], []))

    def test_other_commands_still_need_an_account(self):
        with mock.patch.object(self.helper.pwd, "getpwnam", side_effect=KeyError("x")), self.assertRaises(SystemExit):
            self.helper.main(["set", "nobody-here-1"])
        with self.assertRaises(SystemExit):
            self.helper.main(["off", "../etc"])


if __name__ == "__main__":
    unittest.main()
