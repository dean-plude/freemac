# SPDX-License-Identifier: GPL-3.0-or-later
"""AppleScript's dialogs (freemac 1.326): freemac-script-dialog answers
"display dialog" with the button pressed and the text typed, a cancel
button and a closed dialog as cancelled, "giving up after" as gave_up, and
"choose from list" with the items chosen. Each dialog is answered by a
timer, as a person would. Run from the repository with

    xvfb-run python3 -m unittest discover -s shell/tests
"""
import contextlib
import io
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

try:
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import GLib, Gtk
    HAVE_GTK = Gtk.init_check(sys.argv)[0]
except (ImportError, ValueError):
    HAVE_GTK = False

from freemac_shell import script_dialog  # noqa: E402


@unittest.skipUnless(HAVE_GTK, "needs GTK and a display")
class ScriptDialogTest(unittest.TestCase):
    def ask(self, req, answer):
        """Shows the dialog; once it's up, answer(dialog) acts as the person."""
        def act():
            shown = [w for w in Gtk.Window.list_toplevels() if isinstance(w, Gtk.Dialog) and w.get_visible()]
            if not shown:
                return True
            answer(shown[0])
            return False
        GLib.timeout_add(50, act)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            from freemac_shell import alert
            kind = req["kind"]
            if kind in ("dialog", "alert"):
                script_dialog.dialog(req, Gtk, GLib, alert)
            elif kind in ("file", "folder", "save"):
                script_dialog.choose_file(req, Gtk)
            else:
                script_dialog.choose_from_list(req, Gtk)
        return json.loads(out.getvalue())

    @staticmethod
    def entry(dialog):
        found = []

        def walk(w):
            if isinstance(w, Gtk.Entry):
                found.append(w)
            if isinstance(w, Gtk.Container):
                for c in w.get_children():
                    walk(c)
        walk(dialog)
        return found[0]

    def test_answer_and_button(self):
        def answer(d):
            self.entry(d).set_text("Dean")
            d.response(2)       # the second button, OK
        got = self.ask({"kind": "dialog", "text": "Your name?", "buttons": ["Cancel", "OK"],
                        "default": "OK", "cancel": "Cancel", "answer": ""}, answer)
        self.assertEqual(got, {"button": "OK", "text": "Dean"})

    def test_cancel_button(self):
        got = self.ask({"kind": "dialog", "text": "Quit?", "buttons": ["Cancel", "OK"],
                        "cancel": "Cancel"}, lambda d: d.response(1))
        self.assertEqual(got, {"cancelled": True})

    def test_closed_without_a_cancel_button(self):
        got = self.ask({"kind": "alert", "text": "Saved", "buttons": ["OK"]},
                       lambda d: d.response(Gtk.ResponseType.DELETE_EVENT))
        self.assertEqual(got, {"cancelled": True})

    def test_giving_up(self):
        got = self.ask({"kind": "dialog", "text": "Still there?", "buttons": ["OK"], "giving_up_after": 0.2},
                       lambda d: None)
        self.assertEqual(got, {"button": "", "gave_up": True})

    def test_choose_from_list(self):
        got = self.ask({"kind": "list", "items": ["One", "Two", "Three"], "default_items": ["Two"]},
                       lambda d: d.response(Gtk.ResponseType.OK))
        self.assertEqual(got, {"items": ["Two"]})

    def test_list_cancelled(self):
        got = self.ask({"kind": "list", "items": ["One"]}, lambda d: d.response(Gtk.ResponseType.CANCEL))
        self.assertEqual(got, {"cancelled": True})

    def test_save_names_a_new_file(self):
        """"choose file name" (1.360): the save dialog opens where it was
        asked to with the name it was given, and answers the new file's path."""
        import tempfile
        with tempfile.TemporaryDirectory() as where:
            got = self.ask({"kind": "save", "prompt": "Export", "location": where, "name": "Garden plan.md"},
                           lambda d: d.response(Gtk.ResponseType.ACCEPT))
            self.assertEqual(got, {"paths": [os.path.join(where, "Garden plan.md")]})

    def test_save_cancelled(self):
        got = self.ask({"kind": "save", "name": "x.md"}, lambda d: d.response(Gtk.ResponseType.CANCEL))
        self.assertEqual(got, {"cancelled": True})


if __name__ == "__main__":
    unittest.main()
