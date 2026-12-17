# SPDX-License-Identifier: GPL-3.0-or-later
"""Harbor: freemac's app centre.

Browse, search, install and remove open-source apps from the system's
package archive, and install system updates. Mac apps that Ferry runs are
listed too, and installed from their makers' own downloads (harbor_mac.py).

  freemac-harbor              open Harbor
  freemac-harbor --updates    open Harbor on the Updates page
  freemac-harbor --check      started at login: looks for updates once a day
                              and sends a notification when there are some

The catalogue is the distribution's AppStream data (names, summaries,
descriptions, categories and icons). Installing, removing and updating go
through PackageKit, which asks for an administrator password through
PolicyKit when it needs one. Mac apps aren't AppStream components: they come
from mac_catalogue.py and have tiles and pages of their own (MacTile,
MacDetails); they go into ~/Applications and need no password.
"""
import html
import os
import re
import subprocess
import sys
import threading
import time

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GdkPixbuf, Gio, GLib, Gtk, Pango  # noqa: E402

try:
    gi.require_version("AppStream", "1.0")
    from gi.repository import AppStream  # noqa: E402
except (ImportError, ValueError):
    AppStream = None
try:
    gi.require_version("PackageKitGlib", "1.0")
    from gi.repository import PackageKitGlib as PK  # noqa: E402
except (ImportError, ValueError):
    PK = None

from . import alert, beacon, harbor_mac, macapps, menus, package_repair, style  # noqa: E402

APP_ID = "org.freemac.Harbor"
ICON_SIZE = 48
CACHE = os.path.join(GLib.get_user_cache_dir(), "freemac", "harbor")
CATEGORIES = [
    ("Create", "applications-graphics-symbolic", ["Graphics", "AudioVideoEditing", "Photography"]),
    ("Work", "x-office-document-symbolic", ["Office", "ProjectManagement", "Finance"]),
    ("Play", "applications-games-symbolic", ["Game"]),
    ("Learn", "accessories-dictionary-symbolic", ["Education", "Science"]),
    ("Listen and Watch", "applications-multimedia-symbolic", ["AudioVideo", "Audio", "Video"]),
    ("Internet", "web-browser-symbolic", ["Network", "WebBrowser", "Email", "Chat"]),
    ("Develop", "applications-engineering-symbolic", ["Development", "IDE"]),
    ("Utilities", "applications-utilities-symbolic", ["Utility", "System"]),
]
# Apps shown first on the Explore page when the catalogue has them: widely
# used open-source programs, so a new user has somewhere to start.
PICKS = ["org.gimp.GIMP", "org.inkscape.Inkscape", "org.libreoffice.LibreOffice.writer",
         "libreoffice-writer.desktop", "org.videolan.VLC", "vlc.desktop", "org.mozilla.firefox",
         "firefox-esr.desktop", "org.mozilla.Thunderbird", "thunderbird.desktop",
         "org.kde.krita", "org.audacityteam.Audacity", "org.blender.Blender",
         "com.obsproject.Studio", "org.gnome.Rhythmbox3", "org.kde.kdenlive"]


# -- packages ----------------------------------------------------------------
def installed_packages():
    """Names of the installed packages, straight from dpkg (fast)."""
    try:
        out = subprocess.run(["dpkg-query", "-W", "-f", "${Package}\t${db:Status-Abbrev}\n"],
                             capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.TimeoutExpired):
        return set()
    return {name for name, _, status in (line.partition("\t") for line in out.splitlines())
            if status.startswith("ii")}


def plain_description(markup):
    """AppStream descriptions are a small XML subset; turn them into text."""
    if not markup:
        return ""
    text = re.sub(r"<li>\s*", "• ", markup)
    text = re.sub(r"</(p|li|ul|ol)>", "\n", text)
    text = re.sub(r"<[^>]+>", "", text)
    text = html.unescape(text)
    return re.sub(r"\n{3,}", "\n\n", text).strip()


class Packages:
    """PackageKit work on a worker thread; callbacks come back on the main loop."""

    def __init__(self):
        self.client = PK.Client() if PK else None
        self.busy = False

    @property
    def available(self):
        return self.client is not None

    def _run(self, work, done, progress=None, say=None):
        def progress_cb(prog, kind, _data=None):
            if progress and kind == PK.ProgressType.PERCENTAGE:
                pct = prog.get_percentage()
                if 0 <= pct <= 100:
                    GLib.idle_add(progress, pct / 100)

        def thread():
            # An install that was cut off earlier (a power cut) stops this
            # one with "dpkg was interrupted": it is finished first, and
            # this one tried again (package_repair).
            try:
                result = package_repair.attempt(lambda: work(progress_cb),
                                                say=lambda text: say and GLib.idle_add(say, text))
                error = None
            except GLib.Error as err:
                result, error = None, friendly_error(err)
            except package_repair.RepairFailed as err:
                result, error = None, str(err)
            self.busy = False
            GLib.idle_add(done, result, error)

        self.busy = True
        threading.Thread(target=thread, daemon=True).start()

    def resolve(self, names, cb):
        def work(progress_cb):
            filters = PK.filter_bitfield_from_string("arch;newest")
            res = self.client.resolve(filters, names, None, progress_cb, None)
            return [p.get_id() for p in res.get_package_array()]
        self._run(work, cb)

    def install(self, names, done, progress, say=None):
        def work(progress_cb):
            if lists_stale():
                # Old package lists point at versions the mirror no longer has.
                self.client.refresh_cache(False, None, progress_cb, None)
            filters = PK.filter_bitfield_from_string("arch;newest;~installed")
            ids = [p.get_id() for p in self.client.resolve(filters, names, None, progress_cb, None).get_package_array()]
            if not ids:
                raise GLib.Error("This app isn't in the archive any more. Try again after checking for updates.")
            flags = 1 << int(PK.TransactionFlagEnum.ONLY_TRUSTED)
            self.client.install_packages(flags, ids, None, progress_cb, None)
            return True
        self._run(work, done, progress, say)

    def remove(self, names, done, progress, say=None):
        def work(progress_cb):
            filters = PK.filter_bitfield_from_string("installed")
            ids = [p.get_id() for p in self.client.resolve(filters, names, None, progress_cb, None).get_package_array()]
            if ids:
                self.client.remove_packages(0, ids, True, True, None, progress_cb, None)
            return True
        self._run(work, done, progress, say)

    def updates(self, done, refresh=True):
        def work(progress_cb):
            if refresh:
                self.client.refresh_cache(False, None, progress_cb, None)
            res = self.client.get_updates(PK.filter_bitfield_from_string("none"), None, progress_cb, None)
            return [(p.get_id(), p.get_name(), p.get_version(), p.get_summary()) for p in res.get_package_array()]
        self._run(work, done)

    def update(self, ids, done, progress, say=None):
        def work(progress_cb):
            flags = 1 << int(PK.TransactionFlagEnum.ONLY_TRUSTED)
            self.client.update_packages(flags, ids, None, progress_cb, None)
            return True
        self._run(work, done, progress, say)


