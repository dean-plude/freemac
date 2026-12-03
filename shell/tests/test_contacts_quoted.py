# SPDX-License-Identifier: GPL-3.0-or-later
"""Older contact files (vCard 2.1) keep their accented letters and long notes.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import contacts_store as store  # noqa: E402

CARD = ("BEGIN:VCARD\r\nVERSION:2.1\r\n"
        "N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:M=C3=BCller;Jos=C3=A9\r\n"
        "ORG;ENCODING=QUOTED-PRINTABLE;CHARSET=ISO-8859-1:Caf=E9 A=3BB;Bar\r\n"
        "TEL;CELL:+1 555\r\n"
        "NOTE;ENCODING=QUOTED-PRINTABLE:One=0D=0Atwo a=3Db and =\r\nthree: more=\r\n and four\r\n"
        "X-PLACE;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:K=C3=B6ln=\r\n;x\r\n"
        "END:VCARD\r\n")


class Quoted(unittest.TestCase):
    def test_read(self):
        (card,) = store.parse(CARD)
        self.assertEqual((card.first, card.last, card.company, card.departments),
                         ("José", "Müller", "Café A;B", ["Bar"]))
        self.assertEqual(card.notes, "One\ntwo a=b and three: more and four")
        self.assertEqual(card.phones, [("mobile", "+1 555")])
        self.assertEqual(card.extra, ["X-PLACE:Köln;x"])

    def test_saved_and_read_again(self):
        (card,) = store.parse(CARD)
        (again,) = store.parse(store.dump(card))
        self.assertEqual((again.first, again.last, again.company, again.notes),
                         (card.first, card.last, card.company, card.notes))

    def test_plain_values_with_equals(self):
        (card,) = store.parse("BEGIN:VCARD\r\nN:a=41;b\r\nNOTE:x=\r\nTITLE:y\r\nEND:VCARD\r\n")
        self.assertEqual((card.last, card.notes, card.job), ("a=41", "x=", "y"))


if __name__ == "__main__":
    unittest.main()
