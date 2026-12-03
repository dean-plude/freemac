# SPDX-License-Identifier: GPL-3.0-or-later
"""Crash reports: when an app quits unexpectedly, keep a report of what
happened and tell the person, as a Mac's "quit unexpectedly" window does.

systemd-coredump writes an entry to the journal for every program the
kernel stops (a segmentation fault, an abort), with the stack of each of its
threads, and the person can read their own. `journalctl --follow` waits for
those entries, so nothing is polled. A Mac app is one too: Ferry doesn't
catch the signal (unless FERRY_CRASH_REPORT is set), and an Objective-C
exception nothing caught ends in abort(). The program's command line names
the app, and what Ferry last said (~/.cache/freemac/ferry/<name>.log) goes
into its report.

Each report is saved as a text file in ~/.local/share/freemac/crash-reports,
newest 50 kept. For an app with windows (one with an app entry, or a Mac
app) freemac-crash-reporter then shows the window; background programs and
the desktop's own parts only get the report. The same app crashing again
within 30 seconds gets no second window.

Original freemac code.
"""
import json
import os
import re
import shlex
import subprocess
import sys
import time

from gi.repository import Gio, GLib

COREDUMP_MESSAGE_ID = "fc2e22bc6ee647b6b90729ab34a250b1"
KEEP = 50
QUIET_SECONDS = 30
# A Mac app that stops within this long of being opened is told about by
# macapps.open_app's own notice ("can't open yet"), not by the window.
OPENING_SECONDS = 4


def reports_dir():
    return os.path.join(GLib.get_user_data_dir(), "freemac", "crash-reports")


def ferry_log_dir():
    return os.path.join(GLib.get_user_cache_dir(), "freemac", "ferry")


def ferry_log(name):
    """Ferry's log for a Mac app, named as macapps.log_path names it."""
    safe = re.sub(r"[^\w .-]", "_", name).strip(" .") or "app"
    return os.path.join(ferry_log_dir(), safe[:80] + ".log")


