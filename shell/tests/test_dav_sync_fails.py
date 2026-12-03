# SPDX-License-Identifier: GPL-3.0-or-later
"""A sync that fails partway never makes the next one delete things online.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store, dav, dav_sync  # noqa: E402

EVENT = ("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:%s\r\nSUMMARY:%s\r\nDTSTART:20261201T090000\r\n"
         "DTEND:20261201T100000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
A, B = "https://dav.example/a/", "https://dav.example/b/"


class Server:
    """Two calendars; listing or fetching one can be made to fail."""

    def __init__(self):
        self.items = {A: {A + "1.ics": EVENT % ("1", "Keep me")}, B: {}}
        self.fail, self.deleted = None, []

    def calendars(self, *_):
        return [(A, "A", "", {"VEVENT"}), (B, "B", "", {"VEVENT"})]

    def list_items(self, _client, url, _suffix):
        if self.fail == url:
            raise dav.DavError("The server took too long.")
        return {href: "etag" for href in self.items[url]}

    def fetch(self, _client, url, wanted, _kind):
        return {href: (self.items[url][href], "etag") for href in wanted}

    def delete(self, _client, href, _etag):
        self.deleted.append(href)
        for items in self.items.values():
            items.pop(href, None)


class Fails(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.server = Server()
        self.account = dav_sync.Account(id="acc", calendars=True, reminders=False, contacts=False)
        env = {k: os.path.join(tmp.name, k) for k in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "HOME")}
        for patcher in (mock.patch.dict(os.environ, env),
                        mock.patch.object(dav, "discover_calendars", self.server.calendars),
                        mock.patch.object(dav, "list_items", self.server.list_items),
                        mock.patch.object(dav, "fetch", self.server.fetch),
                        mock.patch.object(dav, "delete", self.server.delete)):
            patcher.start()
            self.addCleanup(patcher.stop)
        self.assertTrue(calendar_store.store_path().startswith(tmp.name))

    def sync(self):
        return dav_sync.sync_account(self.account, "pw", [self.account])

    def here(self):
        return [e.title for e in calendar_store.load()]

    def check(self):
        self.sync()
        self.assertEqual((self.server.deleted, self.here()), ([], ["Keep me"]))

    def test_second_calendar_fails(self):
        self.server.fail = B
        with self.assertRaises(dav.DavError):
            self.sync()
        self.server.fail = None
        self.check()

    def test_cannot_save_here(self):
        with mock.patch.object(calendar_store, "save", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                self.sync()
        self.check()

    def test_deleting_here_still_deletes_there(self):
        self.sync()
        calendar_store.save([])
        self.sync()
        self.assertEqual(self.server.deleted, [A + "1.ics"])


if __name__ == "__main__":
    unittest.main()
