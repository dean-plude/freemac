# SPDX-License-Identifier: GPL-3.0-or-later
"""An install or update that stops because an earlier one was cut off.

When packages were being installed as the computer lost power or was shut
down, dpkg keeps a note of it and apt refuses everything with "dpkg was
interrupted, you must manually run 'dpkg --configure -a' to correct the
problem". Harbor showed that line and nothing could be installed or updated
until someone ran the command in Terminal. Now Harbor has
/usr/libexec/freemac-package-repair finish the earlier installation (after an
administrator's password) and then does what was asked once more. The same
helper runs by itself at start-up when dpkg's note is there.
"""
import os
import subprocess

HELPER = "/usr/libexec/freemac-package-repair"
UPDATES = "/var/lib/dpkg/updates"
SAYING = "Finishing an installation that was interrupted earlier…"
FAILED = ("An earlier installation was interrupted and couldn't be finished. "
          "Restart the computer and try again.")


class RepairFailed(Exception):
    """The earlier installation couldn't be finished; str() is for the person."""

    def __init__(self):
        super().__init__(FAILED)


def interrupted(updates=UPDATES):
    """True when dpkg left a note of an unfinished run (apt's own test)."""
    try:
        return any(name.isdigit() for name in os.listdir(updates))
    except OSError:
        return False


def says_interrupted(message):
    """True for the error apt gives while dpkg's unfinished run stands."""
    text = (message or "").lower()
    return "dpkg was interrupted" in text or "dpkg --configure -a" in text


def repair(run=subprocess.run):
    """Has the helper finish the earlier installation. True when it did."""
    try:
        done = run(["pkexec", HELPER], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL)
    except OSError:
        return False
    return done.returncode == 0


def attempt(work, repair=repair, say=None):
    """Runs work(). If it stops because dpkg was interrupted, the earlier
    installation is finished and work() runs once more; any other error, and
    an error from the second run, is the caller's. RepairFailed when the
    earlier installation couldn't be finished."""
    try:
        return work()
    except Exception as err:   # GLib.Error from PackageKit; its text tells
        if not says_interrupted(getattr(err, "message", None) or str(err)):
            raise
    if say:
        say(SAYING)
    if not repair():
        raise RepairFailed()
    return work()
