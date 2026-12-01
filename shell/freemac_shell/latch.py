# SPDX-License-Identifier: GPL-3.0-or-later
"""Latch: freemac's lock screen.

    freemac-lock            lock the screen now (Ctrl+Command+Q, Topline > Lock Screen)
    freemac-lock --watch    started at login: locks after the idle time set in
                            Dials > Power, and before the computer sleeps;
                            starts the screen saver (Dials > Screen Saver),
                            and keeps the computer awake for those who ask
                            (awake.py: videos playing, caffeinate)
    freemac-lock --idle     what the idle timer runs: while a screen saver
                            shows, it marks the lock for when it ends instead
    freemac-lock --feed [T] run by the lock screen itself (freemac-latch.so):
                            what to show on it, one line at a time (below)

The lock itself is gtklock (Wayland session locking with PAM), dressed to
look like the login screen: the blurred wallpaper, the date and a large
clock, the person's picture and name, and a round password field. Idle detection is swayidle. Settings live in ~/.config/freemac/shell.json
as "lock_after" (minutes, 0 for never) and "lock_on_sleep".
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import time

from gi.repository import GLib

from . import backdrop, region, saver, style

DEFAULT_LOCK_AFTER = 5   # minutes


# The lock screen looks like Gangway, the login screen: the wallpaper softly
# blurred, the date and a large clock at the top, the person's picture and
# name in the lower middle over a round password field. freemac-latch.so (a
# gtklock module, strata/latch) moves gtklock's widgets into that layout;
# without it the same colours still apply to gtklock's own layout.
CSS = """
window {
    background-color: #1c1e4a;
    background-size: cover;
    background-position: center;
}
#window-box { background: none; padding: 0; }
label { color: #ffffff; text-shadow: 0 1px 3px rgba(0, 0, 0, 0.35); }
#clock-label { font-size: 84px; font-weight: 600; font-feature-settings: "tnum"; }
#date-label { font-size: 21px; font-weight: 500; color: rgba(255, 255, 255, 0.92); }
#name-label { font-size: 17px; font-weight: 600; }
#placeholder-label { color: rgba(255, 255, 255, 0.62); text-shadow: none; font-size: 14px; }
#input-label { color: rgba(255, 255, 255, 0.80); }
#latch-field { background-color: rgba(255, 255, 255, 0.22); border-radius: 18px; padding: 0 4px 0 14px; }
#latch-field #input-field { background: none; border: none; box-shadow: none; min-width: 0;
                            border-radius: 0; padding: 0; }
#input-field {
    min-height: 34px;
    border-radius: 18px;
    padding: 0 14px;
    background-color: rgba(255, 255, 255, 0.22);
    color: #ffffff;
    caret-color: #ffffff;
    font-size: 14px;
    border: none;
    box-shadow: none;
}
#unlock-button {
    min-width: 26px;
    min-height: 26px;
    padding: 0;
    border-radius: 13px;
    border: none;
    box-shadow: none;
    background-image: none;
    background-color: rgba(255, 255, 255, 0.28);
    color: #ffffff;
}
#unlock-button:hover { background-color: rgba(255, 255, 255, 0.40); }
#unlock-button:disabled { background-color: rgba(255, 255, 255, 0.12); }
#error-label { color: #ffd8d4; font-size: 13px; }
#warning-label { color: rgba(255, 255, 255, 0.80); font-size: 13px; }
#message-label { color: rgba(255, 255, 255, 0.88); font-size: 13px; }
#battery-label { font-size: 13px; font-weight: 500; }
#latch-card, #latch-playing {
    background-color: rgba(255, 255, 255, 0.24);
    border-radius: 16px;
    padding: 10px 12px;
}
#latch-card label, #latch-playing label { text-shadow: none; }
#latch-card-app { font-size: 11px; font-weight: 600; color: rgba(255, 255, 255, 0.72); }
#latch-card-when { font-size: 11px; color: rgba(255, 255, 255, 0.72); }
#latch-card-title { font-size: 13px; font-weight: 600; }
#latch-card-body, #latch-card-artist { font-size: 13px; color: rgba(255, 255, 255, 0.88); }
#latch-media-button { color: #ffffff; min-width: 32px; min-height: 32px; padding: 2px;
                      border-radius: 16px; background: none; border: none; box-shadow: none; }
