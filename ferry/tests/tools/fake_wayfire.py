#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""A stand-in for Wayfire's IPC socket, with freemac's Strata loaded, for
Ferry's hotkey, Accessibility and Quartz services tests (freemac 1.215,
Ferry 0.41.0; window list and posted keys freemac 1.220, Ferry 0.44.0).

    fake_wayfire.py SOCKET LOG [--no-strata] [--layout NAME] [--scene FILE] [--unreal-pids]

It listens on SOCKET and answers as Wayfire does (a 4-byte little-endian
length, then JSON {"method": ..., "data": ...}), from two displays and a
few windows of its own:

  window-rules/list-outputs, list-views, view-info, get-focused-view,
  configure-view, focus-view, events/watch (the connection then gets an
  event after each change below, freemac 1.301); wm-actions/set-minimized,
  set-fullscreen; strata/view-pids, strata/close and strata/zoom (noted); strata/hotkeys/register, unregister, clear (checked as
  Strata checks them: the app's own socket in $XDG_RUNTIME_DIR/ferry/, a
  modifier, at most 100 each, no combination twice); strata/press-key and
  strata/release-keys (as screen-keyboard.hpp checks them: evdev keys 1 to
  255, tap, press or release); strata/input-source (the layouts, NAME first,
  English (US) unless --layout says otherwise); strata/scroll-tap/register
  and unregister (the same socket checks as hotkeys) and strata/scroll
  (noted, as scroll-taps.hpp checks it, freemac 1.321); strata/key-tap/register
  and unregister and strata/secure-input (the same socket checks, as
  key-taps.hpp has them, freemac 1.325)

and two calls for the test itself:

  fake/press {"key": EVDEV, "modifiers": [...]}  as if the user pressed it:
      the matching hotkey's datagram is sent ({"sent": true}), or nothing
  fake/log                                       {"log": [the calls that changed something]}
  fake/layout {"name": NAME}                     the keyboard's layout is now NAME
  fake/add-view {"id", "app-id", "title", "pid", "output", "geometry", "focus"}
                                                 one more window, of process pid
  fake/wheel {"delta": D, "steps": S, "orientation": "vertical"}
                                                 a mouse wheel turned: the scroll tap's datagram is
                                                 sent ({"sent": true, "passed": false}), or the turn
                                                 goes on to the window ({"passed": true})
  fake/key {"key": EVDEV, "state": "down", "modifiers": M, "pid": P}
                                                 a key typed in the window of process P: each key
                                                 tap's datagram is sent ({"sent": N taps}), none
                                                 while an app has secure input on

With --scene, the displays and windows are FILE's instead (screen capture
on Wayland, freemac 1.240): JSON {"outputs": [as list-outputs answers],
"views": [{"id", "app-id", "title", "output", "geometry", "focus"}],
"pids": {"view id": pid}}.

