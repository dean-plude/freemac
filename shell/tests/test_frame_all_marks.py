# SPDX-License-Identifier: GPL-3.0-or-later
"""Frame saves the marks on every picture drawn on, not just the one shown.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import frame  # noqa: E402
from freemac_shell.frame import Gtk  # noqa: E402


class Marks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        win = self.win = mock.Mock(files=[os.path.join(self.folder, n) for n in ("a.png", "b.png")], index=0, page=0,
                                   document=None, marks_by_page={}, undo_marks=[], last_copy=None,
                                   unsaved={}, drawn_on={})
        for name in ("key", "marks", "_remember", "save_copy", "_save_copy_of", "_may_leave", "_copy_path"):
            if hasattr(frame.Viewer, name):
                setattr(win, name, getattr(frame.Viewer, name).__get__(win))
        win._save_picture = lambda target, *_: open(target, "w").close()
        self.draw(0)
        self.draw(1)

    def draw(self, index):
        self.win.index, self.win.original = index, f"picture {index}"
        self.win._remember()
        self.win.marks().append({"kind": "box"})

    def leave(self, answer):
        with mock.patch.object(frame.alert, "ask", return_value=answer) as ask:
            return self.win._may_leave(), ask.called

    def test_asks_about_the_other_picture(self):
        self.win.save_copy()
        self.assertEqual(self.leave(Gtk.ResponseType.CANCEL), (False, True))
        self.assertEqual(os.listdir(self.folder), ["b (marked up).png"])

    def test_saves_every_picture(self):
        self.assertEqual(self.leave(Gtk.ResponseType.OK), (True, True))
        self.assertEqual(sorted(os.listdir(self.folder)), ["a (marked up).png", "b (marked up).png"])
        self.assertEqual(self.leave(Gtk.ResponseType.OK), (True, False))

    def test_each_with_its_own_marks(self):
        self.win._save_picture = mock.Mock()
        self.leave(Gtk.ResponseType.OK)
        self.assertEqual([c.args[1] for c in self.win._save_picture.call_args_list], ["picture 0", "picture 1"])

    def test_stays_when_one_cannot_be_saved(self):
        self.win._save_picture = mock.Mock(side_effect=[OSError("full"), None])
        self.assertEqual(self.leave(Gtk.ResponseType.OK), (False, True))
        self.assertEqual(list(self.win.unsaved), [self.win.files[0]])

    def test_turned_then_drawn_on(self):
        self.win.show_current = frame.Viewer.show_current.__get__(self.win)
        plain = mock.Mock()
        plain.apply_embedded_orientation.return_value = plain
        with mock.patch.object(frame.pdf, "is_pdf", lambda _p: False), \
                mock.patch.object(frame, "GdkPixbuf") as pixbufs:
            pixbufs.Pixbuf.new_from_file.return_value = plain
            turned = self.win.original = mock.Mock()      # rotated, then drawn on
            self.win._remember()
            self.win.index = 0
            self.win.marks_by_page[self.win.key()] = []   # nothing drawn on this one
            self.win.show_current()
            self.assertIs(self.win.original, plain)
            self.win.index = 1
            self.win.show_current()
            self.assertIs(self.win.original, turned)


if __name__ == "__main__":
    unittest.main()
