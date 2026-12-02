# SPDX-License-Identifier: GPL-3.0-or-later
"""A person's backups are theirs alone.

    python3 -m unittest discover -s shell/tests
"""
import os
import stat
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import backup_store as store  # noqa: E402


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.drive, self.home = os.path.join(tmp.name, "drive"), os.path.join(tmp.name, "home")
        os.makedirs(self.drive)
        os.makedirs(self.home)
        with open(os.path.join(self.home, "doc"), "w") as f:
            f.write("x")
        for patcher in (mock.patch.object(store, "free", lambda _root: 10**15),
                        mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": os.path.join(tmp.name, "config")})):
            patcher.start()
            self.addCleanup(patcher.stop)


class Private(Base):
    def test_new_and_existing(self):
        base = store.folder_on(self.drive)
        store.back_up(self.drive, source=self.home)
        self.assertEqual(stat.S_IMODE(os.stat(base).st_mode), 0o700)
        os.chmod(base, 0o755)
        store.back_up(self.drive, source=self.home)
        self.assertEqual(stat.S_IMODE(os.stat(base).st_mode), 0o700)


if __name__ == "__main__":
    unittest.main()
