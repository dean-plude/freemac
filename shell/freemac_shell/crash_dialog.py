# SPDX-License-Identifier: GPL-3.0-or-later
"""freemac-crash-reporter: the window that says an app quit unexpectedly.

freemac-agents starts it with the path of the report it just saved
(crash_reports.py). It shows the app's icon and name with three buttons:
Ignore, Report… (the whole report, to read or copy) and Reopen (opens the
app again, the default).

    freemac-crash-reporter REPORT.crash

Original freemac code.
"""
import os
import subprocess
import sys

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402

from . import alert, apps, crash_reports, style  # noqa: E402

REPORT = 1


def icon_for(data):
    app = data.get("app")
    if app:
        try:
            from . import macapps
            pixbuf = macapps.cached_icon(app, 128)
            if pixbuf is not None:
                return pixbuf
        except Exception:
            pass
        return Gio.ThemedIcon.new("application-x-executable")
    desktop = data.get("desktop")
    if desktop:
        try:
            info = Gio.DesktopAppInfo.new(desktop)
        except TypeError:
            info = None
        if info is not None and info.get_icon() is not None:
            return info.get_icon()
    return Gio.ThemedIcon.new("application-x-executable")


def reopen(data):
    """Open the app again; False when it can't be."""
    app = data.get("app")
    if app:
        if not os.path.isdir(app):
            return False
        subprocess.Popen(["freemac-mac-app", "open", app], start_new_session=True)
        return True
    desktop = data.get("desktop")
    return bool(desktop) and apps.launch(desktop)


def show_report(text, name):
    """The report in a window of its own, to read and copy."""
    window = Gtk.Window(title=f"Problem Report for {name}")
    window.set_default_size(640, 520)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=14)
    lead = Gtk.Label(label=f"{name} quit unexpectedly. This report, saved on this computer, says what "
                     "happened. Nothing is sent anywhere; copy it to share it with whoever makes the app.",
                     xalign=0, wrap=True, max_width_chars=70)
    box.pack_start(lead, False, False, 0)
    view = Gtk.TextView(editable=False, monospace=True, wrap_mode=Gtk.WrapMode.NONE,
                        left_margin=8, right_margin=8, top_margin=6, bottom_margin=6)
    view.get_buffer().set_text(text)
    scroll = Gtk.ScrolledWindow()
    scroll.add(view)
    frame = Gtk.Frame()
    frame.add(scroll)
    box.pack_start(frame, True, True, 0)
    row = Gtk.Box(spacing=8)
    copy = Gtk.Button(label="Copy")
    copy.connect("clicked", lambda _b: Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD).set_text(text, -1))
    row.pack_start(copy, False, False, 0)
    done = Gtk.Button(label="OK")
    done.get_style_context().add_class("suggested-action")
    done.connect("clicked", lambda _b: window.destroy())
    row.pack_end(done, False, False, 0)
    box.pack_start(row, False, False, 0)
    window.add(box)
    window.connect("destroy", Gtk.main_quit)
    window.connect("key-press-event",
                   lambda _w, e: e.keyval == Gdk.KEY_Escape and (window.destroy() or True))
    window.show_all()
    done.grab_focus()
    Gtk.main()


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if argv else 2
    try:
        with open(argv[0], encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError as error:
        print(error, file=sys.stderr)
        return 1
    data = crash_reports.parse(text)
    name = data.get("name") or "An app"
    GLib.set_prgname("freemac-crash-reporter")
    style.apply()
    can_reopen = bool(data.get("app") or data.get("desktop"))
    buttons = [("Ignore", Gtk.ResponseType.CANCEL), ("Report…", REPORT)]
    if can_reopen:
        buttons.append(("Reopen", Gtk.ResponseType.OK))
    answer = alert.ask(None, f"“{name}” quit unexpectedly.",
                       "Reopen it to carry on, or see the report of what happened.",
                       buttons, default=Gtk.ResponseType.OK if can_reopen else Gtk.ResponseType.CANCEL,
                       icon=icon_for(data))
    if answer == Gtk.ResponseType.OK:
        if not reopen(data):
            alert.tell(None, f"“{name}” can't be opened again.", "It's no longer where it was.",
                       icon=icon_for(data))
    elif answer == REPORT:
        # The line that's for this window (Report-Data) isn't for people.
        shown = "".join(line for line in text.splitlines(True) if not line.startswith("Report-Data: "))
        show_report(shown, name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
