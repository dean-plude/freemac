# SPDX-License-Identifier: GPL-3.0-or-later
"""The installer refuses a user name that can't be made, before the disk is
erased.

    python3 -m unittest discover -s shell/tests
"""
import grp
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import keel, keel_backend  # noqa: E402


class Names(unittest.TestCase):
    def check(self, name):
        with mock.patch.object(keel_backend, "disks", lambda: [{"path": "/dev/x"}]):
            keel_backend.validate({"disk": "/dev/x", "username": name, "hostname": "pc", "password": "secret"})

    def problem(self, name):
        def entry(text):
            return mock.Mock(get_text=lambda: text)
        window = mock.Mock(username=entry(name), hostname=entry("pc"), password=entry("secret"),
                           password2=entry("secret"))
        return keel.Keel.account_problem(window)

    def test_taken(self):
        grp.getgrnam("staff")
        for name in ("staff", "users", "sudo", "guest", "root"):
            with self.assertRaises(keel_backend.InstallError):
                self.check(name)
            self.assertIsNotNone(self.problem(name))

    def test_free(self):
        self.check("zz-nobody-has-this")
        self.assertIsNone(self.problem("zz-nobody-has-this"))


if __name__ == "__main__":
    unittest.main()
