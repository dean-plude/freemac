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


class Base(unittest.TestCase):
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
        for name in ("start", "save_now", "text", "look_again", "_names", "_remember", "_follow"):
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


class Keeps(Base):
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


class Renamed(Base):
    """freemac 1.304: Jot renames a note's file when its title changes, and
    Quick Note finds it under its new name rather than splitting the note."""

    def jot_renames(self, text):
        # As Jot's save does: rename to the title, then write in its place.
        new = os.path.join(self.folder, "Party.txt")
        os.rename(self.path, new)
        tmp = os.path.join(self.folder, ".Party.txt.tmp")
        with open(tmp, "w") as f:
            f.write(text)
        os.replace(tmp, new)
        return new

    def test_found_and_shown(self):
        new = self.jot_renames("Party\none")
        self.note.look_again()
        self.assertEqual((self.note.path, self.note.text()), (new, "Party\none"))
        self.type("Party\none\ntwo")
        self.assertEqual(os.listdir(self.folder), ["Party.txt"])
        self.assertEqual(self.texts(), ["Party\none\ntwo"])

    def test_renamed_while_typing_keeps_both(self):
        self.jot_renames("Party\none")
        self.type("Note\none!")
        self.assertEqual(self.texts(), ["Note\none!", "Party\none"])

    def test_gone_keeps_this_one(self):
        os.remove(self.path)
        self.type("Note\none!")
        self.assertEqual(self.texts(), ["Note\none!"])


class Window:
    """Jot's window, with no window to show it."""
    folder = None
    save_timer = None
    check_timer = None
    known = None

    def __init__(self, folder):
        self.folder = folder
        self.buffer = Buffer()
        self.rows = []
        self.listbox = mock.Mock(get_children=lambda: list(self.rows), add=self.rows.append,
                                 remove=self.rows.remove, prepend=lambda r: self.rows.insert(0, r))
        self.listbox.select_row = lambda row: self._selected(None, row)
        self.count = mock.Mock()
        self.stack = mock.Mock()
        self.current = None

    def set_title(self, _title):
        pass


for _name in ("reload", "text", "_show", "_selected", "save_now", "_style_title"):
    setattr(Window, _name, getattr(jot.Window, _name))
Window._style_title = lambda self: None
Window.changed_handler = None


class JotKeepsBoth(unittest.TestCase):
    """freemac 1.304: Jot, typed in while Quick Note changed the same note,
    keeps both rather than writing over Quick Note's change."""

    def test_both_are_kept(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Note.txt")
            with open(path, "w") as f:
                f.write("Note\none")
            patcher = mock.patch.object(jot, "Row", lambda p, _m, text: mock.Mock(path=p, text=text))
            patcher.start()
            self.addCleanup(patcher.stop)
            win = Window(folder)
            win.reload()
            win.buffer.set_text("Note\none typed in Jot")
            win.save_timer = 1
            with open(path, "w") as f:
                f.write("Note\none\nfrom Quick Note")
            win.reload()        # the folder changed: Jot keeps its typing
            with mock.patch.object(jot.GLib, "source_remove"):
                win.save_now()
            found = sorted(jot.read(os.path.join(folder, n)) for n in os.listdir(folder))
            self.assertEqual(found, ["Note\none\nfrom Quick Note", "Note\none typed in Jot"])


if __name__ == "__main__":
    unittest.main()
