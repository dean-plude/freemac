#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   tests/swift-only.sh
#
# Runs only the Swift tests (tests/swift/run.sh), as tests/run.sh does at its
# end, for the check that builds Swift's runtime on each Ferry change
# (.github/workflows/swift-runtime.yml). Unlike tests/run.sh it fails when
# they are skipped, so a missing toolchain or runtime can't pass for green
# (freemac 1.317: the 29 Swift tests had been skipped on every change).
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
build="$here/build"
mkdir -p "$build"
export FERRY_SDK="$top/sdk"
export FERRY_MODULE_CACHE="$build/module-cache"
pass=0
fail=0
. "$here/swift/run.sh"
echo "$pass passed, $fail failed"
if [ "$pass" -eq 0 ] && [ "$fail" -eq 0 ]; then
    echo "the Swift tests were skipped"; exit 1
fi
[ "$fail" -eq 0 ]
