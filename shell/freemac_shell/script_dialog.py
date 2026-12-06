# SPDX-License-Identifier: GPL-3.0-or-later
"""The dialogs AppleScript shows for Mac apps (freemac 1.326, Ferry 0.144.0).

A Mac app may run a script with osascript that asks the user something:
"display dialog", "display alert", "choose from list", "choose file" or
"choose folder". Ferry's osascript (ferry/src/osascript.c) runs this program
for each, with the request as JSON on its input:

    {"kind": "dialog", "app": "Espanso", "text": "Your name?",
     "buttons": ["Cancel", "OK"], "default": "OK", "cancel": "Cancel",
     "answer": "", "hidden": false, "title": "...", "icon": "caution",
     "giving_up_after": 10}
    {"kind": "alert", "text": ..., "message": ..., "buttons", "default", "cancel", "icon"}
    {"kind": "list", "items": [...], "prompt", "title", "default_items",
     "multiple": false, "empty": false, "ok", "cancel"}
    {"kind": "file" or "folder", "prompt", "location", "multiple": false}
    {"kind": "save", "prompt", "location", "name"}   ("choose file name", 1.360)

and prints the answer: {"button": "OK", "text": "Dean", "gave_up": false},
{"items": [...]}, {"paths": [...]} or {"cancelled": true}. The dialogs look
like freemac's own alerts (alert.py): the app's question in bold, then the
detail, and the buttons, the default one blue.

Original freemac code.
"""
import json
import sys


