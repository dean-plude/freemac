# SPDX-License-Identifier: GPL-3.0-or-later
"""Crash reports (freemac 1.313): a systemd-coredump journal entry becomes a
report, the Mac app it was is found even when its path has spaces, what
Ferry said goes into the report, someone else's crash is left alone, an app
that stopped while opening gets no window, and reports are saved, read back
and pruned.

    python3 -m unittest discover -s shell/tests
"""
import os
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import crash_reports  # noqa: E402

UID = 1000


def entry(**fields):
    base = {
        "MESSAGE_ID": crash_reports.COREDUMP_MESSAGE_ID,
        "COREDUMP_UID": str(UID),
        "COREDUMP_PID": "4321",
        "COREDUMP_SIGNAL": "11",
        "COREDUMP_SIGNAL_NAME": "SIGSEGV",
        "COREDUMP_TIMESTAMP": "1764800000000000",
        "COREDUMP_EXE": "/usr/bin/sometool",
        "COREDUMP_COMM": "sometool",
        "COREDUMP_CMDLINE": "sometool --flag",
        "MESSAGE": "Process 4321 (sometool) of user 1000 dumped core.\n\nStack trace of thread 4321:\n#0 0x1 f (x)",
    }
    base.update(fields)
    return base


class Reports(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        patcher = mock.patch.object(crash_reports, "ferry_log_dir", return_value=self.dir.name)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(self.dir.cleanup)

    def test_program(self):
        with mock.patch.object(crash_reports, "_desktop_for", return_value=None):
            report = crash_reports.from_coredump(entry(), uid=UID)
        self.assertEqual(report["name"], "sometool")
        self.assertEqual(report["signal"], "SIGSEGV")
        self.assertEqual(report["pid"], "4321")
        self.assertAlmostEqual(report["time"], 1764800000.0)
        self.assertIn("Stack trace", report["details"])
        self.assertFalse(crash_reports.wants_window(report))   # no window of its own

    def test_someone_elses(self):
        self.assertIsNone(crash_reports.from_coredump(entry(COREDUMP_UID="0"), uid=UID))
        self.assertIsNone(crash_reports.from_coredump(entry(COREDUMP_UID=""), uid=UID))

    def test_bytes_field(self):
        report = crash_reports.from_coredump(entry(COREDUMP_COMM=list(b"caf\xc3\xa9")), uid=UID)
        self.assertEqual(report["name"][:3], "caf")

    def test_app_with_entry(self):
        info = mock.Mock()
        info.get_id.return_value = "org.example.Tool.desktop"
        info.get_name.return_value = "Example Tool"
        with mock.patch.object(crash_reports, "_desktop_for", return_value=info) as found:
            report = crash_reports.from_coredump(
                entry(COREDUMP_EXE="/usr/bin/python3.12", COREDUMP_COMM="freemac-tool",
                      COREDUMP_CMDLINE="/usr/bin/python3 /usr/bin/freemac-tool"), uid=UID)
        self.assertIn("freemac-tool", found.call_args[0][0])   # the script, not python3
        self.assertEqual(report["name"], "Example Tool")
        self.assertEqual(report["desktop"], "org.example.Tool.desktop")
        self.assertTrue(crash_reports.wants_window(report))

    def test_mac_app_with_spaces(self):
        cmd = "/usr/bin/ferry /home/pat/Applications/Sequel Ace.app/Contents/MacOS/Sequel Ace"
        self.assertEqual(crash_reports._mac_app(cmd), "/home/pat/Applications/Sequel Ace.app")
        cwd = "/opt/My Apps/Thing.app/Contents/MacOS"
        self.assertEqual(crash_reports._mac_app("ferry ./Thing", cwd), "/opt/My Apps/Thing.app")
        self.assertIsNone(crash_reports._mac_app("/usr/bin/foot -e sh"))

    def test_mac_app_report(self):
        with open(os.path.join(self.dir.name, "Sequel Ace.log"), "w") as f:
            f.write("starting\nferry: the program ended on an Objective-C exception "
                    "(NSRangeException) that nothing caught\n")
        cmd = "ferry /tmp/nowhere/Sequel Ace.app/Contents/MacOS/Sequel Ace"
        report = crash_reports.from_coredump(
            entry(COREDUMP_EXE="/usr/bin/ferry", COREDUMP_COMM="ferry", COREDUMP_CMDLINE=cmd,
                  COREDUMP_SIGNAL_NAME="SIGABRT", COREDUMP_TIMESTAMP=str(int(time.time() * 1e6))), uid=UID)
        self.assertEqual(report["kind"], "mac")
        self.assertEqual(report["name"], "Sequel Ace")
        self.assertEqual(report["app"], "/tmp/nowhere/Sequel Ace.app")
        self.assertIn("NSRangeException", report["details"])
        self.assertFalse(report["quiet"])
        self.assertTrue(crash_reports.wants_window(report))

    def test_stopped_while_opening(self):
        with open(os.path.join(self.dir.name, "Thing.opened"), "w") as f:
            f.write("/x/Thing.app\n")
        now = time.time()
        report = crash_reports.from_coredump(
            entry(COREDUMP_CMDLINE="ferry /x/Thing.app/Contents/MacOS/Thing",
                  COREDUMP_TIMESTAMP=str(int(now * 1e6))), uid=UID)
        self.assertTrue(report["quiet"])
        later = crash_reports.from_coredump(
            entry(COREDUMP_CMDLINE="ferry /x/Thing.app/Contents/MacOS/Thing",
                  COREDUMP_TIMESTAMP=str(int((now + 60) * 1e6))), uid=UID)
        self.assertFalse(later["quiet"])

    def test_save_parse_prune(self):
        folder = os.path.join(self.dir.name, "reports")
        report = {"kind": "mac", "name": "Odd/Name", "path": "/a/Odd.app", "pid": "", "signal": "SIGSEGV",
                  "time": 1764800000.0, "command": "", "desktop": "", "app": "/a/Odd.app",
                  "details": "the stack"}
        path = crash_reports.save(report, folder)
        self.assertTrue(os.path.basename(path).startswith("Odd_Name_"))
        with open(path) as f:
            text = f.read()
        self.assertIn("Stopped by: SIGSEGV", text)
        self.assertTrue(text.rstrip().endswith("the stack"))
        self.assertEqual(crash_reports.parse(text),
                         {"kind": "mac", "name": "Odd/Name", "desktop": "", "app": "/a/Odd.app"})
        second = crash_reports.save(report, folder)
        self.assertNotEqual(path, second)   # same second: a name of its own
        with mock.patch.object(crash_reports, "KEEP", 3):
            for i in range(5):
                report["time"] += 1
                crash_reports.save(report, folder)
        self.assertEqual(len(os.listdir(folder)), 3)

    def test_one_window_per_app(self):
        watcher = crash_reports.Watcher()
        report = {"kind": "program", "name": "Tool", "path": "", "pid": "", "signal": "SIGSEGV",
                  "time": 1764800000.0, "command": "", "desktop": "tool.desktop", "app": "", "details": ""}
        with mock.patch.object(crash_reports, "save", return_value="/r.crash"), \
                mock.patch.object(crash_reports.subprocess, "Popen") as popen:
            watcher.handle(dict(report))
            watcher.handle(dict(report))
            watcher.handle(dict(report, quiet=True, desktop="other.desktop"))
            watcher.handle(dict(report, desktop=""))
        self.assertEqual(popen.call_count, 1)
        self.assertEqual(popen.call_args[0][0], ["freemac-crash-reporter", "/r.crash"])


if __name__ == "__main__":
    unittest.main()