def lists_stale(max_age=2 * 86400):
    """True when apt's package lists are missing or more than two days old."""
    try:
        newest = max(entry.stat().st_mtime for entry in os.scandir("/var/lib/apt/lists")
                     if entry.name.endswith(("Packages", "Packages.lz4", "InRelease", "Release")))
    except (OSError, ValueError):
        return True
    return time.time() - newest > max_age


def friendly_error(err):
    message = err.message or str(err)
    lowered = message.lower()
    if "not authorized" in lowered or "authentication" in lowered or "cancelled" in lowered:
        return "Nothing was changed: the administrator password wasn't given."
    if "lock" in lowered:
        return "Another program is installing software. Try again when it's done."
    if "network" in lowered or "download" in lowered or "resolve" in lowered:
        return "Couldn't download. Check the internet connection and try again."
    return message.split("\n")[0][:300]


# -- catalogue ---------------------------------------------------------------
class Catalogue:
    def __init__(self):
        self.pool = None
        self.error = None
        if AppStream is None:
            self.error = "The app catalogue library (AppStream) isn't installed."
            return
        pool = AppStream.Pool.new()
        try:
            pool.load(None)
        except GLib.Error as err:
            self.error = err.message
            return
        if len(pool.get_components().as_array()) == 0:
            self.error = "empty"   # the package lists haven't been downloaded yet
            return
        self.pool = pool

    @staticmethod
    def apps(box):
        seen, out = set(), []
        for comp in box.as_array():
            if comp.get_kind() != AppStream.ComponentKind.DESKTOP_APP or not comp.get_pkgname():
                continue
            if comp.get_id() in seen:
                continue
            seen.add(comp.get_id())
            out.append(comp)
        return out

    def search(self, text):
        return self.apps(self.pool.search(text)) if self.pool and text.strip() else []

    def category(self, names):
        if not self.pool:
            return []
        found = self.apps(self.pool.get_components_by_categories(names))
        return sorted(found, key=lambda c: (c.get_name() or "").lower())

    def picks(self):
        if not self.pool:
            return []
        out, names = [], set()
        for cid in PICKS:
            for comp in self.apps(self.pool.get_components_by_id(cid)):
                if comp.get_name() not in names:
                    names.add(comp.get_name())
                    out.append(comp)
        return out

    def by_package(self, pkgnames):
        if not self.pool:
            return []
        out = []
        for comp in self.apps(self.pool.get_components()):
            if comp.get_pkgname() in pkgnames:
                out.append(comp)
        return sorted(out, key=lambda c: (c.get_name() or "").lower())


def app_icon(comp, size=ICON_SIZE, on_ready=None):
    """The best icon we can show without waiting: a cached file, then the
    icon theme. A remote icon is fetched in the background into Harbor's
    cache, and on_ready(pixbuf) is called when it arrives."""
    theme = Gtk.IconTheme.get_default()
    remote = None
    for icon in sorted(comp.get_icons(), key=lambda i: -(i.get_width() or 0)):
        kind = icon.get_kind()
        if kind in (AppStream.IconKind.CACHED, AppStream.IconKind.LOCAL):
            path = icon.get_filename()
            if path and os.path.exists(path):
                try:
                    return GdkPixbuf.Pixbuf.new_from_file_at_size(path, size, size)
                except GLib.Error:
                    pass
        elif kind == AppStream.IconKind.STOCK and theme.has_icon(icon.get_name()):
            try:
                return theme.load_icon(icon.get_name(), size, Gtk.IconLookupFlags.FORCE_SIZE)
            except GLib.Error:
                pass
        elif kind == AppStream.IconKind.REMOTE and remote is None:
            remote = icon.get_url()
    if remote and remote.startswith("https://") and on_ready:
        fetch_icon(remote, size, on_ready)
    return theme.load_icon("application-x-executable", size, Gtk.IconLookupFlags.FORCE_SIZE)


def fetch_icon(url, size, on_ready):
    os.makedirs(CACHE, exist_ok=True)
    name = re.sub(r"[^A-Za-z0-9._-]", "_", url.rsplit("/", 1)[-1])[-120:]
    path = os.path.join(CACHE, name)

    def deliver():
        try:
            on_ready(GdkPixbuf.Pixbuf.new_from_file_at_size(path, size, size))
        except GLib.Error:
            pass
        return False

    if os.path.exists(path):
        GLib.idle_add(deliver)
        return

    def loaded(source, result):
        try:
            ok, data, _etag = source.load_contents_finish(result)
        except GLib.Error:
            return
        if ok and data and len(data) < 2_000_000:
            with open(path + ".tmp", "wb") as f:
                f.write(data)
            os.replace(path + ".tmp", path)
            deliver()

    Gio.File.new_for_uri(url).load_contents_async(None, loaded)


def generic_mac_icon(size):
    theme = Gtk.IconTheme.get_default()
    name = macapps.GENERIC_ICON if theme.has_icon(macapps.GENERIC_ICON) else "application-x-executable"
    return theme.load_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)


_mac_icons_waiting = {}     # cache path -> [(size, on_ready)] while it downloads
_mac_icons_failed = set()


def mac_icon(app, size=ICON_SIZE, on_ready=None):
    """An installed Mac app's own icon (from its bundle, as the launcher
    shows it); before that, its maker's picture, fetched into Harbor's cache
    in the background (on_ready(pixbuf) when it arrives); else a generic one."""
    path = harbor_mac.installed_path(app)
    if path:
        pixbuf = macapps.cached_icon(path, size)
        if pixbuf is not None:
            return pixbuf
        return generic_mac_icon(size)
    cached = harbor_mac.icon_cache_path(app)
    if cached and os.path.isfile(cached):
        try:
            return GdkPixbuf.Pixbuf.new_from_file_at_size(cached, size, size)
        except GLib.Error:
            pass
    elif cached and on_ready and cached not in _mac_icons_failed:
        waiting = _mac_icons_waiting.setdefault(cached, [])
        waiting.append((size, on_ready))
        if len(waiting) == 1:
            def deliver(got):
                for want, ready in _mac_icons_waiting.pop(cached, []):
                    if not got:
                        continue
                    try:
                        ready(GdkPixbuf.Pixbuf.new_from_file_at_size(got, want, want))
                    except GLib.Error:
                        pass
                if not got:
                    _mac_icons_failed.add(cached)
                return False

            threading.Thread(target=lambda: GLib.idle_add(deliver, harbor_mac.fetch_icon(app)),
                             daemon=True).start()
    return generic_mac_icon(size)