#latch-media-button:hover { background-color: rgba(255, 255, 255, 0.18); }
#latch-media-button:disabled { color: rgba(255, 255, 255, 0.35); }
#latch-more { font-size: 12px; font-weight: 500; color: rgba(255, 255, 255, 0.80); }
"""

MODULE = "/usr/lib/gtklock/freemac-latch.so"


def settings():
    prefs = style.prefs()
    try:
        after = int(prefs.get("lock_after", DEFAULT_LOCK_AFTER))
    except (TypeError, ValueError):
        after = DEFAULT_LOCK_AFTER
    return max(0, after), bool(prefs.get("lock_on_sleep", True))


def runtime_dir():
    base = os.environ.get("XDG_RUNTIME_DIR") or GLib.get_user_cache_dir()
    path = os.path.join(base, "freemac-latch")
    os.makedirs(path, mode=0o700, exist_ok=True)
    return path


def write_style():
    path = os.path.join(runtime_dir(), "style.css")
    with open(path, "w") as f:
        f.write(CSS)
    return path


def wallpaper():
    image = backdrop.read_settings().get("image") or backdrop.DEFAULT_IMAGE
    image = os.path.expanduser(image)
    return image if os.path.isfile(image) else None


def soft_wallpaper():
    """The wallpaper blurred and dimmed a little, as behind the login screen.
    Kept in the runtime folder and made again when the wallpaper changes."""
    image = wallpaper()
    if not image:
        return None
    try:
        import gi
        gi.require_version("GdkPixbuf", "2.0")
        from gi.repository import GdkPixbuf
        stamp = "%s:%d" % (image, int(os.path.getmtime(image)))
        out = os.path.join(runtime_dir(), "background.png")
        mark = out + ".source"
        try:
            with open(mark) as f:
                if f.read() == stamp and os.path.isfile(out):
                    return out
        except OSError:
            pass
        picture = GdkPixbuf.Pixbuf.new_from_file(image)
        soft = style.blurred(picture, 1600, 1000)
        # The login screen lays 12% black over it.
        dim = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, soft.get_width(), soft.get_height())
        dim.fill(0x000000ff)
        dim.composite(soft, 0, 0, soft.get_width(), soft.get_height(), 0, 0, 1, 1,
                      GdkPixbuf.InterpType.NEAREST, 31)
        soft.savev(out, "png", [], [])
        with open(mark, "w") as f:
            f.write(stamp)
        return out
    except Exception:  # noqa: BLE001 - a plain wallpaper is fine too
        return image


def module_fits():
    """freemac-latch.so is built for gtklock 2.1's layout."""
    if not os.path.isfile(MODULE):
        return False
    try:
        out = subprocess.run(["gtklock", "--version"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        return False
    words = (out.stdout + out.stderr).split()   # "gtklock v2.1.0"
    return bool(words) and words[-1].lstrip("v").startswith("2.1.")


def locked():
    return subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "gtklock"],
                          stdout=subprocess.DEVNULL).returncode == 0


def lock_command():
    clock = "%H:%M" if style.h24() else "%-I:%M"
    command = ["gtklock", "--daemonize", "--style", write_style(), "--time-format", clock,
               "--idle-hide", "--idle-timeout", "20"]
    if style.is_dark():
        command += ["--gtk-theme", "freemac-dark"]
    image = soft_wallpaper()
    if image:
        command += ["--background", image]
    if module_fits():
        command += ["--modules", MODULE]
    return command


def lock():
    if not shutil.which("gtklock"):
        print("freemac-lock: the lock screen (gtklock) isn't installed", file=sys.stderr)
        return 1
    if locked():
        return 0
    # --daemonize returns once the screen is locked, so a caller that waits
    # (swayidle before sleep) knows the lock is up before the system sleeps.
    code = subprocess.run(lock_command(), env=region.english_env()).returncode
    # A screen saver under the lock would still be there after unlocking.
    saver.stop()
    return code


def idle_lock():
    """The idle time to lock has come. While a screen saver shows, leave it
    showing and lock when it ends, as a Mac asks for the password when you
    wake it, so the desktop doesn't show in between."""
    _name, saver_after = saver.settings()
    lock_after, _on_sleep = settings()
    if 0 < saver_after <= lock_after:
        # Both times may come together; give the screen saver a moment to start.
        for _ in range(30):
            if saver.running_pid():
                break
            time.sleep(0.1)
    if saver.running_pid():
        with open(saver.LOCK_MARK, "w"):
            pass
        return 0
    return lock()


