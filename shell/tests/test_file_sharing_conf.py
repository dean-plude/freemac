# SPDX-License-Identifier: GPL-3.0-or-later
"""Turning on File Sharing leaves smb.conf's [global] whole, so guests still
get in. The helper runs on a copy with stand-ins for the system's commands.

    python3 -m unittest discover -s shell/tests
"""
import os
import pwd
import shutil
import subprocess
import tempfile
import unittest

HELPER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay",
                      "usr", "libexec", "freemac-system-helper")
STOCK = """[global]
   workgroup = OFFICE
   map to guest = bad user
[printers]
   path = /var/tmp
   printable = yes
"""


@unittest.skipUnless(shutil.which("testparm"), "needs Samba's testparm")
class FileSharing(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.samba = os.path.join(tmp.name, "samba")
        self.home = os.path.join(tmp.name, "home")
        self.bin = os.path.join(tmp.name, "bin")
        for folder in (self.samba, os.path.join(self.home, "Public"), self.bin):
            os.makedirs(folder)
        me = pwd.getpwuid(os.getuid()).pw_name
        for name, body in (("systemctl", "exit 0"), ("ufw", "exit 0"),
                           ("getent", f"echo '{me}:x:1:1::{self.home}:/bin/sh'")):
            with open(os.path.join(self.bin, name), "w") as f:
                f.write(f"#!/bin/sh\n{body}\n")
            os.chmod(f.name, 0o755)
        self.conf = os.path.join(self.samba, "smb.conf")
        with open(self.conf, "w") as f:
            f.write(STOCK)
        with open(HELPER) as f:
            text = f.read().replace("/etc/samba", self.samba).replace("\\/etc\\/samba", self.samba.replace("/", "\\/"))
        self.helper = os.path.join(tmp.name, "helper")
        with open(self.helper, "w") as f:
            f.write(text)

    def turn_on(self):
        env = dict(os.environ, PATH=self.bin + ":" + os.environ["PATH"], PKEXEC_UID=str(os.getuid()))
        subprocess.run(["sh", self.helper, "file-sharing", "on"], env=env, check=True)

    def value(self, section, name):
        return subprocess.run(["testparm", "-s", "--section-name", section, "--parameter-name", name, self.conf],
                              capture_output=True, text=True).stdout.strip()

    def test_global_stays_whole(self):
        for _ in range(2):   # on, off and on again
            self.turn_on()
            self.assertEqual(self.value("global", "workgroup"), "OFFICE")
            self.assertEqual(self.value("global", "map to guest").lower(), "bad user")
            self.assertEqual(self.value("Public", "path"), os.path.join(self.home, "Public"))
            self.assertEqual(self.value("Public", "guest ok"), "Yes")
            self.assertEqual(self.value("printers", "path"), "/var/tmp")
        with open(self.conf) as f:
            self.assertEqual(f.read().count("include ="), 2)


if __name__ == "__main__":
    unittest.main()