# -- widgets -----------------------------------------------------------------
class AppTile(Gtk.FlowBoxChild):
    def __init__(self, comp, installed):
        super().__init__()
        self.comp = comp
        box = Gtk.Box(spacing=12, margin=10)
        self.image = Gtk.Image.new_from_pixbuf(app_icon(comp, on_ready=self._icon))
        box.pack_start(self.image, False, False, 0)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, valign=Gtk.Align.CENTER)
        name = Gtk.Label(label=comp.get_name() or comp.get_id(), xalign=0, ellipsize=Pango.EllipsizeMode.END)
        name.get_style_context().add_class("harbor-name")
        summary = Gtk.Label(label=comp.get_summary() or "", xalign=0, ellipsize=Pango.EllipsizeMode.END,
                            max_width_chars=34)
        summary.get_style_context().add_class("dim-label")
        texts.pack_start(name, False, False, 0)
        texts.pack_start(summary, False, False, 0)
        box.pack_start(texts, True, True, 0)
        if comp.get_pkgname() in installed:
            tick = Gtk.Image.new_from_icon_name("object-select-symbolic", Gtk.IconSize.BUTTON)
            tick.set_tooltip_text("Installed")
            box.pack_start(tick, False, False, 0)
        frame = Gtk.EventBox()
        frame.add(box)
        frame.get_style_context().add_class("harbor-tile")
        self.add(frame)
        self.set_size_request(300, -1)

    def _icon(self, pixbuf):
        self.image.set_from_pixbuf(pixbuf)


class MacTile(Gtk.FlowBoxChild):
    """A Mac app in a list: like AppTile, with "Mac app" under its name."""

    def __init__(self, app):
        super().__init__()
        self.comp = app
        box = Gtk.Box(spacing=12, margin=10)
        self.image = Gtk.Image.new_from_pixbuf(mac_icon(app, on_ready=self._icon))
        box.pack_start(self.image, False, False, 0)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2, valign=Gtk.Align.CENTER)
        name = Gtk.Label(label=app.name, xalign=0, ellipsize=Pango.EllipsizeMode.END)
        name.get_style_context().add_class("harbor-name")
        summary = Gtk.Label(label=app.summary, xalign=0, ellipsize=Pango.EllipsizeMode.END, max_width_chars=34)
        summary.get_style_context().add_class("dim-label")
        kind = Gtk.Label(label="Mac app", xalign=0)
        kind.get_style_context().add_class("harbor-kind")
        texts.pack_start(name, False, False, 0)
        texts.pack_start(summary, False, False, 0)
        texts.pack_start(kind, False, False, 0)
        box.pack_start(texts, True, True, 0)
        if harbor_mac.installed_path(app):
            tick = Gtk.Image.new_from_icon_name("object-select-symbolic", Gtk.IconSize.BUTTON)
            tick.set_tooltip_text("Installed")
            box.pack_start(tick, False, False, 0)
        frame = Gtk.EventBox()
        frame.add(box)
        frame.get_style_context().add_class("harbor-tile")
        self.add(frame)
        self.set_size_request(300, -1)

    def _icon(self, pixbuf):
        self.image.set_from_pixbuf(pixbuf)


def tile_grid():
    grid = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, homogeneous=True,
                       min_children_per_line=1, max_children_per_line=3,
                       row_spacing=8, column_spacing=8, valign=Gtk.Align.START)
    grid.set_activate_on_single_click(True)
    return grid


def scrolled(child):
    scroller = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER, vexpand=True)
    scroller.add(child)
    return scroller


def section(text):
    label = Gtk.Label(label=text, xalign=0)
    label.get_style_context().add_class("harbor-section")
    return label


class Details(Gtk.Box):
    """One app: icon, name, summary, the action button and the description."""

    def __init__(self, window, comp):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin=24)
        self.window, self.comp = window, comp
        top = Gtk.Box(spacing=18)
        self.image = Gtk.Image.new_from_pixbuf(app_icon(comp, 96, on_ready=self.image_ready))
        top.pack_start(self.image, False, False, 0)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4, valign=Gtk.Align.CENTER)
        name = Gtk.Label(label=comp.get_name(), xalign=0, wrap=True)
        name.get_style_context().add_class("harbor-title")
        texts.pack_start(name, False, False, 0)
        summary = Gtk.Label(label=comp.get_summary() or "", xalign=0, wrap=True)
        summary.get_style_context().add_class("dim-label")
        texts.pack_start(summary, False, False, 0)
        developer = comp.get_developer().get_name() if hasattr(comp, "get_developer") and comp.get_developer() else None
        if developer:
            dev = Gtk.Label(label=developer, xalign=0)
            dev.get_style_context().add_class("dim-label")
            texts.pack_start(dev, False, False, 0)
        top.pack_start(texts, True, True, 0)
        self.buttons = Gtk.Box(spacing=8, valign=Gtk.Align.CENTER)
        top.pack_start(self.buttons, False, False, 0)
        self.pack_start(top, False, False, 0)
        self.progress = Gtk.ProgressBar(no_show_all=True)
        self.pack_start(self.progress, False, False, 0)
        self.message = Gtk.Label(xalign=0, wrap=True, no_show_all=True)
        self.pack_start(self.message, False, False, 0)
        body = Gtk.Label(label=plain_description(comp.get_description()), xalign=0, yalign=0,
                         wrap=True, selectable=True, max_width_chars=90)
        self.pack_start(body, False, False, 0)
        facts = Gtk.Grid(column_spacing=18, row_spacing=4)
        rows = [("Package", comp.get_pkgname()), ("Licence", comp.get_project_license())]
        homepage = comp.get_url(AppStream.UrlKind.HOMEPAGE)
        for i, (label, value) in enumerate(r for r in rows if r[1]):
            key = Gtk.Label(label=label, xalign=1)
            key.get_style_context().add_class("dim-label")
            facts.attach(key, 0, i, 1, 1)
            facts.attach(Gtk.Label(label=value, xalign=0, selectable=True, wrap=True), 1, i, 1, 1)
        if homepage and homepage.startswith(("https://", "http://")):
            link = Gtk.LinkButton(uri=homepage, label="Website", halign=Gtk.Align.START)
            facts.attach(link, 0, len(rows), 2, 1)
        self.pack_start(facts, False, False, 0)
        self.refresh()

    def image_ready(self, pixbuf):
        self.image.set_from_pixbuf(pixbuf)

    def launchable(self):
        launch = self.comp.get_launchable(AppStream.LaunchableKind.DESKTOP_ID)
        entries = launch.get_entries() if launch else []
        for desktop_id in entries or [self.comp.get_id()]:
            if not desktop_id.endswith(".desktop"):
                desktop_id += ".desktop"
            try:
                info = Gio.DesktopAppInfo.new(desktop_id)
            except TypeError:
                info = None
            if info:
                return info
        return None

    def refresh(self):
        for child in self.buttons.get_children():
            self.buttons.remove(child)
        installed = self.comp.get_pkgname() in self.window.installed
        busy = self.window.packages.busy
        if installed:
            info = self.launchable()
            if info:
                open_button = Gtk.Button(label="Open")
                open_button.connect("clicked", lambda _b: info.launch([], None))
                self.buttons.pack_start(open_button, False, False, 0)
            remove = Gtk.Button(label="Remove", sensitive=not busy)
            remove.get_style_context().add_class("destructive-action")
            remove.connect("clicked", self.on_remove)
            self.buttons.pack_start(remove, False, False, 0)
        else:
            install = Gtk.Button(label="Install", sensitive=not busy and self.window.packages.available)
            install.get_style_context().add_class("suggested-action")
            install.connect("clicked", self.on_install)
            self.buttons.pack_start(install, False, False, 0)
        self.buttons.show_all()

    def busy(self, text):
        self.message.set_text(text)
        self.message.show()
        self.progress.set_fraction(0)
        self.progress.show()
        self.refresh()

    def finished(self, _result, error, done_text):
        self.progress.hide()
        self.window.reload_installed()
        if error:
            self.message.set_text(error)
        else:
            self.message.set_text(done_text)
        self.refresh()

    def on_install(self, _button):
        name = self.comp.get_name()
        self.window.packages.install([self.comp.get_pkgname()],
                                     lambda r, e: self.finished(r, e, f"{name} is installed."),
                                     self.progress.set_fraction, say=self.message.set_text)
        self.busy(f"Installing {name}…")

    def on_remove(self, _button):
        name = self.comp.get_name()
        answer = alert.ask(self.get_toplevel(), f"Remove {name}?", "Your own files made with it are kept.",
                           [("Cancel", Gtk.ResponseType.CANCEL), ("Remove", Gtk.ResponseType.OK)],
                           default=Gtk.ResponseType.OK, destructive=Gtk.ResponseType.OK,
                           icon=self.image.get_pixbuf())
        if answer != Gtk.ResponseType.OK:
            return
        self.window.packages.remove([self.comp.get_pkgname()],
                                    lambda r, e: self.finished(r, e, f"{name} was removed."),
                                    self.progress.set_fraction, say=self.message.set_text)
        self.busy(f"Removing {name}…")


