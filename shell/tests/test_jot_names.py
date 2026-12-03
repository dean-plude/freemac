# SPDX-License-Identifier: GPL-3.0-or-later
"""Jot renames a note's file with its title only when the title named it,
and keeps its extension.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    from freemac_shell import jot
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")


class Names(unittest.TestCase):
    def saved_as(self, name, old, new):
        """The file's name after Jot saves the note with a new text."""
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, name)
            with open(path, "w") as f:
                f.write(old)
            row = mock.Mock(path=path, text=old)
            window = SimpleNamespace(save_timer=7, current=row, text=lambda: new, set_title=lambda _t: None,
                                     listbox=mock.Mock(get_children=lambda: [row]))
            with mock.patch.object(jot.GLib, "source_remove"):
                next(c for c in vars(jot).values() if isinstance(c, type) and hasattr(c, "save_now")).save_now(window)
            (left,) = os.listdir(folder)
            return left

    def test_follows_its_title(self):
        self.assertEqual(self.saved_as("Plan.txt", "Plan", "Party"), "Party.txt")
        self.assertEqual(self.saved_as("Plan 2.txt", "Plan", "Party"), "Party.txt")
        self.assertEqual(self.saved_as("New Note.txt", "", "Party"), "Party.txt")

    def test_keeps_its_extension(self):
        self.assertEqual(self.saved_as("Plan.md", "# Plan", "# Plan\nmore"), "Plan.md")
        self.assertEqual(self.saved_as("Plan.md", "# Plan", "# Party"), "Party.md")

    def test_keeps_the_users_own_name(self):
        self.assertEqual(self.saved_as("Planning budget 2026.txt", "Plan", "Plan\nmore"), "Planning budget 2026.txt")

    def test_a_year_is_not_jots_number(self):
        # freemac 1.304: "Report 2025" is a name the user gave, not Jot's
        # "Report 2", so a new title leaves it alone.
        self.assertEqual(self.saved_as("Report 2025.txt", "Report", "Summary"), "Report 2025.txt")
        self.assertFalse(jot.named_after("/n/Report 2025.txt", "Report"))
        self.assertFalse(jot.named_after("/n/Report 1.txt", "Report"))
        self.assertTrue(jot.named_after("/n/Report 12.txt", "Report"))
        self.assertTrue(jot.named_after("/n/Report 2025.txt", "Report 2025"))


if __name__ == "__main__":
    unittest.main()
