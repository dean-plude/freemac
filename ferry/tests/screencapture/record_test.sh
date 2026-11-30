#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs record.m on an X display of its own (freemac 1.291):
#
#   record_test.sh FERRY PROGRAM HOME
#
# Xvfb at 320x240, the program in a home of its own, asking with
# appkit/fake_asker.sh (freemac's own freemac-allow-control answering
# Allow).
set -u
ferry=$1; exe=$2; home=$3
here=$(cd "$(dirname "$0")/.." && pwd)
rm -rf "$home"; mkdir -p "$home"; chmod 700 "$home"
Xvfb -displayfd 3 -screen 0 320x240x24 -nolisten tcp -br 3> "$home/display" > "$home/xvfb.log" 2>&1 &
xvfb=$!
for i in $(seq 1 50); do [ -s "$home/display" ] && break; sleep 0.1; done
env -u WAYLAND_DISPLAY -u FERRY_CAPTURE -u FERRY_CAPTURE_NO_SHM DISPLAY=":$(cat "$home/display")" GDK_BACKEND=x11 \
    NO_AT_BRIDGE=1 HOME="$home" XDG_RUNTIME_DIR="$home" XDG_CONFIG_HOME= XDG_CACHE_HOME= XDG_DATA_HOME= GDK_SCALE= \
    FERRY_ACCESS_ASKER="$here/appkit/fake_asker.sh" timeout 120 "$ferry" "$exe" "$home"
status=$?
kill "$xvfb" 2> /dev/null; wait "$xvfb" 2> /dev/null
exit $status
