# SPDX-License-Identifier: GPL-3.0-or-later
"""A file that can't be read isn't left cut off in a backup; the last good
copy is kept.

    python3 -m unittest discover -s shell/tests
"""
import builtins
import errno
import os
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import backup_store as store  # noqa: E402

BIG = b"x" * (store.CHUNK * 3)


class ReadErrors(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.drive, self.home = os.path.join(tmp.name, "drive"), os.path.join(tmp.name, "home")
        os.makedirs(self.drive)
        os.makedirs(self.home)
        for name in ("free", ):
            patcher = mock.patch.object(store, name, lambda _root: 10**15)
            patcher.start()
            self.addCleanup(patcher.stop)

    def write(self, name, data):
        with open(os.path.join(self.home, name), "wb") as f:
            f.write(data)

    def back_up(self, bad=None):
        real = builtins.open

        def opened(path, mode="r", *args, **kwargs):
            f = real(path, mode, *args, **kwargs)
            if bad and mode == "rb" and os.path.basename(path) == bad:
                wrapped = mock.MagicMock(wraps=f)
                wrapped.__enter__.return_value = wrapped
                wrapped.__exit__.side_effect = lambda *_: f.close()
                wrapped.read.side_effect = [BIG[:store.CHUNK], OSError(errno.EIO, "Input/output error")]
                return wrapped
            return f
        with mock.patch.object(store, "open", opened, create=True):
            return store.back_up(self.drive, source=self.home)

    def test_not_cut_off(self):
        self.write("a", BIG)
        self.write("b", b"fine")
        made = self.back_up(bad="a")
        self.assertEqual([e[0] for e in made["errors"]], ["a"])
        self.assertEqual(os.listdir(made["path"]), ["b"])

    def test_last_good_copy(self):
        self.write("a", b"good")
        self.back_up()
        self.write("a", BIG)
        os.utime(os.path.join(self.home, "a"), (time.time() + 60,) * 2)
        made = self.back_up(bad="a")
        with open(os.path.join(made["path"], "a"), "rb") as f:
            self.assertEqual(f.read(), b"good")
        self.assertEqual([e[0] for e in made["errors"]], ["a"])


if __name__ == "__main__":
    unittest.main()