def idle_command():
    after, on_sleep = settings()
    me = [shutil.which("freemac-lock") or sys.executable, *([] if shutil.which("freemac-lock") else ["-m", "freemac_shell.latch"])]
    lock_now = " ".join(GLib.shell_quote(part) for part in me)
    command = ["swayidle", "-w"]
    _name, saver_after = saver.settings()
    if saver_after > 0:
        start = shutil.which("freemac-screensaver")
        start = GLib.shell_quote(start) if start else GLib.shell_quote(sys.executable) + " -m freemac_shell.saver"
        # swayidle -w waits for each command, so the screen saver, which runs
        # until it's woken, goes in the background. It ends itself when
        # touched; a resume command would end it as it appears, since the
        # compositor counts a new surface taking the keyboard as activity.
        command += ["timeout", str(saver_after * 60), start + " >/dev/null 2>&1 &"]
    if after > 0:
        command += ["timeout", str(after * 60), lock_now + " --idle"]
    if on_sleep:
        command += ["before-sleep", lock_now, "lock", lock_now]
    return command if len(command) > 2 else None


class Watcher:
    """Runs swayidle with the current settings and restarts it when Dials
    changes them."""

    def __init__(self):
        self.child = None
        self.current = None
        self.monitor = style.watch_prefs(self.reload)
        self.reload()

    def reload(self):
        command = idle_command()
        if command == self.current and self.child and self.child.poll() is None:
            return
        self.stop()
        self.current = command
        if command:
            self.child = subprocess.Popen(command, env=region.english_env())

    def stop(self):
        if self.child and self.child.poll() is None:
            self.child.terminate()
            try:
                self.child.wait(3)
            except subprocess.TimeoutExpired:
                self.child.kill()
        self.child = None

    def check(self):
        # swayidle exits if the compositor goes away; follow it.
        if self.child and self.child.poll() is not None and self.current:
            self.child = subprocess.Popen(self.current, env=region.english_env())
        return True


def start_watch():
    """Start the idle timers on the running main loop (freemac-agents runs
    this); a function that stops them, or None without swayidle."""
    if not shutil.which("swayidle"):
        print("freemac-lock: idle locking needs swayidle", file=sys.stderr)
        return None
    watcher = Watcher()
    GLib.timeout_add_seconds(10, watcher.check)
    # What keeps the computer awake (a video playing, caffeinate) is asked
    # for here, beside the idle timers it holds back.
    from . import awake
    keep_awake = awake.Service()
    keep_awake.start()

    def stop():
        keep_awake.stop()
        watcher.stop()
    return stop


def watch():
    """freemac-lock --watch: the session's background jobs, this among them
    (agents.py), in one process."""
    from . import agents
    return agents.run()


# ---- What the lock screen shows besides the clock ---------------------------
# freemac-latch.so starts "freemac-lock --feed" when the screen locks and
# reads what to show from it, a block at a time, each line's fields split by
# tabs:
#     clear
#     battery   <percent> <charging|plugged|battery>
#     playing   <app> <title> <artist> <Playing|Paused> <can previous> <can next>
#     note      <app> <icon> <title> <body> <when>
#     more      <count>
#     message   <text>
#     end
# and it writes back "play-pause", "next" or "previous" when one of the
# Now Playing buttons is pressed. A block is only sent when something in it
# changed. Notifications are the ones that came in since the screen locked,
# newest first; how much of them shows follows Dials > Notifications > Show
# previews ("always", "unlocked" or "never"; on a Mac, When Unlocked keeps
# what they say off the lock screen).
PREVIEWS = (("always", "Always"), ("unlocked", "When Unlocked"), ("never", "Never"))
SHOWN_NOTES = 4


def previews(prefs=None):
    value = (prefs if prefs is not None else style.prefs()).get("notify_previews")
    return value if value in dict(PREVIEWS) else "unlocked"


def message(prefs=None):
    """The message under the password field, or "" for none."""
    prefs = prefs if prefs is not None else style.prefs()
    text = str(prefs.get("lock_message") or "").strip()
    return " ".join(text.split())[:200] if prefs.get("lock_message_on") else ""


def _clean(text):
    return " ".join(str(text or "").replace("\t", " ").split())


def _plain(text):
    """Notification bodies may carry a little markup; the lock screen shows words."""
    import re
    text = re.sub(r"<[^>]+>", "", str(text or ""))
    for old, new in (("&lt;", "<"), ("&gt;", ">"), ("&quot;", '"'), ("&apos;", "'"), ("&amp;", "&")):
        text = text.replace(old, new)
    return _clean(text)


