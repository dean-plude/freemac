# SPDX-License-Identifier: GPL-3.0-or-later
"""A Wi-Fi password with ":" or "\\" in it is shown as it is.

    python3 -m unittest discover -s shell/tests
"""
import os
import subprocess
import tempfile
import unittest

HELPER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build", "overlay",
                      "usr", "libexec", "freemac-wifi-password")
# Escapes as nmcli does, unless told "-e no".
NMCLI = r"""#!/bin/sh
case "$*" in
  *connection.type*) echo 802-11-wireless ;;
  "-e no "*) printf '%s\n' 'ab:c\d' ;;
  *) printf '%s\n' 'ab\:c\\d' ;;
esac
"""


class Password(unittest.TestCase):
    def test_as_it_is(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "nmcli")
            with open(path, "w") as f:
                f.write(NMCLI)
            os.chmod(path, 0o755)
            shown = subprocess.run(["sh", HELPER, "01234567-89ab-cdef-0123-456789abcdef"], capture_output=True,
                                   text=True, check=True, env=dict(os.environ, PATH=folder + ":" + os.environ["PATH"]))
            self.assertEqual(shown.stdout, "ab:c\\d\n")


if __name__ == "__main__":
    unittest.main()
