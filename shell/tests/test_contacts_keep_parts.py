# SPDX-License-Identifier: GPL-3.0-or-later
"""Crew keeps what it doesn't show of a contact: middle names, prefix and
suffix, departments after the company, and an address's apartment or PO
box. Saving (and so syncing) a card no longer drops them. Run from the
repository with

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import contacts_store  # noqa: E402

CARD = ("BEGIN:VCARD\r\nVERSION:3.0\r\nN:Smith;John;Quincy;Dr.;Jr.\r\nFN:Dr. John Q. Smith Jr.\r\n"
        "ORG:Acme\\, Inc;Engineering;Tools\r\n"
        "ADR;TYPE=HOME:PO Box 7;Apt 4B;123 Main St;Springfield;IL;62701;USA\r\nEND:VCARD\r\n")


class KeepParts(unittest.TestCase):
    def test_round_trip(self):
        (card,) = contacts_store.parse(CARD)
        self.assertEqual((card.first, card.last, card.company), ("John", "Smith", "Acme, Inc"))
        self.assertEqual(card.addresses, [("home", "123 Main St, Apt 4B, PO Box 7", "Springfield", "IL", "62701", "USA")])
        text = contacts_store.dump(card)
        self.assertIn("N:Smith;John;Quincy;Dr.;Jr.", text)
        self.assertIn("ORG:Acme\\, Inc;Engineering;Tools", text)
        (back,) = contacts_store.parse(text)
        self.assertEqual((back.more_names, back.departments, back.addresses),
                         (card.more_names, card.departments, card.addresses))
        twin = card.copy()
        self.assertEqual((twin.more_names, twin.departments), (["Quincy", "Dr.", "Jr."], ["Engineering", "Tools"]))

    def test_plain_card_unchanged(self):
        card = contacts_store.Contact("Ada", "Lovelace", "Analytical Engines")
        text = contacts_store.dump(card)
        self.assertIn("N:Lovelace;Ada;;;", text)
        self.assertIn("ORG:Analytical Engines\r\n", text)
        self.assertNotIn("ORG", contacts_store.dump(contacts_store.Contact("Ada", "Lovelace")))


if __name__ == "__main__":
    unittest.main()
