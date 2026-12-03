# SPDX-License-Identifier: GPL-3.0-or-later
"""A full disk doesn't wipe the desktop's settings.

    python3 -m unittest discover -s shell/tests
"""
import builtins
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import ini  # noqa: E402


class FullDisk(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = os.path.join(tmp.name, "wayfire.ini")
        with open(self.path, "w") as f:
            f.write("[core]\na = 1\nb = 2\n")

    def read(self):
        with open(self.path) as f:
            return f.read()

    def test_full(self):
        real = builtins.open

        def opened(path, mode="r", *args, **kwargs):
            f = real(path, mode, *args, **kwargs)
            if "w" not in mode:
                return f
            full = mock.MagicMock(wraps=f)
            full.__enter__.return_value = full
            full.__exit__.side_effect = lambda *_: f.close()
            full.write.side_effect = OSError("No space left on device")
            return full
        with mock.patch.object(ini, "open", opened, create=True), self.assertRaises(OSError):
            ini.ini_set(self.path, "core", "a", "9")
        self.assertEqual(self.read(), "[core]\na = 1\nb = 2\n")

    def test_written_in_place(self):
        inode = os.stat(self.path).st_ino
        ini.ini_set(self.path, "core", "a", "9")
        self.assertEqual((self.read(), os.stat(self.path).st_ino), ("[core]\na = 9\nb = 2\n", inode))
        self.assertEqual(os.listdir(os.path.dirname(self.path)), ["wayfire.ini"])

    def test_new_file(self):
        path = os.path.join(os.path.dirname(self.path), "in", "new.ini")
        ini.ini_set(path, "core", "a", "1")
        self.assertEqual(ini.ini_get(path, "core", "a"), "1")


if __name__ == "__main__":
    unittest.main()