class MacJob:
    """Installing or updating one Mac app on a thread of its own: its newest
    release is looked up, downloaded (cancellable) and installed. Pages that
    show it listen(callback) and are told as it goes; done(job, error) comes
    on the main loop when it ends. One runs at a time."""

    def __init__(self, app, done):
        self.app, self.done = app, done
        self.cancel = threading.Event()
        self.fraction, self.text = 0.0, f"Looking for the newest {app.name}…"
        self.installing = self.finished = False
        self.error = None
        self.listeners = []
        self._sent = 0.0

    def listen(self, callback):
        self.listeners.append(callback)
        callback(self)

    def _tell(self):
        for callback in list(self.listeners):
            callback(self)
        return False

    def _say(self, text):
        self.text = text
        return self._tell()

    def _progress(self, fraction):
        now = time.monotonic()
        if fraction is not None and fraction < 0.85 and now - self._sent < 0.1:
            return            # a download reports every chunk; the bar needs ten a second
        self._sent = now

        def apply():
            if (fraction is None or fraction >= 0.85) and not self.installing:
                self.installing = True
                self.text = f"Installing {self.app.name}…"
            self.fraction = fraction
            return self._tell()
        GLib.idle_add(apply)

    def start(self):
        def work():
            error = None
            try:
                release = harbor_mac.resolve(self.app)
                version = harbor_mac.display_version(release.version)
                words = f"Downloading {self.app.name} {version} from its maker…" if version else \
                    f"Downloading {self.app.name} from its maker…"
                GLib.idle_add(self._say, words)
                harbor_mac.install(self.app, release, self._progress, self.cancel)
            except harbor_mac.MacAppError as err:
                error = str(err)
            except OSError as err:
                error = f"{self.app.name} couldn't be installed: {err.strerror or err}."
            GLib.idle_add(self._finish, error)
        threading.Thread(target=work, daemon=True).start()

    def _finish(self, error):
        self.finished, self.error = True, error
        self.done(self, error)
        return self._tell()


