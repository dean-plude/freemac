#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   shell/tests/lint.sh
#
# Looks through the desktop's Python (shell/ and scripts/) with pyflakes for
# the mistakes that crash a window only when someone uses it: a name used
# before it is set (Crew's editing crashed this way, freemac 1.317, when a
# loop variable named region hid the region module), a name that doesn't
# exist, and an import a loop variable hides. Warnings about unused names
# are left alone.
set -u
cd "$(dirname "$0")/../.."
found=$(python3 -m pyflakes shell scripts 2>&1 |
    grep -E "undefined name|referenced before assignment|shadowed by loop variable|undefined local variable|syntax error|invalid syntax")
if [ -n "$found" ]; then
    echo "$found"
    exit 1
fi
echo "pyflakes: no undefined or shadowed names"
