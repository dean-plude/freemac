# SPDX-License-Identifier: GPL-3.0-or-later
"""An update cut off by a power cut can be finished, and then undone.

    python3 -m unittest discover -s shell/tests
"""
import importlib.machinery
import importlib.util
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import recovery_store  # noqa: E402

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay", "usr", "libexec",
                    "freemac-update-helper")
loader = importlib.machinery.SourceFileLoader("update_helper", PATH)
helper = importlib.util.module_from_spec(importlib.util.spec_from_loader("update_helper", loader))
loader.exec_module(helper)

RELEASE, A, B, NEW, OLD = "etc/os-release", "usr/a", "usr/b", "usr/new", "usr/old"


class PowerCut(Exception):
    pass


class Update(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        for patcher in (mock.patch.object(helper.os, "chown"), mock.patch.object(helper, "after"),
                        mock.patch.object(helper, "_plymouth"), mock.patch.object(helper, "say"),
                        mock.patch.object(helper.os, "sync")):
            patcher.start()
            self.addCleanup(patcher.stop)
        self.first = {RELEASE: 'ID=debian\nVERSION_ID="1"\n', A: "a1", B: "b1", OLD: "old1"}
        for path, text in self.first.items():
            self.write(path, text)
        self.write(helper.STATE + "/installed.json", json.dumps({"version": "1", "files": {OLD: {}}}))
        self.stage("2")

    def write(self, path, text):
        full = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w") as f:
            f.write(text)

    def stage(self, version):
        new = {RELEASE: f'ID=debian\nVERSION_ID="{version}"\n', A: "a" + version, B: "b" + version,
               NEW: "new" + version}
        for path, text in new.items():
            self.write(f"{helper.STATE}/pending/files/{path}", text)
        self.write(helper.STATE + "/pending/manifest.json", json.dumps(
            {"version": version, "base": "debian", "arch": "amd64", "files": {p: {} for p in new}}))
        return new

    def now(self):
        found = {}
        for path in (RELEASE, A, B, NEW, OLD):
            full = os.path.join(self.root, path)
            if os.path.exists(full):
                with open(full) as f:
                    found[path] = f.read()
        return found

    def cut_off(self, name, after):
        """Stop apply() at one call, as a power cut does."""
        real, calls = getattr(helper, name), []

        def stop(*args, **kwargs):
            calls.append(1)
            if len(calls) > after:
                raise PowerCut
            return real(*args, **kwargs)
        with mock.patch.object(helper, name, stop), self.assertRaises(PowerCut):
            helper.apply(self.root)

    def check_finish_and_undo(self):
        helper.apply(self.root)
        self.assertEqual((self.now()[A], self.now()[NEW], OLD in self.now()), ("a2", "new2", False))
        helper.rollback(self.root)
        self.assertEqual(self.now(), self.first)

    def test_not_cut_off(self):
        self.check_finish_and_undo()

    def test_while_installing(self):
        for after in (1, 2, 3):
            self.cut_off("_put", after)
        self.check_finish_and_undo()

    def test_while_saving(self):
        self.cut_off("_backup", 2)
        self.assertEqual(self.now(), self.first)
        self.check_finish_and_undo()

    def test_just_before_the_end(self):
        self.cut_off("after", 0)
        self.check_finish_and_undo()

    def test_another_update_comes_instead(self):
        self.cut_off("_put", 2)
        self.stage("3")
        helper.apply(self.root)
        self.assertEqual((self.now()[A], self.now()[B]), ("a3", "b3"))
        helper.rollback(self.root)
        self.assertEqual(self.now(), self.first)

    def test_undone_instead(self):
        self.cut_off("_put", 2)
        helper.rollback(self.root)
        self.assertEqual(self.now(), self.first)
        helper.apply(self.root)     # at the next restart: nothing is waiting
        self.assertEqual(self.now(), self.first)

    def test_undone_after_its_last_steps_were_cut_off(self):
        # freemac 1.304: cut off in after(), with previous/manifest.json
        # written and pending/ still there; Undo Last Update from Recovery
        # puts 1 back, and the next restart doesn't install 2 again.
        self.cut_off("after", 0)
        self.assertTrue(os.path.exists(os.path.join(self.root, helper.STATE, "previous", "manifest.json")))
        helper.rollback(self.root)
        self.assertEqual(self.now(), self.first)
        helper.apply(self.root)
        self.assertEqual(self.now(), self.first)

    def test_recovery_offers_to_undo_a_cut_off_update(self):
        # freemac 1.304: only previous/progress.json is there, and Recovery
        # still offers to put 1 back, as the helper can.
        self.cut_off("_put", 2)
        self.assertFalse(os.path.exists(os.path.join(self.root, helper.STATE, "previous", "manifest.json")))
        system = recovery_store.System(self.root, "freemac")
        self.assertEqual(recovery_store.update_undo(system)[0], "1")
        helper.rollback(self.root)
        self.assertEqual(recovery_store.update_undo(system)[0], None)

    def test_no_room(self):
        with mock.patch.object(helper, "_backup", side_effect=OSError("full")), self.assertRaises(helper.Failed):
            helper.apply(self.root)
        self.assertEqual(self.now(), self.first)

    def test_fails_after_a_power_cut(self):
        self.cut_off("_put", 2)
        real, calls = helper._put, []

        def put(*args):
            calls.append(1)
            if len(calls) == 2:
                raise OSError("bad disk")
            return real(*args)
        with mock.patch.object(helper, "_put", put), self.assertRaises(helper.Failed):
            helper.apply(self.root)
        self.assertEqual(self.now(), self.first)


if __name__ == "__main__":
    unittest.main()
