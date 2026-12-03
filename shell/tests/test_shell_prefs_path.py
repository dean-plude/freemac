# SPDX-License-Identifier: GPL-3.0-or-later
"""Every part of the shell that reads or writes shell.json uses one path,
under $XDG_CONFIG_HOME when it is set (freemac 1.304): Dials' choice of
clock, written through style.py, is the one region.py reads. Run from the
repository with

    python3 -m unittest discover -s shell/tests
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest

SHELL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

PROBE = """
import json, sys
from freemac_shell import region, screen_reader, services, speak, style
print(json.dumps([region.SHELL_PREFS, style.PREFS, screen_reader.PREFS, services.PREFS, speak.PREFS]))
style.save_prefs(clock="24")
print(json.dumps(region.h24()))
"""


class OnePath(unittest.TestCase):
    def test_xdg_config_home(self):
        with tempfile.TemporaryDirectory() as folder:
            env = dict(os.environ, XDG_CONFIG_HOME=folder, PYTHONPATH=SHELL)
            done = subprocess.run([sys.executable, "-c", PROBE], env=env, capture_output=True, text=True,
                                  timeout=60)
            if done.returncode and "gi" in done.stderr and "No module named" in done.stderr:
                self.skipTest("needs Python's gi bindings")
            self.assertEqual(done.returncode, 0, done.stderr)
            paths, h24 = done.stdout.strip().splitlines()[-2:]
            want = os.path.join(folder, "freemac", "shell.json")
            self.assertEqual(set(json.loads(paths)), {want})
            self.assertEqual(h24, "true")
            self.assertTrue(os.path.exists(want))


if __name__ == "__main__":
    unittest.main()