def ferry_said(log, lines=40):
    """The last lines Ferry wrote to a Mac app's log."""
    try:
        with open(log, "rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(0, f.tell() - 16384))
            text = f.read().decode("utf-8", "replace")
    except OSError:
        return ""
    return "\n".join(text.splitlines()[-lines:])


def just_opened(log, when):
    """Whether the app was opened (by freemac-mac-app) moments before it
    stopped: then that opening's own notice already said why."""
    try:
        opened = os.path.getmtime(log[:-len(".log")] + ".opened")
    except OSError:
        return False
    return 0 <= when - opened < OPENING_SECONDS


def _text(value):
    """A journal field: a string, or (for one that isn't UTF-8) a list of bytes."""
    if isinstance(value, list):
        return bytes(v for v in value if isinstance(v, int)).decode("utf-8", "replace")
    return "" if value is None else str(value)


def _desktop_for(names):
    """The app entry (shown in the app grid) whose program is one of names."""
    wanted = {n for n in names if n}
    if not wanted:
        return None
    for info in Gio.AppInfo.get_all():
        if not isinstance(info, Gio.DesktopAppInfo) or info.get_nodisplay():
            continue
        try:
            words = shlex.split(info.get_commandline() or "")
        except ValueError:
            continue
        words = [w for w in words if not w.startswith("%")]
        if words[:1] == ["env"]:
            words = [w for w in words[1:] if "=" not in w]
        programs = {os.path.basename(w) for w in words[:2]}
        if programs & wanted:
            return info
    return None


def _mac_app(cmdline, cwd=""):
    """The .app a program ran from under Ferry, or None. The journal's
    command line joins the words with spaces unquoted ("ferry /Applications/
    Sequel Ace.app/Contents/MacOS/Sequel Ace"), so each place a path could
    start is tried, one that exists first, otherwise the last."""
    found = re.match(r"(/.*?\.app)/Contents/MacOS(?:/|$)", cwd or "")
    if found:
        return found.group(1)
    candidates = []
    for start in range(len(cmdline)):
        if cmdline[start] == "/" and (start == 0 or cmdline[start - 1] == " "):
            found = re.match(r"(/.*?\.app)/Contents/MacOS/", cmdline[start:])
            if found:
                candidates.append(found.group(1))
    for app in candidates:
        if os.path.isdir(app):
            return app
    return candidates[-1] if candidates else None


def from_coredump(entry, uid=None):
    """A report (a dict) from a systemd-coredump journal entry, or None when
    it is about someone else's program."""
    uid = os.getuid() if uid is None else uid
    try:
        if int(_text(entry.get("COREDUMP_UID")) or -1) != uid:
            return None
    except ValueError:
        return None
    exe = _text(entry.get("COREDUMP_EXE"))
    comm = _text(entry.get("COREDUMP_COMM"))
    cmdline = _text(entry.get("COREDUMP_CMDLINE"))
    command = cmdline.split()
    try:
        when = int(_text(entry.get("COREDUMP_TIMESTAMP")) or 0) / 1e6 or time.time()
    except ValueError:
        when = time.time()
    report = {
        "kind": "program",
        "name": comm or os.path.basename(exe) or "A program",
        "path": exe,
        "pid": _text(entry.get("COREDUMP_PID")),
        "signal": _text(entry.get("COREDUMP_SIGNAL_NAME")) or ("signal " + _text(entry.get("COREDUMP_SIGNAL"))),
        "time": when,
        "command": cmdline,
        "desktop": "",
        "app": "",
        "details": _text(entry.get("MESSAGE")),
    }
    app = _mac_app(cmdline, _text(entry.get("COREDUMP_CWD")))
    if app:
        name = os.path.splitext(os.path.basename(app))[0]
        try:
            from . import macapps
            name = macapps.display_name(app)
        except Exception:
            pass
        log = ferry_log(name)
        report.update(kind="mac", app=app, path=app, name=name, quiet=just_opened(log, when))
        said = ferry_said(log)
        if said:
            report["details"] = report["details"].rstrip() + "\n\nWhat Ferry said:\n" + said
        return report
    names = {os.path.basename(exe), comm}
    # Interpreted programs (freemac's own apps are Python): the script.
    names.update(os.path.basename(w) for w in command[:2])
    info = _desktop_for(names)
    if info is not None:
        report["desktop"] = info.get_id() or ""
        report["name"] = info.get_name() or report["name"]
    return report


def wants_window(report):
    """Whether the person sees the window: an app with windows of its own."""
    return bool(report.get("desktop") or report.get("app"))


def render(report):
    """The report as the text saved and shown: a header of facts, then the
    details (the stack, or what Ferry said)."""
    stamp = time.strftime("%Y-%m-%d %H:%M:%S %z", time.localtime(report["time"]))
    try:
        with open("/usr/share/freemac/VERSION") as f:   # as manifest.py reads it
            version = f.read().strip()
    except OSError:
        version = ""
    rows = [("App", report["name"]), ("Path", report.get("path") or report.get("app")),
            ("Process", report.get("pid")), ("Date", stamp), ("Stopped by", report.get("signal")),
            ("Command", report.get("command")), ("freemac", version)]
    head = "".join(f"{key + ':':<12}{value}\n" for key, value in rows if value)
    meta = json.dumps({k: report.get(k, "") for k in ("kind", "name", "desktop", "app")})
    return f"{head}Report-Data: {meta}\n\n{report.get('details', '').rstrip()}\n"


def parse(text):
    """The kind, name, desktop and app of a saved report (for the window)."""
    for line in text.splitlines():
        if not line:
            break
        if line.startswith("Report-Data: "):
            try:
                data = json.loads(line[len("Report-Data: "):])
            except ValueError:
                return {}
            return data if isinstance(data, dict) else {}
    return {}


def save(report, folder=None):
    """Write the report; its path. Only the newest KEEP stay."""
    folder = folder or reports_dir()
    os.makedirs(folder, mode=0o700, exist_ok=True)
    safe = re.sub(r"[^\w .-]", "_", report["name"]).strip(" .")[:60] or "app"
    base = time.strftime("%Y-%m-%d-%H%M%S", time.localtime(report["time"]))
    path = os.path.join(folder, f"{safe}_{base}.crash")
    n = 1
    while os.path.exists(path):
        n += 1
        path = os.path.join(folder, f"{safe}_{base}-{n}.crash")
    with open(path, "w", encoding="utf-8") as f:
        f.write(render(report))
    reports = sorted((os.path.join(folder, n) for n in os.listdir(folder) if n.endswith(".crash")),
                     key=os.path.getmtime)
    for old in reports[:-KEEP]:
        try:
            os.remove(old)
        except OSError:
            pass
    return path


class Watcher:
    """Follows the journal for core dumps."""

    def __init__(self, on_report=None):
        self.on_report = on_report or self.handle
        self.last_window = {}
        self.proc = None

    # -- the journal --
    def start_journal(self):
        try:
            self.proc = Gio.Subprocess.new(
                ["journalctl", "--follow", "--lines=0", "--output=json", "--quiet",
                 f"MESSAGE_ID={COREDUMP_MESSAGE_ID}"],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE)
        except GLib.Error as error:
            print("crash reports: can't follow the journal:", error.message, file=sys.stderr)
            return
        self.stream = Gio.DataInputStream.new(self.proc.get_stdout_pipe())
        self._next_line()

    def _next_line(self):
        self.stream.read_line_async(GLib.PRIORITY_LOW, None, self._got_line)

    def _got_line(self, stream, result):
        try:
            line, _length = stream.read_line_finish_utf8(result)
        except GLib.Error:
            return
        if line is None:
            return   # journalctl ended
        try:
            report = from_coredump(json.loads(line))
        except ValueError:
            report = None
        if report:
            self.on_report(report)
        self._next_line()

    # -- what's done with a report --
    def handle(self, report):
        path = save(report)
        if report.get("quiet") or not wants_window(report):
            return
        key = report.get("desktop") or report.get("app")
        now = time.monotonic()
        if now - self.last_window.get(key, -QUIET_SECONDS) < QUIET_SECONDS:
            return
        self.last_window[key] = now
        try:
            subprocess.Popen(["freemac-crash-reporter", path], start_new_session=True)
        except OSError as error:
            print("crash reports: can't show the window:", error, file=sys.stderr)

    def stop(self):
        if self.proc is not None:
            self.proc.force_exit()


def start_watch():
    """Start watching (on the main loop); returns the function that stops it."""
    watcher = Watcher()
    watcher.start_journal()
    return watcher.stop
