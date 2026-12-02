# SPDX-License-Identifier: GPL-3.0-or-later
"""Tide's own changes don't undo what a sync wrote meanwhile.

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store as store, tide  # noqa: E402

START = dt.datetime(2026, 12, 1, 9)


def event(title, uid, **more):
    return store.Event(title, START, START + dt.timedelta(hours=1), uid=uid, **more)


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict(os.environ, {"XDG_DATA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)

    def window(self, *events):
        """Tide's window without its widgets, showing these events."""
        store.save(events)
        win = mock.Mock(selected=None, undos=[], redos=[], editor=None)
        for name in ("_save", "_stamp", "replace_event", "delete_event", "undo", "delete_chosen"):
            member = getattr(tide.Window, name, None)
            if member is not None:
                setattr(win, name, member if name == "_stamp" else member.__get__(win))
        win.events = store.load()
        win.saved = [e.copy() for e in win.events]
        win.written = os.stat(store.store_path()).st_mtime_ns
        return win

    def sync(self, change):
        """Another program changes the file."""
        events = store.load()
        change(events)
        store.save(events)
        later = os.stat(store.store_path()).st_mtime_ns + 10**9
        os.utime(store.store_path(), ns=(later, later))

    def titles(self):
        return sorted(e.title for e in store.load())


class Saving(Base):
    def test_edit_while_synced(self):
        win = self.window(event("Mine", "1"), event("Old", "2"))
        edited = win.events[0].copy()
        edited.title = "Mine, edited"
        self.sync(lambda events: events.append(event("From server", "3")))
        win.replace_event(edited)
        self.assertEqual(self.titles(), ["From server", "Mine, edited", "Old"])

    def test_deleted_by_sync_stays_deleted(self):
        win = self.window(event("Mine", "1"), event("Gone", "2"))
        self.sync(lambda events: events.pop())
        win.replace_event(win.events[0].copy())
        self.assertEqual(self.titles(), ["Mine"])

    def test_unchanged_here_keeps_the_sync(self):
        win = self.window(event("Mine", "1"))

        def rename(events):
            events[0].title = "Renamed online"
        self.sync(rename)
        win.replace_event(win.events[0].copy())     # the editor closed, nothing edited
        self.assertEqual(self.titles(), ["Renamed online"])

    def test_delete_while_synced(self):
        win = self.window(event("Mine", "1"), event("Other", "2"))
        self.sync(lambda events: events.append(event("From server", "3")))
        win.delete_event(win.events[0])
        self.assertEqual(self.titles(), ["From server", "Other"])
        win.undo()
        self.assertEqual(self.titles(), ["From server", "Mine", "Other"])


class OneDate(Base):
    def setUp(self):
        super().setUp()
        series = event("Weekly", "w", repeat="WEEKLY")
        changed = event("Moved", "w")
        changed.start, changed.end = dt.datetime(2026, 12, 8, 11), dt.datetime(2026, 12, 8, 12)
        changed.extra = ["RECURRENCE-ID:20261208T090000"]
        self.win = self.window(series, changed)

    def december(self):
        return [(o.start.day, o.event.title) for o in
                store.occurrences(store.load(), dt.date(2026, 12, 1), dt.date(2026, 12, 21))]

    def test_edit(self):
        edited = self.win.events[1].copy()
        edited.title = "Moved, renamed"
        self.win.replace_event(edited)
        self.assertEqual(self.december(), [(1, "Weekly"), (8, "Moved, renamed"), (15, "Weekly")])

    def test_delete_the_changed_date(self):
        self.win.delete_event(self.win.events[1])
        self.assertEqual(self.december(), [(1, "Weekly"), (15, "Weekly")])

    def test_delete_the_one_chosen(self):
        self.win.selected = ("w", "20261208T090000")
        self.win.delete_chosen()
        self.assertEqual(self.december(), [(1, "Weekly"), (15, "Weekly")])

    def test_opened_from_an_alert(self):
        for day, key in ((1, ("w", "")), (8, ("w", "20261208T090000")), (9, ("w", ""))):
            self.assertEqual(store.key_on(self.win.events, "w", dt.date(2026, 12, day)), key)

    def test_delete_the_series(self):
        self.win.delete_event(self.win.events[0])
        self.assertEqual(store.load(), [])


if __name__ == "__main__":
    unittest.main()
