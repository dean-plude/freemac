# SPDX-License-Identifier: GPL-3.0-or-later
"""Quick Actions: small jobs on pictures, straight from a file's menu, as
Finder's Quick Actions are: Rotate Left, Rotate Right, and Create PDF, which
puts the pictures into one PDF, a page each.

A rotated picture is saved back in its own format (JPEG, PNG, TIFF, BMP);
pictures GdkPixbuf can't write (GIF, SVG, WebP) can't be rotated here, though
they can go into a PDF. Drawer and the desktop both use this. Original
freemac code.
"""
import errno
import os
import stat
import struct
import tempfile

import cairo
import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib  # noqa: E402

from . import locks, transfer  # noqa: E402

SAVE_AS = {".jpg": "jpeg", ".jpeg": "jpeg", ".png": "png", ".tif": "tiff", ".tiff": "tiff", ".bmp": "bmp"}
PAGE_LONG = 842   # points: an A4 page's long side; each picture fits a page this size


def is_picture(path):
    if not os.path.isfile(path):
        return False
    kind, _uncertain = Gio.content_type_guess(path, None)
    return bool(kind) and kind.startswith("image/")


def can_rotate(paths):
    return bool(paths) and all(is_picture(p) and os.path.splitext(p)[1].lower() in SAVE_AS for p in paths)


def can_make_pdf(paths):
    return bool(paths) and all(is_picture(p) for p in paths)


def _pages(path):
    """Whether a TIFF has more than one page (only the first could be kept)."""
    with open(path, "rb") as f:
        head = f.read(8)
        if head[:4] not in (b"II*\0", b"MM\0*"):
            return False
        order = "<" if head[:1] == b"I" else ">"
        f.seek(struct.unpack_from(order + "I", head, 4)[0])
        count = struct.unpack(order + "H", f.read(2))[0]
        f.seek(count * 12, 1)
        return f.read(4) not in (b"", b"\0\0\0\0")


def _exif(path):
    """A JPEG's EXIF block (its date, camera and place), set to say that the
    picture is upright, and without its small preview, which isn't turned."""
    try:
        with open(path, "rb") as f:
            if f.read(2) != b"\xff\xd8":
                return None
            while True:
                marker = f.read(2)
                if len(marker) < 2 or marker[0] != 0xFF or marker[1] in (0xD9, 0xDA):
                    return None
                size = struct.unpack(">H", f.read(2))[0]
                block = f.read(size - 2)
                if marker[1] == 0xE1 and block.startswith(b"Exif\0\0"):
                    break
        block = bytearray(block)
        order = {b"II": "<", b"MM": ">"}[bytes(block[6:8])]
        at = 6 + struct.unpack_from(order + "I", block, 10)[0]
        count = struct.unpack_from(order + "H", block, at)[0]
        for n in range(count):
            entry = at + 2 + n * 12
            if struct.unpack_from(order + "H", block, entry)[0] == 0x0112:
                struct.pack_into(order + "HIHH", block, entry + 2, 3, 1, 1, 0)
        struct.pack_into(order + "I", block, at + 2 + count * 12, 0)
        return bytes(block)
    except (OSError, KeyError, struct.error):
        return None


def _keep(old, temp):
    """Give the turned picture what the old one had: its EXIF block, its
    permissions and its tags. Not its time: thumbnails are made anew."""
    exif = _exif(old)
    if exif is not None:
        with open(temp, "rb") as f:
            data = f.read()
        with open(temp, "wb") as f:
            f.write(data[:2] + b"\xff\xe1" + struct.pack(">H", len(exif) + 2) + exif + data[2:])
    try:
        for name in os.listxattr(old):
            os.setxattr(temp, name, os.getxattr(old, name))
    except OSError:
        pass   # a drive without them
    os.chmod(temp, stat.S_IMODE(os.stat(old).st_mode))


def rotate(paths, clockwise):
    """Turn each picture a quarter turn and save it in place. Returns the
    first error, or None. A locked picture, or a TIFF with several pages,
    is left as it is."""
    angle = GdkPixbuf.PixbufRotation.CLOCKWISE if clockwise else GdkPixbuf.PixbufRotation.COUNTERCLOCKWISE
    error = None
    for path in paths:
        kind = SAVE_AS.get(os.path.splitext(path)[1].lower())
        if kind is None:
            continue
        try:
            if locks.is_locked(path):
                raise OSError(errno.EPERM, "The picture is locked", path)
            if kind == "tiff" and _pages(path):
                raise OSError(errno.ENOTSUP, "The picture has several pages", path)
            pixbuf = GdkPixbuf.Pixbuf.new_from_file(path)
            pixbuf = pixbuf.apply_embedded_orientation() or pixbuf
            turned = pixbuf.rotate_simple(angle)
            keys, values = (["quality"], ["92"]) if kind == "jpeg" else ([], [])
            handle, temp = tempfile.mkstemp(prefix=".turning-", dir=os.path.dirname(os.path.abspath(path)))
            os.close(handle)
            try:
                turned.savev(temp, kind, keys, values)
                _keep(path, temp)
                os.replace(temp, path)
            except BaseException:
                os.unlink(temp)
                raise
        except (GLib.Error, OSError, struct.error) as err:
            error = error or err
    return error


def make_pdf(paths):
    """One PDF beside the pictures with a page for each, in the order given.
    Returns the PDF's path (or None) and the first error."""
    if not paths:
        return None, None
    folder = os.path.dirname(os.path.abspath(paths[0]))
    stem = os.path.splitext(os.path.basename(paths[0]))[0] if len(paths) == 1 else "Pictures"
    target = os.path.join(folder, transfer.free_name(folder, stem + ".pdf"))
    surface, error, pages = None, None, 0
    try:
        for path in paths:
            try:
                pixbuf = GdkPixbuf.Pixbuf.new_from_file(path)
            except GLib.Error as err:
                error = error or err
                continue
            pixbuf = pixbuf.apply_embedded_orientation() or pixbuf
            w, h = pixbuf.get_width(), pixbuf.get_height()
            scale = min(1.0, PAGE_LONG / max(w, h))
            page_w, page_h = w * scale, h * scale
            if surface is None:
                surface = cairo.PDFSurface(target, page_w, page_h)
            else:
                surface.set_size(page_w, page_h)
            cr = cairo.Context(surface)
            cr.scale(scale, scale)
            Gdk.cairo_set_source_pixbuf(cr, pixbuf, 0, 0)
            cr.paint()
            cr.show_page()
            pages += 1
        if surface is not None:
            surface.finish()
    except (cairo.Error, OSError) as err:
        error = error or err
    if not pages:
        try:
            os.unlink(target)
        except OSError:
            pass
        return None, error
    transfer.note_done({"kind": "copy", "made": [target], "replaced": []})
    return target, error