class MacDetails(Gtk.Box):
    """One Mac app: what Details shows for a Linux app, with Install, Open,
    Update and Remove working on ~/Applications."""

    def __init__(self, window, app):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin=24)
        self.window, self.app = window, app
        self.installing_shown = None
        top = Gtk.Box(spacing=18)
        self.image = Gtk.Image.new_from_pixbuf(mac_icon(app, 96, on_ready=self.image_ready))
        top.pack_start(self.image, False, False, 0)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4, valign=Gtk.Align.CENTER)
        name = Gtk.Label(label=app.name, xalign=0, wrap=True)
        name.get_style_context().add_class("harbor-title")
        texts.pack_start(name, False, False, 0)
        summary = Gtk.Label(label=app.summary, xalign=0, wrap=True)
        summary.get_style_context().add_class("dim-label")
        texts.pack_start(summary, False, False, 0)
        kind = Gtk.Label(label="Mac app · runs with Ferry", xalign=0)
        kind.get_style_context().add_class("dim-label")
        texts.pack_start(kind, False, False, 0)
        top.pack_start(texts, True, True, 0)
        self.buttons = Gtk.Box(spacing=8, valign=Gtk.Align.CENTER)
        top.pack_start(self.buttons, False, False, 0)
        self.pack_start(top, False, False, 0)
        self.progress = Gtk.ProgressBar(no_show_all=True)
        self.pack_start(self.progress, False, False, 0)
        self.message = Gtk.Label(xalign=0, wrap=True, no_show_all=True)
        self.pack_start(self.message, False, False, 0)
        body = Gtk.Label(label=app.description, xalign=0, yalign=0, wrap=True, selectable=True, max_width_chars=90)
        self.pack_start(body, False, False, 0)
        where = Gtk.Label(label="Install downloads the newest Intel or universal build from its maker and puts it "
                                "in your Applications folder, where Ferry runs it. That may be a newer version "
                                "than the one tried with Ferry. Remove moves it to the Trash.",
                          xalign=0, wrap=True, max_width_chars=90)
        where.get_style_context().add_class("dim-label")
        self.pack_start(where, False, False, 0)
        self.facts = Gtk.Grid(column_spacing=18, row_spacing=4)
        self.pack_start(self.facts, False, False, 0)
        self.fill_facts()
        if not harbor_mac.ferry_available():
            self.say("Mac apps run with Ferry, which isn't on this computer. Dials > Software Update adds it.")
        self.refresh()
        job = window.mac_job
        if job is not None and job.app is app:
            job.listen(self.follow)

    def image_ready(self, pixbuf):
        self.image.set_from_pixbuf(pixbuf)

    def say(self, text):
        self.message.set_text(text)
        self.message.show()

    def fill_facts(self):
        for child in self.facts.get_children():
            self.facts.remove(child)
        version = harbor_mac.installed_version(self.app)
        rows = [("Installed", version and f"Version {version}"), ("Licence", self.app.licence),
                ("Download from", self.app.maker)]
        rows = [r for r in rows if r[1]]
        for i, (label, value) in enumerate(rows):
            key = Gtk.Label(label=label, xalign=1)
            key.get_style_context().add_class("dim-label")
            self.facts.attach(key, 0, i, 1, 1)
            self.facts.attach(Gtk.Label(label=value, xalign=0, selectable=True, wrap=True), 1, i, 1, 1)
        if self.app.homepage.startswith(("https://", "http://")):
            self.facts.attach(Gtk.LinkButton(uri=self.app.homepage, label="Website", halign=Gtk.Align.START),
                              0, len(rows), 2, 1)
        self.facts.show_all()

    def update_offered(self):
        return next((v for a, v in harbor_mac.pending_updates() if a is self.app), None)

    def refresh(self):
        for child in self.buttons.get_children():
            self.buttons.remove(child)
        job = self.window.mac_job
        mine = job is not None and job.app is self.app
        path = harbor_mac.installed_path(self.app)
        if mine:
            cancel = Gtk.Button(label="Cancel", sensitive=not job.installing)
            cancel.connect("clicked", lambda _b: job.cancel.set())
            self.buttons.pack_start(cancel, False, False, 0)
        elif path:
            open_button = Gtk.Button(label="Open")
            open_button.connect("clicked", lambda _b: harbor_mac.open_app(path))
            self.buttons.pack_start(open_button, False, False, 0)
            newer = self.update_offered()
            if newer:
                update = Gtk.Button(label="Update", sensitive=job is None and harbor_mac.ferry_available())
                update.set_tooltip_text(f"Version {harbor_mac.display_version(newer)} is out")
                update.get_style_context().add_class("suggested-action")
                update.connect("clicked", self.on_install)
                self.buttons.pack_start(update, False, False, 0)
            remove = Gtk.Button(label="Remove", sensitive=job is None)
            remove.get_style_context().add_class("destructive-action")
            remove.connect("clicked", self.on_remove)
            self.buttons.pack_start(remove, False, False, 0)
        else:
            install = Gtk.Button(label="Install", sensitive=job is None and harbor_mac.ferry_available())
            install.get_style_context().add_class("suggested-action")
            install.connect("clicked", self.on_install)
            self.buttons.pack_start(install, False, False, 0)
        self.buttons.show_all()

    def follow(self, job):
        if job.finished:
            self.progress.hide()
            self.say(job.error or f"{self.app.name} is installed. It's in your Applications folder and the app grid.")
            self.image.set_from_pixbuf(mac_icon(self.app, 96, on_ready=self.image_ready))
            self.fill_facts()
            self.refresh()
            return
        self.say(job.text)
        self.progress.show()
        if job.fraction is None:
            self.progress.pulse()
        else:
            self.progress.set_fraction(job.fraction)
        if self.installing_shown != job.installing:
            self.installing_shown = job.installing
            self.refresh()        # Cancel goes grey once the download is in

    def on_install(self, _button):
        job = self.window.start_mac_job(self.app)
        if job is not None:
            job.listen(self.follow)
        self.refresh()

    def on_remove(self, _button):
        name = self.app.name
        answer = alert.ask(self.get_toplevel(), f"Remove {name}?",
                           "It goes to the Trash, so you can put it back. Your own files made with it are kept.",
                           [("Cancel", Gtk.ResponseType.CANCEL), ("Remove", Gtk.ResponseType.OK)],
                           default=Gtk.ResponseType.OK, destructive=Gtk.ResponseType.OK,
                           icon=self.image.get_pixbuf())
        if answer != Gtk.ResponseType.OK:
            return
        try:
            harbor_mac.remove(self.app)
        except (harbor_mac.MacAppError, OSError) as err:
            self.say(str(err))
            return
        self.say(f"{name} was moved to the Trash.")
        self.image.set_from_pixbuf(mac_icon(self.app, 96, on_ready=self.image_ready))
        self.window.reload_installed()
        self.window.updates.show_mac()
        self.fill_facts()
        self.refresh()


