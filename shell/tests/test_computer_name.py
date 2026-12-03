# SPDX-License-Identifier: GPL-3.0-or-later
"""A computer name that begins with "-" is a name, not an option.

    python3 -m unittest discover -s shell/tests
"""
import os
import subprocess
import tempfile
import unittest

HELPER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay",
                      "usr", "libexec", "freemac-system-helper")


class ComputerName(unittest.TestCase):
    def test_dash(self):
        with tempfile.TemporaryDirectory() as folder:
            log, hosts = os.path.join(folder, "log"), os.path.join(folder, "hosts")
            open(hosts, "w").close()
            for name, body in (("hostnamectl", f'echo "$*" >> {log}'), ("systemctl", "exit 0")):
                path = os.path.join(folder, name)
                with open(path, "w") as f:
                    f.write(f"#!/bin/sh\n{body}\n")
                os.chmod(path, 0o755)
            with open(HELPER) as f:
                text = f.read().replace("/etc/hosts", hosts)
            helper = os.path.join(folder, "helper")
            with open(helper, "w") as f:
                f.write(text)
            subprocess.run(["sh", helper, "computer-name", "--version"], check=True,
                           env=dict(os.environ, PATH=folder + ":" + os.environ["PATH"]))
            with open(log) as f:
                self.assertEqual(f.read().splitlines(), ["set-hostname --pretty -- --version",
                                                         "set-hostname --static -- version",
                                                         "set-hostname --transient -- version"])


if __name__ == "__main__":
    unittest.main()
