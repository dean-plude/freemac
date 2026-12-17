# SPDX-License-Identifier: GPL-3.0-or-later
"""An install or update stopped by "dpkg was interrupted" finishes the
earlier installation and goes on, with nothing for the person to type.

Nothing here runs dpkg, apt or pkexec: each is a made-up command that
records how it was called.

    python3 -m unittest discover -s shell/tests
"""
import importlib.machinery
import importlib.util
import os
import subprocess
import sys
import tempfile
import types
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import package_repair  # noqa: E402

OVERLAY = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay")
PATH = os.path.join(OVERLAY, "usr", "libexec", "freemac-package-repair")
loader = importlib.machinery.SourceFileLoader("package_repair_helper", PATH)
helper = importlib.util.module_from_spec(importlib.util.spec_from_loader("package_repair_helper", loader))
loader.exec_module(helper)

APT_SAYS = "E: dpkg was interrupted, you must manually run 'dpkg --configure -a' to correct the problem."


class Stopped(Exception):
    """Stands for PackageKit's GLib.Error: the text is in .message."""

    def __init__(self, message):
        super().__init__("pk-client-error-quark: " + message)
        self.message = message


class Asking(unittest.TestCase):
    """What Harbor and the installer do with the error (package_repair.attempt)."""

    def work(self, fails):
        calls = []

        def work():
            calls.append(1)
            if len(calls) <= len(fails):
                raise fails[len(calls) - 1]
            return "done"
        return work, calls

    def test_goes_through_untouched(self):
        work, calls = self.work([])
        repairs = []
        self.assertEqual(package_repair.attempt(work, repair=lambda: repairs.append(1) or True), "done")
        self.assertEqual((len(calls), repairs), (1, []))

    def test_interrupted_is_finished_and_tried_again(self):
        work, calls = self.work([Stopped(APT_SAYS)])
        repairs, said = [], []
        got = package_repair.attempt(work, repair=lambda: repairs.append(1) or True, say=said.append)
        self.assertEqual((got, len(calls), len(repairs)), ("done", 2, 1))
        self.assertEqual(said, [package_repair.SAYING])

    def test_plain_exception_text_counts_too(self):
        work, calls = self.work([RuntimeError(APT_SAYS)])
        self.assertEqual(package_repair.attempt(work, repair=lambda: True), "done")
        self.assertEqual(len(calls), 2)

    def test_another_error_is_left_alone(self):
        work, calls = self.work([Stopped("Failed to obtain authentication.")])
        repairs = []
        with self.assertRaises(Stopped):
            package_repair.attempt(work, repair=lambda: repairs.append(1) or True)
        self.assertEqual((len(calls), repairs), (1, []))

    def test_repair_that_fails_says_so_plainly(self):
        work, calls = self.work([Stopped(APT_SAYS)])
        with self.assertRaises(package_repair.RepairFailed) as caught:
            package_repair.attempt(work, repair=lambda: False)
        self.assertEqual(len(calls), 1)
        self.assertNotIn("dpkg", str(caught.exception))
        self.assertIn("Restart", str(caught.exception))

    def test_only_one_more_try(self):
        work, calls = self.work([Stopped(APT_SAYS), Stopped(APT_SAYS)])
        repairs = []
        with self.assertRaises(Stopped):
            package_repair.attempt(work, repair=lambda: repairs.append(1) or True)
        self.assertEqual((len(calls), len(repairs)), (2, 1))

    def test_the_words_it_looks_for(self):
        self.assertTrue(package_repair.says_interrupted(APT_SAYS))
        self.assertTrue(package_repair.says_interrupted("Run 'dpkg --configure -a' first"))
        self.assertFalse(package_repair.says_interrupted("Could not get lock /var/lib/dpkg/lock-frontend"))
        self.assertFalse(package_repair.says_interrupted(None))

    def test_repair_runs_the_helper_through_pkexec(self):
        seen = []

        def run(argv, **_kw):
            seen.append(argv)
            return types.SimpleNamespace(returncode=0)
        self.assertTrue(package_repair.repair(run=run))
        self.assertEqual(seen, [["pkexec", "/usr/libexec/freemac-package-repair"]])
        self.assertFalse(package_repair.repair(run=lambda *a, **k: types.SimpleNamespace(returncode=126)))

        def missing(*_a, **_k):
            raise FileNotFoundError("pkexec")
        self.assertFalse(package_repair.repair(run=missing))