class UpdatesPage(Gtk.Box):
    def __init__(self, window):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=12, margin=24)
        self.window = window
        self.ids = []
        top = Gtk.Box(spacing=12)
        self.headline = Gtk.Label(label="Updates", xalign=0)
        self.headline.get_style_context().add_class("harbor-title")
        top.pack_start(self.headline, True, True, 0)
        self.check = Gtk.Button(label="Check Now")
        self.check.connect("clicked", lambda _b: self.load(refresh=True))
        top.pack_start(self.check, False, False, 0)
        self.install = Gtk.Button(label="Update All", sensitive=False, no_show_all=True)
        self.install.get_style_context().add_class("suggested-action")
        self.install.connect("clicked", self.on_install)
        top.pack_start(self.install, False, False, 0)
        self.pack_start(top, False, False, 0)
        self.status = Gtk.Label(xalign=0, wrap=True)
        self.status.get_style_context().add_class("dim-label")
        self.pack_start(self.status, False, False, 0)
        self.progress = Gtk.ProgressBar(no_show_all=True)
        self.pack_start(self.progress, False, False, 0)
        self.list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.list.get_style_context().add_class("frame")
        self.list.set_no_show_all(True)
        # Newer official builds of the Mac apps in ~/Applications, each with
        # an Update button of its own.
        self.mac_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, no_show_all=True)
        self.mac_box.pack_start(section("Mac apps"), False, False, 0)
        self.mac_note = Gtk.Label(xalign=0, wrap=True)
        self.mac_note.get_style_context().add_class("dim-label")
        self.mac_box.pack_start(self.mac_note, False, False, 0)
        self.mac_progress = Gtk.ProgressBar(no_show_all=True)
        self.mac_box.pack_start(self.mac_progress, False, False, 0)
        self.mac_list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.mac_list.get_style_context().add_class("frame")
        self.mac_box.pack_start(self.mac_list, False, False, 0)
        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
        content.pack_start(self.list, False, False, 0)
        content.pack_start(self.mac_box, False, False, 0)
        self.pack_start(scrolled(content), True, True, 0)
        self.loaded = False
        self.pk_count, self.pk_checked = 0, False
        self.mac_updates = []

    def load(self, refresh=False):
        self.load_mac(refresh)
        if not self.window.packages.available:
            self.status.set_text("Updates need PackageKit, which isn't installed.")
            return
        if self.window.packages.busy:
            return
        self.loaded = True
        self.check.set_sensitive(False)
        self.install.set_sensitive(False)
        self.status.set_text("Checking for updates…")
        self.window.packages.updates(self.show_updates, refresh=refresh)

    def show_updates(self, result, error):
        self.check.set_sensitive(True)
        if not error and self.window.catalogue.pool is None:
            self.window.reload_catalogue()   # a refresh also brings the catalogue
        for row in self.list.get_children():
            self.list.remove(row)
        if not error:
            beacon.call("UpdatesChanged")   # the Dock badge follows what Harbor found
        if error:
            self.status.set_text(error)
            return
        result = result or []
        self.ids = [r[0] for r in result]
        self.pk_count, self.pk_checked = len(result), True
        self.update_headline()
        if not result:
            self.status.set_text("Everything on this computer has its latest updates.")
            self.list.hide()
            self.install.hide()
            return
        self.status.set_text("Security fixes and improvements from the archive. Some may need a restart.")
        for _pid, name, version, summary in sorted(result, key=lambda r: r[1]):
            row = Gtk.Box(spacing=12, margin=8)
            row.pack_start(Gtk.Label(label=name, xalign=0), False, False, 0)
            sub = Gtk.Label(label=summary or "", xalign=0, ellipsize=Pango.EllipsizeMode.END)
            sub.get_style_context().add_class("dim-label")
            row.pack_start(sub, True, True, 0)
            row.pack_start(Gtk.Label(label=version), False, False, 0)
            row.show_all()   # the list has no_show_all set, so show_all on it does nothing
            self.list.add(row)
        self.list.show()
        self.install.show()
        self.install.set_sensitive(True)

    def on_install(self, _button):
        self.install.set_sensitive(False)
        self.check.set_sensitive(False)
        self.status.set_text("Installing updates…")
        self.progress.set_fraction(0)
        self.progress.show()
        self.window.packages.update(self.ids, self.installed_updates, self.progress.set_fraction,
                                    say=self.status.set_text)

    def update_headline(self):
        total = self.pk_count + len(self.mac_updates)
        if total:
            self.headline.set_text(f"{total} update{'s' if total != 1 else ''}")
        elif self.pk_checked or not self.window.packages.available:
            self.headline.set_text("Up to date")

    # Mac apps ----------------------------------------------------------------
    def load_mac(self, refresh):
        """What the daily look found, or (Check Now) a new look straight away."""
        if not refresh or not harbor_mac.installed_apps():
            self.show_mac()
            return
        if self.window.mac_job is not None:
            return
        self.mac_note.set_text("Looking for newer versions of your Mac apps…")
        self.reveal_mac()

        def work():
            try:
                found = harbor_mac.check_updates(force=True)
            except (OSError, harbor_mac.MacAppError):
                found = None
            GLib.idle_add(self.show_mac, found)
        threading.Thread(target=work, daemon=True).start()

    def show_mac(self, found=None):
        self.mac_updates = harbor_mac.pending_updates() if found is None else found
        for row in self.mac_list.get_children():
            self.mac_list.remove(row)
        self.update_headline()
        if not self.mac_updates:
            self.mac_box.hide()
            return False
        busy = self.window.mac_job is not None
        for app, version in self.mac_updates:
            row = Gtk.Box(spacing=12, margin=8)
            row.pack_start(Gtk.Image.new_from_pixbuf(mac_icon(app, 32)), False, False, 0)
            row.pack_start(Gtk.Label(label=app.name, xalign=0), False, False, 0)
            sub = Gtk.Label(label=f"{harbor_mac.display_version(harbor_mac.current_version(app))} → "
                                  f"{harbor_mac.display_version(version)}", xalign=0)
            sub.get_style_context().add_class("dim-label")
            row.pack_start(sub, True, True, 0)
            button = Gtk.Button(label="Update", sensitive=not busy and harbor_mac.ferry_available())
            button.connect("clicked", lambda _b, a=app: self.on_mac_update(a))
            row.pack_start(button, False, False, 0)
            self.mac_list.add(row)
        self.mac_note.set_text("Newer official builds from the apps' makers.")
        self.reveal_mac()
        return False

    def reveal_mac(self):
        # The box has no_show_all (the window's show_all leaves it hidden), so
        # show_all on it would do nothing: its children are shown one by one,
        # and the progress bar, which has no_show_all too, stays as it is.
        for child in self.mac_box.get_children():
            child.show_all()
        self.mac_box.show()

    def on_mac_update(self, app):
        job = self.window.start_mac_job(app)
        if job is not None:
            job.listen(self.follow_mac)
            self.show_mac(self.mac_updates)    # the other Update buttons wait

    def follow_mac(self, job):
        if job.finished:
            self.mac_progress.hide()
            if job.error:
                self.mac_note.set_text(job.error)
                self.reveal_mac()
            elif self.mac_updates:
                self.mac_note.set_text(f"{job.app.name} is up to date.")
            return
        self.mac_note.set_text(job.text)
        self.mac_progress.show()
        if job.fraction is None:
            self.mac_progress.pulse()
        else:
            self.mac_progress.set_fraction(job.fraction)

    def installed_updates(self, _result, error):
        self.progress.hide()
        self.check.set_sensitive(True)
        if error:
            self.status.set_text(error)
            self.install.set_sensitive(True)
            return
        self.window.reload_installed()
        needs_restart = os.path.exists("/run/reboot-required") or os.path.exists("/var/run/reboot-required")
        self.load(refresh=False)
        if needs_restart:
            self.status.set_text("Updates installed. Restart the computer to finish.")


