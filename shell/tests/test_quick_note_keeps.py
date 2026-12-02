# SPDX-License-Identifier: GPL-3.0-or-later
"""Quick Note doesn't erase what Jot wrote to the note it shows.

    python3 -m unittest discover -s shell/tests
"""
import contextlib
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import jot, quick_note  # noqa: E402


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


class Keeps(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        self.path = os.path.join(self.folder, "Note.txt")
        self.write("Note\none")
        for patcher in (mock.patch.object(quick_note, "write_prefs"),
                        mock.patch.object(quick_note.GLib, "source_remove")):
            patcher.start()
            self.addCleanup(patcher.stop)
        note = self.note = mock.Mock(jot=jot, folder=self.folder, buffer=Buffer(), save_timer=None, path=None)
        for name in ("start", "save_now", "text", "look_again"):
            if hasattr(quick_note.QuickNote, name):
                setattr(note, name, getattr(quick_note.QuickNote, name).__get__(note))
        note.start(self.path)

    def write(self, text):
        with open(self.path, "w") as f:
            f.write(text)

    def type(self, text):
        self.note.buffer.set_text(text)
        self.note.save_timer = 1
        self.note.save_now()

    def texts(self):
        return sorted(jot.read(os.path.join(self.folder, n)) for n in os.listdir(self.folder))

    def test_both_are_kept(self):
        self.write("Note\none\nfrom Jot")
        self.type("Note\none!")
        self.assertEqual(self.texts(), ["Note\none\nfrom Jot", "Note\none!"])
        self.type("Note\none!!")
        self.assertEqual(self.texts(), ["Note\none\nfrom Jot", "Note\none!!"])

    def test_shown_again(self):
        self.write("Note\none\nfrom Jot")
        self.note.look_again()
        self.assertEqual(self.note.text(), "Note\none\nfrom Jot")
        self.type("Note\none\nfrom Jot!")
        self.assertEqual(self.texts(), ["Note\none\nfrom Jot!"])

    def test_alone(self):
        self.type("Note\ntwo")
        self.type("Renamed\ntwo")
        self.assertEqual(os.listdir(self.folder), ["Renamed.txt"])


if __name__ == "__main__":
    unittest.main()