class Helper(unittest.TestCase):
    """The helper that runs as root (build/overlay/usr/libexec/freemac-package-repair)."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.updates = tmp.name

    def note(self, name="0001"):
        open(os.path.join(self.updates, name), "w").close()

    def test_dpkg_note_is_what_counts(self):
        self.assertFalse(helper.interrupted(self.updates))
        self.note("tmp.i")                       # dpkg's own scratch file isn't a note
        self.assertFalse(helper.interrupted(self.updates))
        self.note("0003")
        self.assertTrue(helper.interrupted(self.updates))
        self.assertTrue(package_repair.interrupted(self.updates))
        self.assertFalse(helper.interrupted(os.path.join(self.updates, "gone")))

    def runner(self, results):
        calls = []

        def run(argv, **kw):
            calls.append((argv, kw))
            code, text = results[min(len(calls), len(results)) - 1]
            if argv[0] == "dpkg" and code == 0:
                for name in os.listdir(self.updates):
                    os.remove(os.path.join(self.updates, name))   # dpkg finished: its note goes
            return types.SimpleNamespace(returncode=code, stdout=text)
        return run, calls

    def test_configures_then_lets_apt_fix_the_rest(self):
        self.note()
        run, calls = self.runner([(0, "Setting up thing (1.0) ...\n"), (0, "")])
        self.assertTrue(helper.repair(run=run, sleep=lambda s: None, updates=self.updates))
        self.assertEqual([c[0][0] for c in calls], ["dpkg", "apt-get"])
        dpkg, apt = calls[0][0], calls[1][0]
        self.assertEqual(dpkg[-2:], ["--configure", "-a"])
        self.assertIn("--force-confold", dpkg)            # the person's settings files are kept
        self.assertEqual(apt[-2:], ["--fix-broken", "install"])
        self.assertIn("-y", apt)
        for _argv, kw in calls:                           # no question can wait for an answer
            self.assertEqual(kw["env"]["DEBIAN_FRONTEND"], "noninteractive")
            self.assertEqual(kw["stdin"], subprocess.DEVNULL)

    def test_waits_while_another_installer_has_the_lock(self):
        self.note()
        locked = (2, "dpkg: error: dpkg frontend lock was locked by another process with pid 812\n")
        run, calls = self.runner([locked, locked, (0, ""), (0, "")])
        naps = []
        self.assertTrue(helper.repair(run=run, sleep=naps.append, updates=self.updates))
        self.assertEqual([c[0][0] for c in calls], ["dpkg", "dpkg", "dpkg", "apt-get"])
        self.assertEqual(len(naps), 2)

    def test_says_no_when_the_note_is_still_there(self):
        self.note()
        run, calls = self.runner([(1, "dpkg: error processing package thing (--configure)\n"), (100, "E: broken\n")])
        self.assertFalse(helper.repair(run=run, sleep=lambda s: None, updates=self.updates))
        self.assertEqual([c[0][0] for c in calls], ["dpkg", "apt-get"])   # one failure isn't waited on

    def test_check_and_usage(self):
        self.assertEqual(helper.main(["x", "--bogus"]), 2)
        self.assertIn(helper.main(["x", "--check"]), (0, 1))


class Shipped(unittest.TestCase):
    """The pieces that make it run on a real computer are all there."""

    def test_helper_can_run(self):
        self.assertTrue(os.access(PATH, os.X_OK))

    def test_start_up_service(self):
        with open(os.path.join(OVERLAY, "etc", "systemd", "system", "freemac-package-repair.service")) as f:
            unit = f.read()
        self.assertIn("ExecStart=/usr/libexec/freemac-package-repair", unit)
        self.assertIn("ConditionDirectoryNotEmpty=/var/lib/dpkg/updates", unit)
        self.assertIn("WantedBy=multi-user.target", unit)

    def test_enabled_on_new_and_updated_computers(self):
        top = os.path.join(OVERLAY, "..")
        with open(os.path.join(top, "build-iso.sh")) as f:
            self.assertIn("systemctl enable freemac-package-repair.service", f.read())
        with open(os.path.join(OVERLAY, "usr", "libexec", "freemac-update-helper")) as f:
            self.assertIn('"freemac-package-repair.service"', f.read())

    def test_password_question_is_for_the_helper(self):
        with open(os.path.join(OVERLAY, "usr", "share", "polkit-1", "actions",
                               "org.freemac.package-repair.policy")) as f:
            policy = f.read()
        self.assertIn(">/usr/libexec/freemac-package-repair<", policy)
        self.assertIn("auth_admin", policy)


if __name__ == "__main__":
    unittest.main()