def notes_since(since, history_path=None, prefs=None):
    """The notifications that came in since the screen locked, newest first,
    as (app, icon, title, body), with what they say hidden as the previews
    setting asks, and those a Focus keeps quiet left out."""
    from . import beacon, notify_rules
    prefs = prefs if prefs is not None else style.prefs()
    try:
        with open(history_path or beacon.HISTORY) as f:
            history = json.load(f)
    except (OSError, ValueError):
        return []
    shown = previews(prefs) == "always"
    notes = []
    for item in history if isinstance(history, list) else []:
        if not isinstance(item, dict):
            continue
        try:
            when = float(item.get("when") or 0)
        except (TypeError, ValueError):
            continue
        app = _clean(item.get("app")) or "Notification"
        if when < since or not notify_rules.allowed(prefs, app):
            continue
        if shown:
            title, body = _plain(item.get("summary")), _plain(item.get("body"))
        else:
            title, body = "Notification", ""
        notes.append((when, app, _clean(item.get("icon")), title, body))
    notes.sort(key=lambda n: -n[0])
    return [(app, icon, title, body, when) for when, app, icon, title, body in notes]


def feed_block(since, prefs=None, history_path=None, playing=None, power=None):
    """The lines of one block, without "end"."""
    prefs = prefs if prefs is not None else style.prefs()
    lines = ["clear"]
    if power:
        percent, state = power
        lines.append(f"battery\t{percent}\t{state}")
    if playing:
        lines.append("\t".join(["playing", _clean(playing.get("app")), _clean(playing.get("title")),
                                 _clean(playing.get("artist")), playing.get("status") or "Paused",
                                 "1" if playing.get("can_previous") else "0",
                                 "1" if playing.get("can_next") else "0"]))
    notes = notes_since(since, history_path, prefs)
    for app, icon, title, body, when in notes[:SHOWN_NOTES]:
        lines.append("\t".join(["note", app, icon, title, body, str(int(when))]))
    if len(notes) > SHOWN_NOTES:
        lines.append(f"more\t{len(notes) - SHOWN_NOTES}")
    text = message(prefs)
    if text:
        lines.append("message\t" + text)
    return lines


def power_now():
    """(percent, "charging" | "plugged" | "battery") or None with no battery."""
    from . import battery
    path = battery.find()
    if path is None:
        return None
    try:
        percent = max(0, min(100, int(battery.read(path, "capacity") or 0)))
    except ValueError:
        return None
    status = battery.read(path, "status") or ""
    if status == "Charging":
        return percent, "charging"
    return percent, "plugged" if battery.on_adapter(path) else "battery"


def feed(since=None):
    """What the lock screen reads; see above. Looks again every two seconds
    and stops when the lock screen closes its end. since is when the screen
    locked (the lock screen passes it, as this takes a moment to start)."""
    from . import media
    since = (since or time.time()) - 1
    bus = media.session()
    last = None
    loop = GLib.MainLoop()
    state = {"power": None, "power_at": 0}

    def send():
        now = time.time()
        if now - state["power_at"] > 30:
            state["power"], state["power_at"] = power_now(), now
        playing = media.current(bus) if bus else None
        block = feed_block(since, playing=playing, power=state["power"])
        nonlocal last
        if block != last:
            last = block
            try:
                sys.stdout.write("\n".join(block + ["end"]) + "\n")
                sys.stdout.flush()
            except (BrokenPipeError, OSError):
                loop.quit()
                return False
        return True

    def command(channel, condition):
        if condition & (GLib.IOCondition.HUP | GLib.IOCondition.ERR):
            loop.quit()
            return False
        try:
            line = sys.stdin.readline()
        except OSError:
            line = ""
        if not line:
            loop.quit()
            return False
        word = line.strip()
        if bus and word in ("play-pause", "next", "previous"):
            media.send(word, bus)
            GLib.timeout_add(300, lambda: send() and False)
        return True

    send()
    GLib.timeout_add_seconds(2, send)
    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT,
                      GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR, command)
    for sig in (signal.SIGTERM, signal.SIGINT):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, loop.quit)
    loop.run()
    return 0


def main():
    args = sys.argv[1:]
    if args in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    if "--watch" in args:
        return watch()
    if "--idle" in args:
        return idle_lock()
    if "--feed" in args:
        rest = args[args.index("--feed") + 1:]
        try:
            since = float(rest[0]) if rest else None
        except ValueError:
            since = None
        return feed(since)
    return lock()


if __name__ == "__main__":
    sys.exit(main())

