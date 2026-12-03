# SPDX-License-Identifier: GPL-3.0-or-later
"""A lone carriage return in an event's or a contact's text (pasted from an
old Mac file, say) is saved as a line break, so the text reads back whole
rather than cut where the CR was (freemac 1.304). Run from the repository
with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store, contacts_store  # noqa: E402


class LoneCR(unittest.TestCase):
    def test_event(self):
        event = calendar_store.Event("Lunch\rwith Sam", dt.datetime(2026, 12, 1, 12),
                                     dt.datetime(2026, 12, 1, 13), notes="one\rtwo\r\nthree",
                                     location="Room\r4")
        (again,) = calendar_store.parse(calendar_store.dump([event]))
        self.assertEqual(again.title, "Lunch\nwith Sam")
        self.assertEqual(again.notes, "one\ntwo\nthree")
        self.assertEqual(again.location, "Room\n4")

    def test_contact(self):
        card = contacts_store.Contact("Ann", "Lee")
        card.notes = "first\rsecond\r\nthird"
        card.job = "Chief\rcook"
        (again,) = contacts_store.parse(contacts_store.dump(card))
        self.assertEqual(again.notes, "first\nsecond\nthird")
        self.assertEqual(again.job, "Chief\ncook")
        self.assertEqual((again.first, again.last), ("Ann", "Lee"))


if __name__ == "__main__":
    unittest.main()
