# SPDX-License-Identifier: GPL-3.0-or-later
"""Nothing of a guest's is left for the next, locked folders included.

    python3 -m unittest discover -s shell/tests
"""
import os
import re
import shutil
import subprocess
import tempfile
import unittest

SESSION = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay",
                       "usr", "local", "bin", "freemac-session")
NOBODY = 65534

# Root goes into folders whatever their permissions, so as root the locked
# folders here wouldn't be locked, and the test would pass with or without
# the fix. Run as root, the session's function runs as nobody instead
# (freemac 1.304).
AS_ROOT = os.geteuid() == 0


class Guest(unittest.TestCase):
    @unittest.skipIf(AS_ROOT and not shutil.which("setpriv"),
                     "as root, locked folders aren't locked, and there is no setpriv to run as nobody")
    def test_emptied(self):
        with open(SESSION) as f:
            function = re.search(r"^empty_guest_home\(\) \{\n.*?^\}\n", f.read(), re.S | re.M).group(0)
        with tempfile.TemporaryDirectory() as folder:
            home, outside = os.path.join(folder, "guest"), os.path.join(folder, "outside")
            inner = os.path.join(home, "locked", "inner")
            os.makedirs(inner)
            os.makedirs(outside)
            for path in (os.path.join(inner, "secret"), os.path.join(outside, "kept")):
                with open(path, "w") as f:
                    f.write("x")
            os.symlink(outside, os.path.join(home, "link"))
            command = ["sh", "-c"]
            if AS_ROOT:
                for top, dirs, files in os.walk(folder):
                    for name in [top] + [os.path.join(top, n) for n in dirs + files]:
                        os.lchown(name, NOBODY, NOBODY)
                command = ["setpriv", f"--reuid={NOBODY}", f"--regid={NOBODY}", "--clear-groups"] + command
            os.chmod(outside, 0o555)
            os.chmod(inner, 0o555)
            os.chmod(os.path.join(home, "locked"), 0o000)
            try:
                script = function.replace("/home/guest", home) + "empty_guest_home\n"
                subprocess.run(command + [script], check=True)
                self.assertEqual(sorted(set(os.listdir(home)) & {"locked", "link"}), [])
                self.assertEqual((os.listdir(outside), os.stat(outside).st_mode & 0o777), (["kept"], 0o555))
            finally:
                subprocess.run(["chmod", "-R", "u+rwx", folder], check=False)


if __name__ == "__main__":
    unittest.main()
