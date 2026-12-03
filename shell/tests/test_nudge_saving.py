# SPDX-License-Identifier: GPL-3.0-or-later
"""Nudge's own changes don't undo what a sync wrote meanwhile.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import nudge, reminders_store as store  # noqa: E402


class Saving(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.object(store, "store_dir", lambda: tmp.name)
        patcher.start()
        self.addCleanup(patcher.stop)
        first = store.ReminderList("List", "blue", "one")
        first.reminders = [store.Reminder("A", "one", "a"), store.Reminder("Old", "one", "o")]
        store.save(first)
        win = self.win = mock.Mock(lists=store.load(), pending_reload=False)
        win.read = store.snapshot(win.lists) if hasattr(store, "snapshot") else None
        win.list_of = lambda r: next((l for l in win.lists if l.id == r.list_id), None)
        for name in ("_save", "commit", "replace"):
            setattr(win, name, getattr(nudge.Window, name).__get__(win))

    def sync(self, change):
        rlist = store.load()[0]
        change(rlist)
        store.save(rlist)

    def titles(self):
        return sorted(r.title for r in store.load()[0].reminders)

    def type(self, title):
        row = mock.Mock(reminder=self.win.lists[0].reminders[0])
        row.entry.get_text.return_value = title
        self.win.commit(row)

    def test_added_while_typing(self):
        self.sync(lambda l: l.reminders.append(store.Reminder("From phone", "one", "p")))
        self.type("A, typed")
        self.assertEqual(self.titles(), ["A, typed", "From phone", "Old"])
        self.type("A, again")
        self.assertEqual(self.titles(), ["A, again", "From phone", "Old"])

    def test_changed_and_deleted_while_typing(self):
        def change(rlist):
            rlist.name = "Renamed"
            rlist.reminders = [r for r in rlist.reminders if r.uid != "o"]
        self.sync(change)
        self.type("A, typed")
        self.assertEqual((self.titles(), store.load()[0].name), (["A, typed"], "Renamed"))

    def test_info_closed_after_reading_again(self):
        old = self.win.lists[0].reminders[0]
        self.win.lists = store.load()
        new = old.copy()
        new.notes = "typed"
        try:
            self.win.replace(old, new)
        except ValueError:
            pass
        self.assertEqual([r.notes for r in store.load()[0].reminders if r.uid == "a"], ["typed"])

    def test_delete_here(self):
        del self.win.lists[0].reminders[1]
        self.win._save(self.win.lists[0])
        self.assertEqual(self.titles(), ["A"])


if __name__ == "__main__":
    unittest.main()
