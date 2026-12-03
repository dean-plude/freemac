# SPDX-License-Identifier: GPL-3.0-or-later
"""Copying works on a drive or server that can't store permissions.

    python3 -m unittest discover -s shell/tests
"""
import errno
import os
import sys
import tempfile
import threading
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import transfer  # noqa: E402


class Copy(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.src, self.dest = os.path.join(tmp.name, "src"), os.path.join(tmp.name, "dest")
        os.makedirs(os.path.join(self.src, "in"))
        with open(os.path.join(self.src, "in", "a"), "w") as f:
            f.write("text")
        os.chmod(os.path.join(self.src, "in", "a"), 0o640)

    def copy(self):
        kind = next(c for c in vars(transfer).values() if isinstance(c, type) and "_copy" in vars(c))
        job = mock.Mock(stopped=threading.Event(), copied=0, index=0)
        job._copy = kind._copy.__get__(job)
        job._copy(self.src, self.dest)
        with open(os.path.join(self.dest, "in", "a")) as f:
            return f.read(), os.stat(f.name).st_mode & 0o777

    def test_not_supported(self):
        with mock.patch.object(transfer.shutil.os, "chmod", side_effect=OSError(errno.ENOTSUP, "not supported")):
            self.assertEqual(self.copy()[0], "text")

    def test_kept_where_they_can_be(self):
        self.assertEqual(self.copy(), ("text", 0o640))


if __name__ == "__main__":
    unittest.main()
