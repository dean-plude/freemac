# SPDX-License-Identifier: GPL-3.0-or-later
"""Crew adds a person and edits one, through its window as a person does:
New Contact, type, Done; then Edit, change, Done. Both used to crash with
UnboundLocalError before 1.317 (a loop variable named region hid the
region module). Needs a display (Xvfb will do):

    xvfb-run -a python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
    raise unittest.SkipTest("needs a display")
try:
    from freemac_shell import contacts_store as store
    from freemac_shell import crew
except (ImportError, ValueError):   # no gi bindings for this Python
    raise unittest.SkipTest("needs Python's gi bindings")

Gtk = crew.Gtk


def button(widget, label):
    """The button in widget showing label."""
    if isinstance(widget, Gtk.Button) and widget.get_label() == label:
        return widget
    if isinstance(widget, Gtk.Container):
        for child in widget.get_children():
            found = button(child, label)
            if found:
                return found
    return None


def settle():
    while Gtk.events_pending():
        Gtk.main_iteration_do(False)


class Editing(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # one application for both tests: with a session bus, a second one by
        # the same id would find the first's object still exported there
        cls.app = Gtk.Application(application_id="org.freemac.CrewTest")
        cls.app.register(None)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.old = os.environ.get("XDG_DATA_HOME")
        os.environ["XDG_DATA_HOME"] = tmp.name
        self.addCleanup(self.restore)
        self.win = crew.Window(self.app)
        self.addCleanup(self.win.destroy)
        settle()

    def restore(self):
        if self.old is None:
            os.environ.pop("XDG_DATA_HOME", None)
        else:
            os.environ["XDG_DATA_HOME"] = self.old

    def add_person(self):
        self.win.new_contact()
        settle()
        card = self.win.card
        self.assertTrue(card.editing)
        card.first.set_text("Ada")
        card.last.set_text("Lovelace")
        card.phone_rows[0][1].set_text("555 0100")
        button(card, "add address").clicked()   # as clicking "add address"
        settle()
        _kind, (street, city, state, code, country) = card.address_rows[-1]
        for entry, text in ((street, "1 Main St"), (city, "Springfield"), (state, "IL"), (code, "62701"),
                            (country, "USA")):
            entry.set_text(text)
        card.birthday.set_text("")
        self.assertTrue(self.win.finish_editing())
        settle()

    def test_add(self):
        self.add_person()
        (saved,) = store.load()
        self.assertEqual((saved.first, saved.last), ("Ada", "Lovelace"))
        self.assertEqual(saved.phones, [("mobile", "555 0100")])
        self.assertEqual(saved.addresses, [("home", "1 Main St", "Springfield", "IL", "62701", "USA")])
        self.assertFalse(self.win.card.editing)   # the saved card, shown to read, with its address

    def test_edit(self):
        self.add_person()
        self.win.toggle_editing()              # Edit
        settle()
        card = self.win.card
        self.assertTrue(card.editing)
        self.assertEqual(card.first.get_text(), "Ada")
        card.phone_rows[0][1].set_text("555 0199")
        card.company.set_text("Analytical Engines")
        self.win.toggle_editing()              # Done
        settle()
        (saved,) = store.load()
        self.assertEqual(saved.phones, [("mobile", "555 0199")])
        self.assertEqual(saved.company, "Analytical Engines")
        self.assertEqual(saved.addresses[0][2:4], ("Springfield", "IL"))


if __name__ == "__main__":
    unittest.main()