class HarborWindow(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Harbor")
        self.set_default_size(960, 600)
        self.catalogue = app.catalogue
        self.packages = app.packages
        self.installed = installed_packages()
        self.history = []
        self.result_apps = []
        self.mac_job = None        # the Mac app being installed or updated, if any

        header = Gtk.HeaderBar(show_close_button=True)
        self.set_titlebar(header)
        self.back = Gtk.Button.new_from_icon_name("go-previous-symbolic", Gtk.IconSize.BUTTON)
        self.back.set_tooltip_text("Back")
        self.back.connect("clicked", lambda _b: self.go_back())
        self.back.set_no_show_all(True)
        header.pack_start(self.back)
        self.tabs = Gtk.StackSwitcher()
        header.set_custom_title(self.tabs)
        self.search = Gtk.SearchEntry(placeholder_text="Search apps", width_chars=24)
        self.search.connect("search-changed", self.on_search)
        self.search.connect("activate", self.on_search_enter)
        header.pack_end(self.search)

        # The three tabs live in their own stack so the switcher shows only
        # them; search results and an app's page sit beside it.
        self.tabs_stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE)
        self.tabs.set_stack(self.tabs_stack)
        self.explore = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin=24)
        self.tabs_stack.add_titled(scrolled(self.explore), "explore", "Explore")
        self.installed_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin=24)
        self.tabs_stack.add_titled(scrolled(self.installed_box), "installed", "Installed")
        self.updates = UpdatesPage(self)
        self.tabs_stack.add_titled(self.updates, "updates", "Updates")
        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE)
        self.stack.add_named(self.tabs_stack, "tabs")
        self.results = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, margin=24)
        self.stack.add_named(scrolled(self.results), "results")
        self.detail_holder = Gtk.Box()
        self.stack.add_named(self.detail_holder, "details")
        self.stack.connect("notify::visible-child-name", self.on_page)
        self.tabs_stack.connect("notify::visible-child-name", self.on_tab)
        self.add(self.stack)
        self.connect("key-press-event", self.on_key)
        menus.add_actions(self, {
            "close": self.close,
            "find": self.search.grab_focus,
            "back": lambda: self.back.get_visible() and self.go_back(),
            "show-explore": lambda: self.show_page("explore"),
            "show-installed": lambda: self.show_page("installed"),
            "show-updates": lambda: self.show_page("updates"),
            "check-updates": self.check_updates,
        })

        css = Gtk.CssProvider()
        css.load_from_data(b"""
            .harbor-tile { border-radius: 12px; background-color: alpha(currentColor, 0.05); }
            .harbor-tile:hover { background-color: alpha(currentColor, 0.10); }
            .harbor-name { font-weight: bold; }
            .harbor-title { font-size: 22px; font-weight: bold; }
            .harbor-section { font-size: 16px; font-weight: bold; margin-top: 6px; }
            .harbor-category { padding: 14px; border-radius: 12px; }
            .harbor-kind { font-size: smaller; opacity: 0.6; }
        """)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.build_explore()
        self.build_installed()
        self.show_all()

    def on_key(self, _window, event):
        """Ctrl+F and typing anywhere go to the search field; Escape and
        Alt+Left go back."""
        ctrl = event.state & Gdk.ModifierType.CONTROL_MASK
        alt = event.state & Gdk.ModifierType.MOD1_MASK
        if ctrl and event.keyval in (Gdk.KEY_f, Gdk.KEY_F):
            self.search.grab_focus()
            return True
        if ctrl and event.keyval in (Gdk.KEY_1, Gdk.KEY_2, Gdk.KEY_3):
            self.show_page(("explore", "installed", "updates")[event.keyval - Gdk.KEY_1])
            return True
        if ctrl and event.keyval in (Gdk.KEY_w, Gdk.KEY_W):
            self.close()
            return True
        if ctrl and event.keyval in (Gdk.KEY_r, Gdk.KEY_R):
            self.check_updates()
            return True
        if (alt and event.keyval == Gdk.KEY_Left) or (
                event.keyval == Gdk.KEY_Escape and not self.search.get_text()):
            if self.back.get_visible():
                self.go_back()
                return True
        focus = self.get_focus()
        if not ctrl and not alt and not isinstance(focus, Gtk.Entry) and Gdk.keyval_to_unicode(event.keyval) > 32:
            return self.search.handle_event(event)
        return False

    # pages ------------------------------------------------------------------
    def fill(self, box, apps, empty_text, limit=None):
        grid = tile_grid()
        grid.connect("child-activated", lambda _g, tile: self.open_app(tile.comp))
        for comp in apps[:limit]:
            grid.add(MacTile(comp) if isinstance(comp, harbor_mac.MacApp) else AppTile(comp, self.installed))
        if not apps:
            label = Gtk.Label(label=empty_text, xalign=0, wrap=True)
            label.get_style_context().add_class("dim-label")
            box.pack_start(label, False, False, 0)
        box.pack_start(grid, False, False, 0)
        return grid

    def clear(self, box):
        for child in box.get_children():
            box.remove(child)

    def build_explore(self):
        self.clear(self.explore)
        if self.catalogue.error or not self.catalogue.pool:
            self.explore.pack_start(section("The app catalogue isn't on this computer yet"), False, False, 0)
            note = Gtk.Label(label="Harbor downloads the list of apps from the internet the first time. "
                                   "It takes a minute or two.", wrap=True, xalign=0)
            note.get_style_context().add_class("dim-label")
            self.explore.pack_start(note, False, False, 0)
            self.fetch_status = Gtk.Label(xalign=0, wrap=True)
            fetch = Gtk.Button(label="Download the Catalogue", halign=Gtk.Align.START,
                               sensitive=self.packages.available)
            fetch.get_style_context().add_class("suggested-action")
            fetch.connect("clicked", self.on_fetch)
            self.explore.pack_start(fetch, False, False, 0)
            self.explore.pack_start(self.fetch_status, False, False, 0)
            if self.catalogue.error not in (None, "empty"):
                self.fetch_status.set_text(self.catalogue.error)
            self.add_mac_section()     # Mac apps don't need the archive's catalogue
            self.explore.show_all()
            return
        self.explore.pack_start(section("Categories"), False, False, 0)
        cats = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, homogeneous=True,
                           min_children_per_line=2, max_children_per_line=4, row_spacing=8, column_spacing=8)

        def category(name, icon, clicked):
            button = Gtk.Button()
            inner = Gtk.Box(spacing=10)
            inner.pack_start(Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.LARGE_TOOLBAR), False, False, 0)
            inner.pack_start(Gtk.Label(label=name, xalign=0), True, True, 0)
            button.add(inner)
            button.get_style_context().add_class("harbor-category")
            button.connect("clicked", lambda _b: clicked())
            cats.add(button)

        for name, icon, cat_names in CATEGORIES:
            category(name, icon, lambda n=name, c=cat_names: self.show_category(n, c))
        if harbor_mac.catalogue():
            category("Mac Apps", "application-x-executable-symbolic", self.show_mac_apps)
        self.explore.pack_start(cats, False, False, 0)
        picks = self.catalogue.picks()
        if picks:
            self.explore.pack_start(section("Popular open-source apps"), False, False, 0)
            self.fill(self.explore, picks, "")
        self.add_mac_section()
        self.explore.show_all()

    def add_mac_section(self):
        """A few Mac apps on Explore, with a way to all of them."""
        featured = harbor_mac.featured()
        if not featured:
            return
        row = Gtk.Box(spacing=12)
        row.pack_start(section("Mac apps"), True, True, 0)
        every = Gtk.Button(label=f"See All {len(harbor_mac.catalogue())}", valign=Gtk.Align.END)
        every.connect("clicked", lambda _b: self.show_mac_apps())
        row.pack_start(every, False, False, 0)
        self.explore.pack_start(row, False, False, 0)
        self.explore.pack_start(self.mac_note(), False, False, 0)
        self.fill(self.explore, featured, "")

    @staticmethod
    def mac_note():
        note = Gtk.Label(label="Apps made for the Mac that Ferry, freemac's Mac app runner, is known to run. "
                               "Each one is downloaded from its maker.", xalign=0, wrap=True)
        note.get_style_context().add_class("dim-label")
        return note

    def show_mac_apps(self):
        self.show_list("Mac Apps", [], "", mac=harbor_mac.catalogue())

    def on_fetch(self, button):
        button.set_sensitive(False)
        self.fetch_status.set_text("Downloading the catalogue…")
        self.packages.updates(self.fetched, refresh=True)

    def fetched(self, _result, error):
        if error:
            self.build_explore()
            self.fetch_status.set_text(error)
            return
        self.reload_catalogue()

    def reload_catalogue(self):
        self.catalogue = self.get_application().catalogue = Catalogue()
        self.build_explore()
        self.build_installed()

    def build_installed(self):
        self.clear(self.installed_box)
        apps = self.catalogue.by_package(self.installed)
        self.installed_box.pack_start(section(f"Installed apps ({len(apps)})"), False, False, 0)
        self.fill(self.installed_box, apps, "No apps from the catalogue are installed.")
        mac = harbor_mac.installed_apps()
        if mac:
            self.installed_box.pack_start(section(f"Mac apps ({len(mac)})"), False, False, 0)
            self.fill(self.installed_box, mac, "")
        self.installed_box.show_all()

    def show_list(self, title, apps, empty, mac=()):
        """A list of apps; Mac apps (mac) in a section of their own after them."""
        self.clear(self.results)
        self.results.pack_start(section(title), False, False, 0)
        mac = list(mac)
        if apps or not mac:
            self.fill(self.results, apps, empty, limit=300)
        if mac:
            if apps:
                self.results.pack_start(section("Mac apps"), False, False, 0)
            else:
                self.results.pack_start(self.mac_note(), False, False, 0)
            self.fill(self.results, mac, "")
        self.result_apps = list(apps) + mac
        self.results.show_all()
        self.navigate("results")

    def on_search_enter(self, entry):
        """Enter in the search field opens the best match."""
        if entry.get_text().strip() != getattr(self, "searched", None):
            self.on_search(entry)
        if self.page_name() == "results" and self.result_apps:
            self.open_app(self.result_apps[0])

    def show_category(self, name, cats):
        self.show_list(name, self.catalogue.category(cats), "Nothing here yet.", mac=harbor_mac.in_categories(cats))

    def on_search(self, entry):
        text = self.searched = entry.get_text().strip()
        if not text:
            if self.page_name() == "results":
                self.go_back()
            return
        self.show_list(f"Results for “{text}”", self.catalogue.search(text), "No apps match that search.",
                       mac=harbor_mac.search(text))

    def open_app(self, comp):
        self.clear(self.detail_holder)
        page = MacDetails if isinstance(comp, harbor_mac.MacApp) else Details
        self.details = page(self, comp)
        self.detail_holder.pack_start(scrolled(self.details), True, True, 0)
        self.detail_holder.show_all()
        self.navigate("details")

    def page_name(self):
        name = self.stack.get_visible_child_name()
        return self.tabs_stack.get_visible_child_name() if name == "tabs" else name

    def show_page(self, name):
        if name in ("explore", "installed", "updates"):
            self.tabs_stack.set_visible_child_name(name)
            self.stack.set_visible_child_name("tabs")
        else:
            self.stack.set_visible_child_name(name)

    def navigate(self, name):
        current = self.page_name()
        if current != name or name == "details":
            self.history.append(current)
        self.show_page(name)

    def go_back(self):
        self.show_page(self.history.pop() if self.history else "explore")

    def on_page(self, stack, _param):
        name = stack.get_visible_child_name()
        self.back.set_visible(name in ("results", "details"))
        if name == "tabs":
            self.history = []
            self.on_tab(self.tabs_stack, None)

    def on_tab(self, tabs, _param):
        if self.stack.get_visible_child_name() != "tabs":
            # Picking a tab while on a search or an app goes to that tab.
            self.stack.set_visible_child_name("tabs")
            return
        if tabs.get_visible_child_name() == "updates" and not self.updates.loaded:
            self.updates.load(refresh=False)

    def check_updates(self):
        self.show_page("updates")
        self.updates.load(refresh=True)

    def reload_installed(self):
        self.installed = installed_packages()
        self.build_installed()

    def start_mac_job(self, app):
        """Install (or update) a Mac app; None while another one is going."""
        if self.mac_job is not None:
            return None
        self.mac_job = MacJob(app, self.mac_job_done)
        self.mac_job.start()
        self.updates.show_mac(self.updates.mac_updates)   # its Update buttons wait
        return self.mac_job

    def mac_job_done(self, _job, _error):
        self.mac_job = None
        self.reload_installed()
        self.updates.show_mac()
        details = getattr(self, "details", None)
        if isinstance(details, MacDetails):
            details.refresh()      # another app's page: its Install comes back


