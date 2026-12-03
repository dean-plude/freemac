# SPDX-License-Identifier: GPL-3.0-or-later
"""Jot shows what another window (Quick Note) wrote to the note it has open,
so its next save doesn't undo it.

    python3 -m unittest discover -s shell/tests
"""
import contextlib
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import jot  # noqa: E402


class Buffer:
    """A text buffer, with no window to show it."""
    text = ""

    def set_text(self, text):
        self.text = text

    def get_text(self, *_):
        return self.text

    def get_start_iter(self):
        return None
    get_end_iter = get_start_iter

    def place_cursor(self, _at):
        pass

    @contextlib.contextmanager
    def handler_block(self, _handler):
        yield


class Rereads(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = os.path.join(tmp.name, "Note.txt")
        self.write("Note\none")
        rows = []
        listbox = mock.Mock(get_children=lambda: list(rows), add=rows.append, remove=rows.remove)
        win = self.win = mock.Mock(folder=tmp.name, listbox=listbox, buffer=Buffer(), save_timer=None,
                                   current=None)
        for name in ("reload", "text", "_show", "_check_folder", "_selected"):
            if hasattr(jot.Window, name):
                setattr(win, name, getattr(jot.Window, name).__get__(win))
        listbox.select_row = lambda row: win._selected(None, row)
        patcher = mock.patch.object(jot, "Row", lambda path, _m, text: mock.Mock(path=path, text=text))
        patcher.start()
        self.addCleanup(patcher.stop)
        win.reload()
        self.assertEqual(win.text(), "Note\none")

    def write(self, text):
        with open(self.path, "w") as f:
            f.write(text)

    def test_changed_elsewhere(self):
        self.write("Note\none\ntwo")
        self.win.reload(keep=self.path)
        self.assertEqual(self.win.text(), "Note\none\ntwo")
        self.write("Note\nthree")
        self.win._check_folder()
        self.assertEqual(self.win.text(), "Note\nthree")

    def test_typing_is_kept(self):
        self.win.buffer.set_text("Note\none typed")
        self.win.save_timer = 1
        self.win.reload()
        self.assertEqual(self.win.text(), "Note\none typed")


if __name__ == "__main__":
    unittest.main()
