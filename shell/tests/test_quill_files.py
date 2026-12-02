# SPDX-License-Identifier: GPL-3.0-or-later
"""Quill reads and saves UTF-16 text whole, and doesn't open a file it would
cut short.

    python3 -m unittest discover -s shell/tests
"""
import codecs
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import quill
    gi_buffer = quill.GtkSource.Buffer
except (ImportError, ValueError, AttributeError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")

TEXT = "Hello world\r\nline two €"


class Files(unittest.TestCase):
    def open_and_save(self, raw):
        """(whether it opened, the file's bytes after saving it)."""
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(quill.Gtk.RecentManager, "get_default"):
            path = os.path.join(folder, "a.txt")
            with open(path, "wb") as f:
                f.write(raw)
            window = mock.Mock(buffer=gi_buffer(), path=None, encoding="utf-8")
            opened = quill.Editor.load(window, path)
            if opened:
                quill.Editor.write(window, path)
            with open(path, "rb") as f:
                return opened, f.read()

    def test_round_trip(self):
        for raw in (codecs.BOM_UTF16_LE + TEXT.encode("utf-16-le"), codecs.BOM_UTF16_BE + TEXT.encode("utf-16-be"),
                    TEXT.encode(), b""):
            self.assertEqual(self.open_and_save(raw), (True, raw))

    def test_not_text(self):
        for raw in (b"before\0after", codecs.BOM_UTF16_LE + b"a", codecs.BOM_UTF16_LE + "a\0b".encode("utf-16-le")):
            self.assertEqual(self.open_and_save(raw), (False, raw))

    def test_latin1(self):
        self.assertEqual(self.open_and_save(b"caf\xe9"), (True, "café".encode()))


if __name__ == "__main__":
    unittest.main()
