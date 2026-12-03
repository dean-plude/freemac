# SPDX-License-Identifier: GPL-3.0-or-later
"""freemac-agents: the session's small background jobs in one process.

Four jobs that have no window used to each run in a Python process of their
own from the start of the session, each costing 9 to 16 MB of memory that
can't be given back: the idle timers and keep-awake service (freemac-lock
--watch), Logbook's tracker (freemac-logbook --track), the Applications
folder watcher (freemac-mac-app watch) and the daily look for updates
(freemac-harbor --check): 54 MB for the four in a 4 GB test PC. Since
freemac 1.298 they share one process. The crash reporter's watch (1.313)
runs here too.

Each of those commands still works, and runs this: the first one started
takes a lock and runs every job, and the others, finding the lock taken,
leave at once. So a person's own wayfire.ini from before, which starts all
four, and the new one, which starts freemac-agents, both end with one
process.

    freemac-agents            run the jobs (once per session)
    freemac-agents --running  exit 0 if they are running

Original freemac code.
"""
import fcntl
import os
import signal
import sys
import threading

from gi.repository import GLib

_lock = None


def lock_path():
    return os.path.join(GLib.get_user_runtime_dir(), "freemac-agents.lock")


def running():
    """True while another process runs the jobs."""
    try:
        fd = os.open(lock_path(), os.O_RDONLY)
    except OSError:
        return False
    try:
        fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        return False
    except OSError:
        return True
    finally:
        os.close(fd)


def _take_lock():
    global _lock
    path = lock_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return False
    os.ftruncate(fd, 0)
    os.write(fd, str(os.getpid()).encode())
    _lock = fd
    return True


def _in_thread(name, work):
    """A job that waits by sleeping runs on a thread of its own."""
    def body():
        try:
            work()
        except Exception as error:   # one job's bug must not stop the others
            print(f"freemac-agents: {name}:", error, file=sys.stderr)
    threading.Thread(target=body, name=name, daemon=True).start()


def _start_jobs():
    """Start every job; the stop functions of those on the main loop."""
    from . import crash_reports, harbor, latch, logbook, macapps
    stops = []
    for name, start in (("latch", latch.start_watch), ("logbook", logbook.start_track),
                        ("crash reports", crash_reports.start_watch)):
        try:
            stop = start()
        except Exception as error:
            print(f"freemac-agents: {name}:", error, file=sys.stderr)
            stop = None
        if stop:
            stops.append(stop)
    _in_thread("macapps", macapps.watch)
    _in_thread("harbor", harbor.check_loop)
    return stops


def run():
    """Run the jobs until the session ends; 0 at once if they already run."""
    if not _take_lock():
        return 0
    loop = GLib.MainLoop()
    stops = _start_jobs()
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, loop.quit)
    loop.run()
    for stop in stops:
        try:
            stop()
        except Exception as error:
            print("freemac-agents:", error, file=sys.stderr)
    return 0


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if "--running" in argv:
        return 0 if running() else 1
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    return run()


if __name__ == "__main__":
    sys.exit(main())
