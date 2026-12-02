# SPDX-License-Identifier: GPL-3.0-or-later
"""Saving as "Deck" beside Deck.lantern asks before replacing it.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import lantern, ledger, savesheet
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")

OK = savesheet.Gtk.ResponseType.ACCEPT


class Endings(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        self.asked = []

    def save_as(self, window_class, name, replace, answer=OK):
        """The path written to, with name typed in the sheet (or the browser)."""
        answers = [answer, savesheet.Gtk.ResponseType.CANCEL]   # a refused replace asks again: cancel then

        def build(_parent, _name, _folder):
            where = mock.Mock(get_active=lambda: 0)
            return mock.Mock(run=lambda: answers.pop(0)), mock.Mock(get_text=lambda: name), where, [["", "", self.folder]]

        def confirm(_parent, path):
            self.asked.append(os.path.basename(path))
            return replace
        window = mock.Mock(path=None, editing=None, doc={}, _stem=lambda: "Untitled")
        window.write.side_effect = lambda path: True
        with mock.patch.object(savesheet, "build", build), mock.patch.object(savesheet, "_confirm_replace", confirm), \
                mock.patch.object(savesheet, "_full_browser", lambda *_: os.path.join(self.folder, name)):
            window_class.save_as(window)
        return [os.path.basename(c.args[0]) for c in window.write.call_args_list]

    def make(self, name):
        with open(os.path.join(self.folder, name), "w"):
            pass

    def test_asks_first(self):
        for window, ending in ((lantern.Window, ".lantern"), (ledger.Window, ".ledger")):
            for answer in (OK, savesheet.EXPAND):
                self.make("Deck" + ending)
                self.asked = []
                self.assertEqual(self.save_as(window, "Deck", False, answer), [])
                self.assertEqual(self.asked, ["Deck" + ending])
                self.assertEqual(self.save_as(window, "Deck", True, answer), ["Deck" + ending])

    def test_new_name(self):
        self.assertEqual(self.save_as(lantern.Window, "New", False), ["New.lantern"])
        self.assertEqual(self.save_as(lantern.Window, "New.LANTERN", False), ["New.LANTERN"])
        self.assertEqual(self.save_as(ledger.Window, "New.csv", False), ["New.csv"])
        self.assertEqual(self.asked, [])


if __name__ == "__main__":
    unittest.main()
