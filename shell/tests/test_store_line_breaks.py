# SPDX-License-Identifier: GPL-3.0-or-later
"""Tide's events, Nudge's reminders and Crew's contacts keep every character
of their text when saved and read back. Only CR and LF end an iCalendar or
vCard line; a form feed, U+0085 or U+2028 pasted into a title or a note is
part of it. Run from the repository with

    python3 -m unittest discover -s shell/tests
"""
import datetime as dt
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import calendar_store, contacts_store, reminders_store  # noqa: E402

ODD = "Buy milk and eggs\x0cthen\x85bread"


class LineBreaks(unittest.TestCase):
    def test_reminder(self):
        rlist = reminders_store.ReminderList("Home")
        reminder = reminders_store.Reminder(ODD, rlist.id)
        reminder.notes = "first second"
        rlist.reminders = [reminder]
        back = reminders_store.parse(reminders_store.dump(rlist), rlist.id).reminders
        self.assertEqual([(r.title, r.notes) for r in back], [(ODD, "first second")])

    def test_event(self):
        start = dt.datetime(2026, 12, 2, 9, 0)
        event = calendar_store.Event(ODD, start, start + dt.timedelta(hours=1))
        back = calendar_store.parse(calendar_store.dump([event]))
        self.assertEqual([e.title for e in back], [ODD])

    def test_contact(self):
        card = contacts_store.Contact("Ada", "Lovelace")
        card.notes = ODD
        back = contacts_store.parse(contacts_store.dump(card))
        self.assertEqual([c.notes for c in back], [ODD])

    def test_line_endings_and_folding_still_work(self):
        text = "BEGIN:VCARD\r\nVERSION:3.0\nN:Lovelace;Ada;;;\rFN:Ada Lovelace\r\nNOTE:one \r\n two\r\nEND:VCARD\r\n"
        (card,) = contacts_store.parse(text)
        self.assertEqual((card.first, card.last, card.notes), ("Ada", "Lovelace", "one two"))


if __name__ == "__main__":
    unittest.main()
