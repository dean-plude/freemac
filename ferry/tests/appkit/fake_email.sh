#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# A stand-in for xdg-email in the sharing test (FERRY_SHARE_EMAIL): writes
# each argument on a line of $FERRY_FAKE_EMAIL_LOG, then "done".
for a in "$@"; do printf '[%s]\n' "$a"; done >> "${FERRY_FAKE_EMAIL_LOG:?}.part"
echo done >> "$FERRY_FAKE_EMAIL_LOG.part"
mv "$FERRY_FAKE_EMAIL_LOG.part" "$FERRY_FAKE_EMAIL_LOG"
