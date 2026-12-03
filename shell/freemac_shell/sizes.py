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


def short(size, largest="PB", trim=True):
    """"1 byte", "640 MB", "1.5 TB", "512 GB": a disk's size, as Finder
    writes one, whole from 100 of a unit up and with one place below that
    (none when it is .0, unless trim is False: "50.0 MB"). The installer,
    About This Computer and Storage write sizes this way (freemac 1.304;
    before, each had its own)."""
    if round(size) == 1:
        return "1 byte"
    for unit in UNITS + ("PB",):
        if unit == "bytes":
            if round(size) < 1000:
                return f"{size:.0f} bytes"
        elif round(size, 1) < 100:
            return (f"{size:.1f}".removesuffix(".0") if trim else f"{size:.1f}") + f" {unit}"
        elif round(size) < 1000 or unit == largest:
            return f"{size:,.0f} {unit}"
        size /= 1000
