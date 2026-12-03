# SPDX-License-Identifier: GPL-3.0-or-later
"""File sizes in words, as Finder counts them (1 KB is 1000 bytes)."""

UNITS = ("bytes", "KB", "MB", "GB", "TB")


def words(size, largest="TB"):
    """"1 byte", "999 bytes", "1.0 MB". A size that rounds up to 1000 of a
    unit is written in the next one: 999,999 bytes is 1.0 MB, not 1000.0 KB."""
    if round(size) == 1:
        return "1 byte"
    for unit in UNITS:
        if unit == "bytes":
            if round(size) < 1000:
                return f"{size:.0f} bytes"
        elif round(size, 1) < 1000 or unit == largest:
            return f"{size:,.1f} {unit}"
        size /= 1000