def menubar():
    return menus.menubar([
        ("_File", [[("Close Window", "win.close", "<Ctrl>w")]]),
        ("_Edit", [[("Find…", "win.find", "<Ctrl>f")]]),
        ("_View", [[("Explore", "win.show-explore", "<Ctrl>1"), ("Installed", "win.show-installed", "<Ctrl>2"),
                    ("Updates", "win.show-updates", "<Ctrl>3")],
                   [("Back", "win.back", "<Alt>Left")]]),
        ("_Apps", [[("Check for Updates", "win.check-updates", "<Ctrl>r")]]),
    ])


class Harbor(Gtk.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.catalogue = None
        self.packages = None
        self.window = None

    def do_startup(self):
        Gtk.Application.do_startup(self)
        style.apply()
        action = Gio.SimpleAction.new("quit", None)
        action.connect("activate", lambda *_: self.quit())
        self.add_action(action)
        self.set_accels_for_action("app.quit", ["<Control>q"])
        self.set_menubar(menubar())

    def do_command_line(self, command_line):
        args = command_line.get_arguments()[1:]
        if self.catalogue is None:
            self.catalogue = Catalogue()
            self.packages = Packages()
        if self.window is None:
            self.window = HarborWindow(self)
        if "--updates" in args:
            self.window.show_page("updates")
        self.window.present()
        return 0


# -- background update check -------------------------------------------------
STAMP = os.path.join(CACHE, "last-check")
DAY = 24 * 3600


def check_loop():
    """Look for updates once a day and say so with a notification: the
    archive's, through PackageKit, and newer official builds of the Mac apps
    in ~/Applications (harbor_mac keeps its own day, and asks GitHub only
    about apps that are installed)."""
    time.sleep(600)   # let the session settle after login
    client = PK.Client() if PK is not None else None
    while True:
        count = 0
        try:
            last = os.path.getmtime(STAMP)
        except OSError:
            last = 0
        if client is not None and time.time() - last >= DAY:
            try:
                client.refresh_cache(False, None, lambda *a: None, None)
                updates = client.get_updates(PK.filter_bitfield_from_string("none"), None,
                                             lambda *a: None, None).get_package_array()
                os.makedirs(CACHE, exist_ok=True)
                with open(STAMP, "w"):
                    pass
                count += len(updates)
            except GLib.Error:
                pass   # offline or busy: try again in an hour
        if time.time() - harbor_mac.last_check() >= DAY:
            try:
                count += len(harbor_mac.check_updates())
            except (OSError, harbor_mac.MacAppError):
                pass
        if count:
            beacon.send(f"{count} update{'s' if count != 1 else ''} available",
                        "Open Harbor to install them.", icon="freemac-harbor", app="Harbor")
        time.sleep(3600)


def main():
    if "--check" in sys.argv[1:]:
        # The daily look runs in freemac-agents, with the session's other
        # background jobs, in one process (agents.py).
        from . import agents
        sys.exit(agents.run())
    if "-h" in sys.argv[1:] or "--help" in sys.argv[1:]:
        print(__doc__.strip())
        return
    sys.exit(Harbor().run(sys.argv))


if __name__ == "__main__":
    main()