def _answer(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()
    return 0


def _icon(name):
    return {"stop": "dialog-error", "critical": "dialog-error", "caution": "dialog-warning",
            "warning": "dialog-warning", "note": "dialog-information",
            "informational": "dialog-information"}.get(name or "", None)


def dialog(req, Gtk, GLib, alert):
    """display dialog and display alert."""
    buttons = [str(b) for b in req.get("buttons") or ["OK"]][:3]
    responses = {name: i + 1 for i, name in enumerate(buttons)}
    default = responses.get(req.get("default"))
    cancel = req.get("cancel")
    if req.get("kind") == "alert":
        title, text = str(req.get("text", "")), str(req.get("message", ""))
    else:
        # as on a Mac: the text is the question; a title, when the script
        # gives one, goes above it
        title, text = (str(req["title"]), str(req.get("text", ""))) if req.get("title") \
            else (str(req.get("text", "")), "")
    box = alert.build(None, title, text, [(b, responses[b]) for b in buttons], default=default,
                      icon=_icon(req.get("icon")))
    entry = None
    if "answer" in req:
        entry = Gtk.Entry(text=str(req.get("answer") or ""), visibility=not req.get("hidden"),
                          activates_default=True)
        body = box.get_content_area().get_children()[0]
        body.pack_start(entry, False, False, 0)
        body.reorder_child(entry, len(body.get_children()) - 2)
        entry.show()
        entry.grab_focus()
    gave_up = []
    after = req.get("giving_up_after")
    if after:
        def give_up():
            gave_up.append(True)
            box.response(0)
            return False
        GLib.timeout_add(int(float(after) * 1000), give_up)
    if cancel in responses:
        def key(_w, event):
            from gi.repository import Gdk
            if event.keyval == Gdk.KEY_Escape:
                box.response(responses[cancel])
                return True
            return False
        box.connect("key-press-event", key)
    box.set_keep_above(True)
    response = box.run()
    text_value = entry.get_text() if entry is not None else None
    box.destroy()
    if gave_up:
        out = {"button": "", "gave_up": True}
    else:
        pressed = next((b for b, r in responses.items() if r == response), None)
        if pressed is None:      # closed: as the cancel button, or cancelled
            if cancel in responses:
                pressed = cancel
            else:
                return _answer({"cancelled": True})
        if pressed == cancel:
            return _answer({"cancelled": True})
        out = {"button": pressed}
    if text_value is not None:
        out["text"] = text_value
    return _answer(out)


def choose_from_list(req, Gtk):
    items = [str(i) for i in req.get("items") or []]
    window = Gtk.Dialog(title=str(req.get("title") or ""), modal=True)
    window.set_default_size(300, 320)
    window.set_keep_above(True)
    area = window.get_content_area()
    area.set_spacing(8)
    area.set_border_width(12)
    area.pack_start(Gtk.Label(label=str(req.get("prompt") or "Please make your selection:"), xalign=0,
                              wrap=True), False, False, 0)
    store = Gtk.ListStore(str)
    for i in items:
        store.append([i])
    view = Gtk.TreeView(model=store, headers_visible=False)
    view.append_column(Gtk.TreeViewColumn("", Gtk.CellRendererText(), text=0))
    selection = view.get_selection()
    selection.set_mode(Gtk.SelectionMode.MULTIPLE if req.get("multiple") else Gtk.SelectionMode.SINGLE)
    for d in req.get("default_items") or []:
        if str(d) in items:
            selection.select_path(Gtk.TreePath(items.index(str(d))))
    scroll = Gtk.ScrolledWindow()
    scroll.add(view)
    area.pack_start(scroll, True, True, 0)
    window.add_button(str(req.get("cancel") or "Cancel"), Gtk.ResponseType.CANCEL)
    ok = window.add_button(str(req.get("ok") or "OK"), Gtk.ResponseType.OK)
    ok.get_style_context().add_class("suggested-action")
    window.set_default_response(Gtk.ResponseType.OK)

    def changed(_s):
        ok.set_sensitive(bool(req.get("empty")) or selection.count_selected_rows() > 0)
    selection.connect("changed", changed)
    changed(selection)
    view.connect("row-activated", lambda *_a: window.response(Gtk.ResponseType.OK))
    window.show_all()
    response = window.run()
    _model, paths = selection.get_selected_rows()
    window.destroy()
    if response != Gtk.ResponseType.OK:
        return _answer({"cancelled": True})
    return _answer({"items": [items[p.get_indices()[0]] for p in paths]})


def choose_file(req, Gtk):
    folder = req.get("kind") == "folder"
    saving = req.get("kind") == "save"
    chooser = Gtk.FileChooserNative(
        title=str(req.get("prompt") or ("Choose a Folder" if folder else "Save As" if saving
                                        else "Choose a File")),
        action=(Gtk.FileChooserAction.SELECT_FOLDER if folder else Gtk.FileChooserAction.SAVE if saving
                else Gtk.FileChooserAction.OPEN),
        accept_label="Save" if saving else "Choose")
    if saving:
        # the new file's name, and a question before an old one is replaced
        chooser.set_do_overwrite_confirmation(True)
        if req.get("name"):
            chooser.set_current_name(str(req["name"]))
    else:
        chooser.set_select_multiple(bool(req.get("multiple")))
    if req.get("location"):
        chooser.set_current_folder(str(req["location"]))
    elif saving:
        # with no folder asked for, a new file goes in Documents, as on a Mac
        import os
        home = os.path.expanduser("~")
        docs = os.path.join(home, "Documents")
        chooser.set_current_folder(docs if os.path.isdir(docs) else home)
    response = chooser.run()
    paths = chooser.get_filenames() if response == Gtk.ResponseType.ACCEPT else []
    chooser.destroy()
    if not paths:
        return _answer({"cancelled": True})
    return _answer({"paths": list(paths)})


def main(argv=None):
    try:
        req = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        sys.stderr.write("freemac-script-dialog: the request isn't JSON\n")
        return 2
    if not isinstance(req, dict):
        return 2
    import gi

    gi.require_version("Gtk", "3.0")
    from gi.repository import GLib, Gtk

    from . import alert, style

    style.apply()
    kind = req.get("kind")
    if kind in ("dialog", "alert"):
        return dialog(req, Gtk, GLib, alert)
    if kind == "list":
        return choose_from_list(req, Gtk)
    if kind in ("file", "folder", "save"):
        return choose_file(req, Gtk)
    sys.stderr.write("freemac-script-dialog: no such dialog: %s\n" % kind)
    return 2


if __name__ == "__main__":
    sys.exit(main())