With --unreal-pids, the stand-in windows' processes have pids no process
can have (above Linux's largest, 4194304), for a test that looks the
processes up: on a busy machine 4242 or 5151 may be a real process.

Each call that changes something is also written to LOG, one line each.
With --no-strata, Strata's calls answer "No such method found!", as a
Wayfire without Strata does.
"""
import json
import os
import socket
import stat
import struct
import sys
import threading

OUTPUTS = [
    {"id": 1, "name": "DP-1", "geometry": {"x": 0, "y": 0, "width": 1920, "height": 1080},
     "workarea": {"x": 0, "y": 0, "width": 1920, "height": 1080}},
    {"id": 2, "name": "eDP-1", "geometry": {"x": 1920, "y": 0, "width": 1280, "height": 800},
     "workarea": {"x": 0, "y": 28, "width": 1280, "height": 772}},
]


def view(vid, app_id, title, output, geometry, focus, kind="toplevel", parent=-1):
    return {"id": vid, "app-id": app_id, "title": title, "output-id": output, "type": kind,
            "role": kind, "mapped": True, "geometry": geometry, "last-focus-timestamp": focus,
            "minimized": False, "fullscreen": False, "parent": parent}


VIEWS = [
    view(10, "org.example.Editor", "Notes", 2, {"x": 100, "y": 60, "width": 600, "height": 400}, 300),
    view(11, "org.example.Editor", "Other notes", 1, {"x": 50, "y": 50, "width": 500, "height": 300}, 100),
    view(12, "org.example.Browser", "Web", 1, {"x": 0, "y": 0, "width": 1920, "height": 1080}, 200),
    view(13, "org.example.Editor", "Save changes?", 2, {"x": 200, "y": 100, "width": 300, "height": 120}, 50,
         parent=10),
    view(20, "strata-panel", "", 2, {"x": 0, "y": 0, "width": 1280, "height": 28}, 0, kind="background"),
]
PIDS = {10: 4242, 11: 4242, 12: 5151, 13: 4242}
MODS = ("command", "option", "control", "shift")


class Fake:
    def __init__(self, log_path, strata, layout="English (US)"):
        self.lock = threading.Lock()
        self.layout = layout
        self.pids = dict(PIDS)
        self.held = set()
        self.log_path = log_path
        self.strata = strata
        self.log = []
        self.views = {v["id"]: v for v in VIEWS}
        self.focused = 10
        self.hotkeys = {}
        self.scroll_taps = []
        self.key_taps = []
        self.secure = set()
        self.next_id = 1
        self.sender = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.watchers = []

    def note(self, line):
        self.log.append(line)
        with open(self.log_path, "a") as f:
            f.write(line + "\n")
        self.emit()

    def emit(self, name="view-geometry-changed"):
        """Tells the connections watching events that something changed."""
        out = json.dumps({"event": name}).encode()
        for conn in list(self.watchers):
            try:
                conn.sendall(struct.pack("<I", len(out)) + out)
            except OSError:
                self.watchers.remove(conn)

    def call(self, method, data):
        with self.lock:
            return self._call(method, data or {})

    def _call(self, method, data):
        if method == "window-rules/list-outputs":
            return OUTPUTS
        if method == "window-rules/list-views":
            return list(self.views.values())
        if method == "window-rules/view-info":
            v = self.views.get(data.get("id"))
            return {"result": "ok", "info": v} if v else {"error": "no such view"}
        if method == "window-rules/get-focused-view":
            return {"result": "ok", "info": self.views.get(self.focused)}
        if method == "window-rules/configure-view":
            v = self.views.get(data.get("id"))
            if not v:
                return {"error": "no such view"}
            g = data.get("geometry")
            if g:
                v["geometry"] = {k: int(g[k]) for k in ("x", "y", "width", "height")}
            line = "configure-view %d %d,%d %dx%d" % (v["id"], g["x"], g["y"], g["width"], g["height"])
            if "output_id" in data:
                v["output-id"] = data["output_id"]
                line += " output %d" % data["output_id"]
            self.note(line)
            return {"result": "ok"}
        if method == "window-rules/focus-view":
            if data.get("id") not in self.views:
                return {"error": "no such view"}
            self.focused = data["id"]
            self.note("focus-view %d" % self.focused)
            return {"result": "ok"}
        if method in ("wm-actions/set-minimized", "wm-actions/set-fullscreen"):
            v = self.views.get(data.get("view_id"))
            if not v:
                return {"error": "no such view"}
            what = method.split("-", 2)[-1]
            v[what] = bool(data.get("state"))
            self.note("set-%s %d %s" % (what, v["id"], str(v[what]).lower()))
            return {"result": "ok"}
        if method == "fake/log":
            return {"result": "ok", "log": self.log}
        if method == "fake/press":
            return self.press(data)
        if method == "fake/key":
            return self.key(data)
        if method == "fake/wheel":
            return self.wheel(data)
        if method == "fake/layout":
            self.layout = str(data.get("name", ""))
            return {"result": "ok"}
        if method == "fake/add-view":
            v = view(int(data["id"]), data.get("app-id", ""), data.get("title", ""), int(data.get("output", 1)),
                     data["geometry"], int(data.get("focus", 0)))
            self.views[v["id"]] = v
            self.pids[v["id"]] = int(data["pid"])
            self.emit("view-mapped")
            return {"result": "ok"}
        if method.startswith("strata/") and self.strata:
            if method == "strata/view-pids":
                return {"result": "ok", "views": [{"id": k, "pid": p} for k, p in self.pids.items()]}
            if method in ("strata/close", "strata/zoom"):
                if data.get("id") not in self.views:
                    return {"error": "no such view"}
                self.note("%s %d" % (method.split("/")[1], data["id"]))
                return {"result": "ok"}
            if method == "strata/press-key":
                return self.press_key(data)
            if method == "strata/release-keys":
                self.held.clear()
                self.note("release-keys")
                return {"result": "ok"}
            if method == "strata/input-source":
                names = [self.layout] + [n for n in ("English (US)", "German") if n != self.layout]
                return {"result": "ok", "names": names, "index": 0}
            if method == "strata/hotkeys/register":
                return self.register(data)
            if method == "strata/hotkeys/unregister":
                if self.hotkeys.pop(data.get("id"), None) is None:
                    return {"error": "no such hotkey"}
                self.note("unregister %d" % data["id"])
                return {"result": "ok"}
            if method == "strata/scroll-tap/register":
                path = data.get("socket")
                if not isinstance(path, str) or not self.allowed_socket(path):
                    return {"error": "not an app's socket"}
                listen = bool(data.get("listen", False))
                self.scroll_taps = [t for t in self.scroll_taps if t["socket"] != path]
                self.scroll_taps.append({"socket": path, "listen": listen})
                self.note("scroll-tap register%s" % (" listen" if listen else ""))
                return {"result": "ok"}
            if method == "strata/scroll-tap/unregister":
                self.scroll_taps = [t for t in self.scroll_taps if t["socket"] != data.get("socket")]
                self.note("scroll-tap unregister")
                return {"result": "ok"}
            if method == "strata/key-tap/register":
                path = data.get("socket")
                if not isinstance(path, str) or not self.allowed_socket(path):
                    return {"error": "not an app's socket"}
                if path not in self.key_taps:
                    self.key_taps.append(path)
                self.note("key-tap register")
                return {"result": "ok"}
            if method == "strata/key-tap/unregister":
                self.key_taps = [t for t in self.key_taps if t != data.get("socket")]
                self.note("key-tap unregister")
                return {"result": "ok"}
            if method == "strata/secure-input":
                path = data.get("socket")
                if not isinstance(path, str) or not self.allowed_socket(path) or not isinstance(data.get("on"), bool):
                    return {"error": "not an app's socket"}
                (self.secure.add if data["on"] else self.secure.discard)(path)
                self.note("secure-input %s" % ("on" if data["on"] else "off"))
                return {"result": "ok"}
            if method == "strata/scroll":
                dx, dy = data.get("dx", 0), data.get("dy", 0)
                if any(not isinstance(v, (int, float)) or isinstance(v, bool) or abs(v) > 10000 for v in (dx, dy)):
                    return {"error": "no such scroll"}
                self.note("scroll %.2f %.2f" % (dx, dy))
                return {"result": "ok"}
            if method == "strata/hotkeys/clear":
                for k in [k for k, h in self.hotkeys.items() if h["socket"] == data.get("socket")]:
                    del self.hotkeys[k]
                return {"result": "ok"}
        return {"error": "No such method found!"}

    @staticmethod
    def allowed_socket(path):
        runtime = os.environ.get("XDG_RUNTIME_DIR", "")
        folder = os.path.join(runtime, "ferry") + "/"
        if not runtime or not path.startswith(folder) or "/" in path[len(folder):]:
            return False
        if not os.path.basename(path).startswith("hotkeys-"):
            return False
        try:
            st = os.lstat(path)
        except OSError:
            return False
        return stat.S_ISSOCK(st.st_mode) and st.st_uid == os.getuid()

    def register(self, data):
        key, path, tag = data.get("key"), data.get("socket"), data.get("tag")
        if not isinstance(key, int) or not isinstance(path, str) or not isinstance(tag, int):
            return {"error": "Missing or wrong json type"}
        if not 0 < key <= 0x2ff:
            return {"error": "no such key"}
        if not self.allowed_socket(path):
            return {"error": "not an app's hotkey socket"}
        mods = data.get("modifiers", [])
        if any(m not in MODS for m in mods):
            return {"error": "no such modifier"}
        function_key = 59 <= key <= 68 or key in (87, 88) or 183 <= key <= 194
        if not set(mods) & {"command", "option", "control"} and not function_key:
            return {"error": "a hotkey needs Command, Option or Control"}
        combo = (key, frozenset(mods))
        if any(h["combo"] == combo for h in self.hotkeys.values()):
            return {"error": "taken"}
        if sum(h["socket"] == path for h in self.hotkeys.values()) >= 100:
            return {"error": "too many hotkeys"}
        hid = self.next_id
        self.next_id += 1
        self.hotkeys[hid] = {"combo": combo, "socket": path, "tag": tag}
        self.note("register %d key %d %s" % (hid, key, "+".join(m for m in MODS if m in mods) or "-"))
        return {"result": "ok", "id": hid}

    def press_key(self, data):
        key = data.get("key")
        if not isinstance(key, int) or isinstance(key, bool):
            return {"error": "key: an evdev key code"}
        if not 1 <= key <= 255:
            return {"error": "key out of range"}
        action = data.get("action", "tap")
        if action not in ("tap", "press", "release"):
            action = "tap"
        if action == "press":
            self.held.add(key)
        elif action == "release":
            self.held.discard(key)
        self.note("press-key %d %s" % (key, action))
        return {"result": "ok"}

    def press(self, data):
        combo = (data.get("key"), frozenset(data.get("modifiers", [])))
        for hid, h in self.hotkeys.items():
            if h["combo"] == combo:
                msg = json.dumps({"event": "hotkey", "tag": h["tag"], "id": hid}).encode()
                try:
                    self.sender.sendto(msg, h["socket"])
                except OSError:
                    return {"result": "ok", "sent": False}
                return {"result": "ok", "sent": True}
        return {"result": "ok", "sent": False}


    def wheel(self, data):
        msg = json.dumps({"event": "scroll", "orientation": data.get("orientation", "vertical"),
                          "delta": data.get("delta", 15.0), "steps": data.get("steps", 120)}).encode()
        while self.scroll_taps:
            t = self.scroll_taps[-1]
            try:
                self.sender.sendto(msg, t["socket"])
            except OSError:
                self.scroll_taps.pop()
                continue
            return {"result": "ok", "sent": True, "passed": t["listen"]}
        return {"result": "ok", "sent": False, "passed": True}


    def key(self, data):
        if self.secure:
            return {"result": "ok", "sent": 0}
        msg = json.dumps({"event": "key", "key": data.get("key", 30), "state": data.get("state", "down"),
                          "modifiers": data.get("modifiers", 0), "pid": data.get("pid", 4242)}).encode()
        sent = 0
        for t in list(self.key_taps):
            try:
                self.sender.sendto(msg, t)
                sent += 1
            except OSError:
                self.key_taps.remove(t)
        return {"result": "ok", "sent": sent}


def read_exact(conn, n):
    buf = b""
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            return None
        buf += chunk
    return buf


def serve(conn, fake):
    with conn:
        while True:
            head = read_exact(conn, 4)
            if head is None:
                return
            body = read_exact(conn, struct.unpack("<I", head)[0])
            if body is None:
                return
            watch = False
            try:
                req = json.loads(body)
                watch = req.get("method") == "window-rules/events/watch"
                reply = {"result": "ok"} if watch else fake.call(req.get("method", ""), req.get("data"))
            except (ValueError, AttributeError):
                reply = {"error": "bad json"}
            out = json.dumps(reply).encode()
            with fake.lock:
                conn.sendall(struct.pack("<I", len(out)) + out)
                if watch:
                    fake.watchers.append(conn)


def load_scene(path):
    global OUTPUTS, VIEWS, PIDS
    with open(path) as f:
        scene = json.load(f)
    OUTPUTS = scene.get("outputs", OUTPUTS)
    VIEWS = [view(v["id"], v.get("app-id", ""), v.get("title", ""), v.get("output", 1), v["geometry"],
                  v.get("focus", 0)) for v in scene.get("views", [])]
    PIDS = {int(k): v for k, v in scene.get("pids", {}).items()}


def main():
    path, log_path = sys.argv[1], sys.argv[2]
    args = sys.argv[3:]
    if "--scene" in args[:-1]:
        load_scene(args[args.index("--scene") + 1])
    if "--unreal-pids" in args:
        global PIDS
        PIDS = {k: v + 4194304 for k, v in PIDS.items()}
    layout = args[args.index("--layout") + 1] if "--layout" in args[:-1] else "English (US)"
    fake = Fake(log_path, "--no-strata" not in args, layout)
    open(log_path, "w").close()
    try:
        os.unlink(path)
    except OSError:
        pass
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(path)
    server.listen(8)
    while True:
        conn, _ = server.accept()
        threading.Thread(target=serve, args=(conn, fake), daemon=True).start()


if __name__ == "__main__":
    main()
