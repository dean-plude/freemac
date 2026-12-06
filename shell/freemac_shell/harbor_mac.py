# SPDX-License-Identifier: GPL-3.0-or-later
"""Mac apps in Harbor: the apps Ferry runs, fetched from their makers.

Harbor's catalogue of Mac apps is mac_catalogue.APPS. Installing one
downloads the newest official Intel or universal build from the maker's own
GitHub releases (or the maker's own site), checks it against the digest
GitHub publishes when there is one, and puts the app in ~/Applications:
a disk image (.dmg) or installer package (.pkg) through Ferry's Installer
(`ferry FILE --install --applications DIR`), a .zip or .tbz by unpacking it
here and copying the app across with macapps.install. Either way the app
gets its launcher entry and its own icon, as one put there by hand does.
Removing moves the app to the Trash, from where it can be put back.

Network use: GitHub's release API (anonymous, about 60 calls an hour) and
the download itself, only when someone clicks Install or Update, plus one
look a day for newer builds of the Mac apps that are installed. Every
address, redirects included, must be HTTPS on the source's own hosts.
Nothing is sent about the person or the computer.

This module has no windows, so the tests can use it without a display.
Original freemac code.
"""
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import tarfile
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

from gi.repository import Gio, GLib

from . import mac_catalogue, macapps

# GitHub's own hosts: the API, the release download links and where they
# send the file, and the owners' pictures.
GITHUB_HOSTS = ("github.com", "api.github.com", "objects.githubusercontent.com",
                "release-assets.githubusercontent.com", "github-releases.githubusercontent.com",
                "avatars.githubusercontent.com")
API = "https://api.github.com/repos/"
REPO = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
# Ferry runs Intel code only: an asset built for Apple silicon alone is never taken.
ARM_ONLY = re.compile(r"arm64|aarch64|apple.?silicon", re.I)
KINDS = ((".dmg", "image"), (".pkg", "image"), (".mpkg", "image"), (".zip", "zip"),
         (".tbz", "tar"), (".tbz2", "tar"), (".tar.bz2", "tar"), (".tar.gz", "tar"), (".tgz", "tar"),
         (".tar.xz", "tar"))
MAX_DOWNLOAD = 4 * 1024 ** 3        # the biggest app here is about 1.5 GB
MAX_UNPACKED = 16 * 1024 ** 3
MAX_JSON = 8 * 1024 ** 2
MAX_ICON = 2 * 1024 * 1024
USER_AGENT = "freemac-harbor"
DAY = 24 * 3600
FEATURED = ["obsidian", "keepassxc", "handbrake", "calibre", "audacity", "iina"]


class MacAppError(Exception):
    """Something to tell the person, in words they can use."""

    def __init__(self, message, status=None):
        super().__init__(message)
        self.status = status


class Cancelled(MacAppError):
    def __init__(self):
        super().__init__("The download was cancelled. Nothing was installed.")


# -- the catalogue ------------------------------------------------------------
class MacApp:
    """One catalogue entry. Harbor's pages ask it what AppStream components
    tell them for Linux apps."""

    def __init__(self, entry):
        self.id = entry["id"]
        self.name = entry["name"]
        self.bundle = entry["bundle"]
        self.summary = entry.get("summary") or ""
        self.description = entry.get("description") or ""
        self.categories = list(entry.get("categories") or [])
        self.homepage = entry.get("homepage") or ""
        self.licence = entry.get("licence")
        self.source = dict(entry["source"])
        self.bundle_match = entry.get("bundle_match")
        self.version_key = entry.get("version_key") or "CFBundleShortVersionString"
        self.icon = entry.get("icon")

    def __repr__(self):
        return f"<MacApp {self.id}>"

    @property
    def repo(self):
        return self.source.get("github")

    @property
    def maker(self):
        """Where the download comes from, for the app's page."""
        if self.repo:
            return "GitHub: " + self.repo
        return urllib.parse.urlsplit(self.source.get("url", "")).hostname or ""

    def hosts(self):
        if self.repo:
            return GITHUB_HOSTS
        return tuple(h.lower() for h in self.source.get("hosts") or ())

    def text(self):
        return " ".join([self.name, self.summary, self.description, self.bundle]).lower()


def valid(entry):
    src = entry.get("source") or {}
    if src.get("github"):
        if not REPO.match(src["github"]) or not src.get("asset"):
            return False
    elif not (src.get("url") and src.get("hosts") and allowed(src["url"], src["hosts"])):
        return False
    return bool(entry.get("id") and entry.get("name") and str(entry.get("bundle", "")).endswith(".app"))


_CATALOGUE = None


def catalogue():
    """Every Mac app Harbor offers, by name."""
    global _CATALOGUE
    if _CATALOGUE is None:
        _CATALOGUE = sorted((MacApp(e) for e in mac_catalogue.APPS if valid(e)), key=lambda a: a.name.lower())
    return _CATALOGUE


def by_id(ident):
    return next((a for a in catalogue() if a.id == ident), None)


def search(text, apps=None):
    """Apps whose name, summary or description has every word; names first."""
    words = text.lower().split()
    if not words:
        return []
    found = [a for a in (apps or catalogue()) if all(w in a.text() for w in words)]
    return sorted(found, key=lambda a: (not all(w in a.name.lower() for w in words), a.name.lower()))


def in_categories(cats, apps=None):
    wanted = set(cats)
    return [a for a in (apps or catalogue()) if wanted & set(a.categories)]


def featured():
    return [a for a in (by_id(i) for i in FEATURED) if a]


# -- places (looked up each time, so a changed HOME is followed) ---------------
def applications():
    return macapps.places(False)[0]


def cache_dir():
    base = os.environ.get("XDG_CACHE_HOME") or os.path.join(os.path.expanduser("~"), ".cache")
    return os.path.join(base, "freemac", "harbor")


def state_path():
    """What Harbor installed: which release, under which folder name."""
    base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return os.path.join(base, "freemac", "harbor-mac-apps.json")


def updates_path():
    return os.path.join(cache_dir(), "mac-updates.json")


def _read_json(path):
    try:
        with open(path) as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w") as f:
        json.dump(data, f, indent=1, sort_keys=True)
    os.replace(path + ".tmp", path)


def load_state():
    return _read_json(state_path())


def _record(app, values):
    state = load_state()
    if values is None:
        state.pop(app.id, None)
    else:
        state[app.id] = values
    _write_json(state_path(), state)


# -- versions ----------------------------------------------------------------
def version_tuple(text):
    """(1, 8, 10) from "v1.8.10", "release-184", "app-v0.8.2" or "4.5.1-stable":
    the first run of dotted numbers, without trailing zeros."""
    found = re.search(r"\d+(?:\.\d+)*", str(text or ""))
    if not found:
        return ()
    parts = [int(p) for p in found.group(0).split(".")]
    while len(parts) > 1 and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def newer(candidate, current):
    """True when candidate is a later version than current."""
    a, b = version_tuple(candidate), version_tuple(current)
    return bool(a and b) and a > b


def display_version(text):
    found = re.search(r"\d+(?:\.\d+)*", str(text or ""))
    return found.group(0) if found else str(text or "")


# -- installed ---------------------------------------------------------------
def installed_path(app):
    """The app in ~/Applications, or None."""
    folder = applications()
    names = []
    record = load_state().get(app.id)
    if isinstance(record, dict) and isinstance(record.get("bundle"), str):
        names.append(os.path.basename(record["bundle"]))
    names.append(app.bundle)
    for name in names:
        path = os.path.join(folder, name)
        if macapps.is_bundle(path):
            return path
    if app.bundle_match:
        try:
            listing = sorted(os.listdir(folder))
        except OSError:
            listing = []
        for name in listing:
            if re.match(app.bundle_match, name) and macapps.is_bundle(os.path.join(folder, name)):
                return os.path.join(folder, name)
    return None


def installed_version(app, path=None):
    path = path or installed_path(app)
    if not path:
        return None
    value = macapps.info(path).get(app.version_key)
    if not isinstance(value, str):
        value = macapps.info(path).get("CFBundleShortVersionString")
    return value if isinstance(value, str) else None


def current_version(app, path=None):
    """What to compare a release with: the release Harbor installed while the
    app is still the one it put there, or else the app's own version. (An app
    that updates itself changes its Info.plist, and then that counts.)"""
    path = path or installed_path(app)
    if not path:
        return None
    plist_version = installed_version(app, path)
    record = load_state().get(app.id)
    if (isinstance(record, dict) and record.get("tag") and record.get("plist_version") == plist_version
            and os.path.basename(path) == record.get("bundle")):
        return record["tag"]
    return plist_version


def ferry_available():
    return shutil.which("ferry") is not None


# -- the network -------------------------------------------------------------
def allowed(url, hosts):
    """True for an https address on one of hosts (or a subdomain of one)."""
    try:
        parts = urllib.parse.urlsplit(url)
        port = parts.port
    except ValueError:
        return False
    host = (parts.hostname or "").lower().rstrip(".")
    if parts.scheme != "https" or not host or parts.username or parts.password or port not in (None, 443):
        return False
    return any(host == h or host.endswith("." + h) for h in hosts)


class _StayOnHosts(urllib.request.HTTPRedirectHandler):
    """Follows a redirect only to the source's own hosts, over HTTPS."""

    def __init__(self, hosts):
        super().__init__()
        self.hosts = hosts

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not allowed(newurl, self.hosts):
            host = urllib.parse.urlsplit(newurl).hostname or newurl[:60]
            raise MacAppError(f"The download was sent on to {host}, which isn't the app maker's own site, "
                              "so it was stopped. Nothing was installed.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _http_message(err):
    if err.code == 403 and err.headers.get("X-RateLimit-Remaining") == "0":
        return "GitHub is limiting how often apps can be looked up from here. Try again in an hour."
    if err.code == 404:
        return "The maker's download page wasn't found."
    return f"The maker's server answered with an error ({err.code}). Try again later."


def open_url(url, hosts, accept="*/*", timeout=30, method="GET"):
    if not allowed(url, hosts):
        raise MacAppError("That download address isn't on the app maker's own site, so Harbor won't use it.")
    request = urllib.request.Request(url, method=method, headers={"User-Agent": USER_AGENT, "Accept": accept})
    if urllib.parse.urlsplit(url).hostname == "api.github.com":
        request.add_header("X-GitHub-Api-Version", "2022-11-28")
    try:
        response = urllib.request.build_opener(_StayOnHosts(hosts)).open(request, timeout=timeout)
    except urllib.error.HTTPError as err:
        raise MacAppError(_http_message(err), err.code) from None
    except (urllib.error.URLError, OSError) as err:
        raise MacAppError("Couldn't reach the app maker's site. Check the internet connection and try again.") from err
    if not allowed(response.geturl(), hosts):
        response.close()
        raise MacAppError("The download ended up somewhere other than the app maker's site, so it was stopped.")
    return response


def fetch_json(url, hosts=GITHUB_HOSTS):
    with open_url(url, hosts, accept="application/vnd.github+json") as response:
        data = response.read(MAX_JSON + 1)
    if len(data) > MAX_JSON:
        raise MacAppError("The maker's release list was too big to read.")
    try:
        return json.loads(data.decode("utf-8"))
    except ValueError:
        raise MacAppError("The maker's release list couldn't be read.") from None


class Release:
    """One download: the release's version (its tag) and the file."""

    def __init__(self, version, url, name, size=0, digest=None, tag=None):
        self.version, self.url, self.name = version, url, name
        self.size, self.digest, self.tag = size, digest, tag

    def __repr__(self):
        return f"<Release {self.version} {self.name}>"


def kind_of(name):
    lowered = name.lower()
    return next((kind for ending, kind in KINDS if lowered.endswith(ending)), None)


def _from_release(release, asset_pattern):
    if not isinstance(release, dict):
        return None
    for asset in release.get("assets") or []:
        if not isinstance(asset, dict):
            continue
        name = asset.get("name") or ""
        if not re.search(asset_pattern, name) or ARM_ONLY.search(name) or not kind_of(name):
            continue
        url = asset.get("browser_download_url") or ""
        if not allowed(url, GITHUB_HOSTS):
            continue
        digest = asset.get("digest")
        digest = digest[7:].lower() if isinstance(digest, str) and digest.startswith("sha256:") else None
        if digest and not re.fullmatch(r"[0-9a-f]{64}", digest):
            digest = None
        tag = release.get("tag_name") or ""
        size = asset.get("size") if isinstance(asset.get("size"), int) else 0
        return Release(tag, url, name, size, digest, tag)
    return None


def resolve(app, fetch=fetch_json):
    """The newest official download of app that Ferry can run."""
    src = app.source
    if app.repo:
        tag_pattern = src.get("tag")
        if not tag_pattern:
            try:
                found = _from_release(fetch(API + app.repo + "/releases/latest"), src["asset"])
            except MacAppError as err:
                if err.status != 404:     # 404: the maker has only pre-releases
                    raise
                found = None
            if found:
                return found
        # The newest release may have no Intel build (or be another product's,
        # as with NetNewsWire's iPhone releases): look through the recent ones.
        releases = fetch(API + app.repo + "/releases?per_page=30")
        for release in releases if isinstance(releases, list) else []:
            if not isinstance(release, dict) or release.get("draft") or release.get("prerelease"):
                continue
            if tag_pattern and not re.search(tag_pattern, release.get("tag_name") or ""):
                continue
            found = _from_release(release, src["asset"])
            if found:
                return found
        raise MacAppError(f"{app.name}'s maker hasn't published an Intel Mac download in a recent release.")
    # A fixed "latest" address on the maker's own site: where it leads names the file.
    with open_url(src["url"], app.hosts(), method="HEAD") as response:
        final = response.geturl()
        size = int(response.headers.get("Content-Length") or 0)
    name = urllib.parse.unquote(os.path.basename(urllib.parse.urlsplit(final).path))
    if not kind_of(name) or ARM_ONLY.search(name):
        raise MacAppError(f"{app.name}'s download isn't a kind of file Harbor can install.")
    version = None
    if src.get("version"):
        found = re.search(src["version"], name)
        version = found.group(1) if found else None
    return Release(version, final, name, size)


# -- downloading ---------------------------------------------------------------
def download(release, hosts, progress=None, cancel=None, folder=None):
    """Fetch release into Harbor's cache and check it; returns the file's path.
    progress(done, total) is called as it comes; cancel is a threading.Event."""
    folder = folder or os.path.join(cache_dir(), "downloads")
    os.makedirs(folder, exist_ok=True)
    safe = re.sub(r"[^A-Za-z0-9._-]", "_", release.name).lstrip(".")[-120:] or "download"
    path = os.path.join(folder, safe)
    part = path + ".part"
    digest = hashlib.sha256()
    done = 0
    try:
        with open_url(release.url, hosts, timeout=60) as response:
            total = int(response.headers.get("Content-Length") or 0) or release.size or 0
            if total > MAX_DOWNLOAD:
                raise MacAppError("This download is too big to install from Harbor.")
            with open(part, "wb") as out:
                while True:
                    if cancel is not None and cancel.is_set():
                        raise Cancelled()
                    try:
                        chunk = response.read(256 * 1024)
                    except OSError:
                        raise MacAppError("The download stopped part way. Check the internet connection "
                                          "and try again.") from None
                    if not chunk:
                        break
                    done += len(chunk)
                    if done > MAX_DOWNLOAD:
                        raise MacAppError("This download is too big to install from Harbor.")
                    digest.update(chunk)
                    out.write(chunk)
                    if progress:
                        progress(done, total)
        if release.size and done != release.size:
            raise MacAppError("The download stopped part way. Try again.")
        if release.digest and digest.hexdigest() != release.digest:
            raise MacAppError("The download doesn't match the one its maker published, so it was deleted "
                              "and nothing was installed. Try again later.")
    except BaseException:
        if os.path.exists(part):
            os.remove(part)
        raise
    os.replace(part, path)
    return path


# -- unpacking ---------------------------------------------------------------
def _inside(root, path):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def _make_folder(root, path):
    """os.makedirs, but never through a link that leads out of root."""
    existing = path
    while not os.path.lexists(existing):
        existing = os.path.dirname(existing)
    if not _inside(root, os.path.realpath(existing)):
        raise MacAppError("The download has a folder that leads outside it, so it wasn't installed.")
    os.makedirs(path, exist_ok=True)
    if not _inside(root, os.path.realpath(path)):
        raise MacAppError("The download has a folder that leads outside it, so it wasn't installed.")


def extract_zip(path, dest):
    """Unpack a .zip as a Mac's Archive Utility would: symbolic links stay
    links (app bundles' frameworks are full of them) and programs stay
    executable. Nothing may land outside dest, by a path or by a link."""
    root = os.path.realpath(dest)
    try:
        with zipfile.ZipFile(path) as archive:
            members = archive.infolist()
            if sum(m.file_size for m in members) > MAX_UNPACKED:
                raise MacAppError("The download unpacks to more than Harbor will write.")
            for member in members:
                parts = [p for p in member.filename.split("/") if p not in ("", ".")]
                if not parts or parts[0] == "__MACOSX":   # the Mac's resource-fork copies
                    continue
                if ".." in parts or member.filename.startswith("/"):
                    raise MacAppError("The download has a file that would land outside its folder, "
                                      "so it wasn't installed.")
                target = os.path.join(root, *parts)
                mode = member.external_attr >> 16
                if member.is_dir() or stat.S_ISDIR(mode):
                    _make_folder(root, target)
                    continue
                parent = os.path.dirname(target)
                _make_folder(root, parent)
                if os.path.lexists(target):
                    if os.path.isdir(target) and not os.path.islink(target):
                        raise MacAppError("The download has the same name twice, so it wasn't installed.")
                    os.remove(target)
                if stat.S_ISLNK(mode):
                    link = archive.read(member).decode("utf-8", "surrogateescape")
                    leads = os.path.realpath(os.path.join(os.path.realpath(parent), link))
                    if os.path.isabs(link) or not _inside(root, leads):
                        raise MacAppError("The download has a link that leads outside it, so it wasn't installed.")
                    os.symlink(link, target)
                    continue
                with archive.open(member) as source, open(target, "wb") as out:
                    shutil.copyfileobj(source, out, 1024 * 1024)
                os.chmod(target, (mode & 0o777 or 0o644) | 0o600)
    except (zipfile.BadZipFile, zipfile.LargeZipFile, NotImplementedError, EOFError) as err:
        raise MacAppError(f"The download couldn't be unpacked ({err}).") from None


def extract_tar(path, dest):
    """Unpack a .tbz or .tar.gz with Python's "data" rules: no absolute paths,
    no links outside dest, no device files or set-user-ID programs."""
    try:
        with tarfile.open(path) as archive:
            if sum(m.size for m in archive.getmembers()) > MAX_UNPACKED:
                raise MacAppError("The download unpacks to more than Harbor will write.")
            archive.extractall(dest, filter="data")
    except TypeError:
        raise MacAppError("This computer's Python is too old to unpack this download safely.") from None
    except (tarfile.TarError, EOFError) as err:
        raise MacAppError(f"The download couldn't be unpacked ({err}).") from None


def find_bundle(root, preferred, pattern=None, depth=3):
    """The .app in an unpacked download (some put it in a folder of its own,
    as WezTerm does): the one named preferred, or else the only one."""
    found = []
    root = root.rstrip(os.sep)
    for folder, dirs, _files in os.walk(root):
        level = folder[len(root):].count(os.sep)
        for name in sorted(dirs):
            if name == "__MACOSX":
                dirs.remove(name)
            elif name.lower().endswith(".app"):
                dirs.remove(name)    # nothing to look for inside an app
                path = os.path.join(folder, name)
                if not os.path.islink(path) and macapps.is_bundle(path):
                    found.append(path)
        if level >= depth:
            dirs[:] = []
    for path in found:
        if os.path.basename(path) == preferred:
            return path
    if pattern:
        for path in found:
            if re.match(pattern, os.path.basename(path)):
                return path
    return found[0] if len(found) == 1 else None


# -- installing ----------------------------------------------------------------
def install_archive(app, path, kind):
    os.makedirs(cache_dir(), exist_ok=True)
    work = tempfile.mkdtemp(prefix="unpack-", dir=cache_dir())
    try:
        (extract_zip if kind == "zip" else extract_tar)(path, work)
        bundle = find_bundle(work, app.bundle, app.bundle_match)
        if not bundle:
            raise MacAppError("The download has no Mac app in it that Harbor recognises.")
        # Copied into ~/Applications whole before the old copy goes, with its
        # launcher entry and icon (macapps.install).
        return macapps.install(bundle)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def install_image(app, path, progress=None):
    """A .dmg or .pkg goes through Ferry's Installer, without its window."""
    ferry = shutil.which("ferry")
    if not ferry:
        raise MacAppError("Installing Mac apps needs Ferry, which isn't on this computer. "
                          "Dials > Software Update adds it.")
    folder = applications()
    os.makedirs(folder, exist_ok=True)
    child = subprocess.Popen([ferry, path, "--install", "--applications", folder],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                             text=True, errors="replace", cwd=os.path.dirname(path))
    apps, last = [], ""
    for line in child.stdout:
        line = line.strip()
        percent = re.fullmatch(r"(\d{1,3})%", line)
        if percent:
            if progress:
                progress(min(int(percent.group(1)), 100) / 100)
        elif line.startswith("app: "):
            apps.append(os.path.basename(line[5:].strip()))
        elif line:
            last = line
    if child.wait() != 0:
        last = re.sub(r"^(Installer|ferry):\s*", "", last)
        raise MacAppError(last[:300] or "Ferry's Installer couldn't install it.")
    names = sorted(apps, key=lambda n: n != app.bundle)
    for name in names:
        target = os.path.join(folder, name)
        if macapps.is_bundle(target):
            break
    else:
        target = installed_path(app)
    if not target:
        raise MacAppError("The installer finished, but the app isn't in the Applications folder.")
    try:
        macapps.install(target, copy=False)   # the Installer adds this too; this makes sure
    except (OSError, ValueError):
        pass
    return target


def install(app, release, progress=None, cancel=None):
    """Download release and install it. progress(fraction) gets 0 to 1, or None
    while the step can't say how far it is. Returns the app's path."""
    def downloaded(done, total):
        if progress:
            progress(0.85 * done / total if total else None)

    kind = kind_of(release.name)
    if kind is None:
        raise MacAppError("The maker's download isn't a kind of file Harbor can install.")
    path = download(release, app.hosts(), downloaded, cancel)
    try:
        if cancel is not None and cancel.is_set():
            raise Cancelled()
        if progress:
            progress(None)
        if kind == "image":
            target = install_image(app, path, lambda f: progress and progress(0.85 + 0.15 * f))
        else:
            target = install_archive(app, path, kind)
    finally:
        if os.path.exists(path):
            os.remove(path)
    _record(app, {"bundle": os.path.basename(target), "tag": release.tag or release.version,
                  "plist_version": installed_version(app, target), "installed": int(time.time())})
    _forget_update(app)
    return target


def remove(app):
    """Move the app to the Trash (it can be put back from there) and take it
    out of the app grid."""
    path = installed_path(app)
    if not path:
        return
    item = macapps.item_name(path)
    try:
        Gio.File.new_for_path(path).trash(None)     # what `gio trash` does
    except GLib.Error as err:
        raise MacAppError(f"{app.name} couldn't be moved to the Trash ({err.message}).") from None
    data = macapps.unlist(path, item=item)
    macapps.refresh(data)
    _record(app, None)
    _forget_update(app)


def open_app(path):
    """Start an installed app as its launcher entry does, without waiting."""
    if shutil.which("freemac-mac-app"):
        subprocess.Popen(["freemac-mac-app", "open", path], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return
    threading.Thread(target=macapps.open_app, args=(path,), daemon=True).start()


# -- icons before installing ---------------------------------------------------
def icon_url(app):
    if app.repo:
        return f"https://github.com/{app.repo.split('/')[0]}.png?size=128"
    if app.icon and allowed(app.icon, app.hosts()):
        return app.icon
    return None


def icon_cache_path(app):
    if not icon_url(app):
        return None
    key = app.repo.split("/")[0] if app.repo else app.id
    return os.path.join(cache_dir(), "mac-icons", re.sub(r"[^A-Za-z0-9._-]", "_", key) + ".png")


def fetch_icon(app):
    """The maker's picture, kept in Harbor's cache; its path, or None."""
    url, path = icon_url(app), icon_cache_path(app)
    if not url:
        return None
    if os.path.isfile(path):
        return path
    try:
        with open_url(url, app.hosts(), accept="image/*", timeout=20) as response:
            data = response.read(MAX_ICON + 1)
    except MacAppError:
        return None
    if not data or len(data) > MAX_ICON:
        return None
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "wb") as f:
        f.write(data)
    os.replace(path + ".tmp", path)
    return path


# -- updates -----------------------------------------------------------------
def installed_apps():
    return [a for a in catalogue() if installed_path(a)]


def _forget_update(app):
    data = _read_json(updates_path())
    if app.id in (data.get("apps") or {}):
        del data["apps"][app.id]
        _write_json(updates_path(), data)


def pending_updates():
    """[(app, newer version)] from the last look, for apps still older than it."""
    data = _read_json(updates_path())
    out = []
    for ident, found in sorted((data.get("apps") or {}).items()):
        app = by_id(ident)
        if not app or not isinstance(found, dict):
            continue
        current = current_version(app)
        if current and newer(found.get("version"), current):
            out.append((app, found["version"]))
    return out


def last_check():
    value = _read_json(updates_path()).get("checked")
    return value if isinstance(value, (int, float)) else 0


def check_updates(force=False, fetch=fetch_json):
    """Ask the makers for newer builds of the installed Mac apps, at most once
    a day unless forced (the person clicked Check Now). Returns pending_updates()."""
    if not force and time.time() - last_check() < DAY:
        return pending_updates()
    found, apps, answered = {}, installed_apps(), False
    for app in apps:
        try:
            release = resolve(app, fetch)
        except MacAppError as err:
            if err.status == 403:
                break          # rate limited: what was found so far is kept
            answered = answered or err.status is not None
            continue
        answered = True
        current = current_version(app)
        if release.version and current and newer(release.version, current):
            found[app.id] = {"version": release.version, "from": current}
    if apps and not answered:
        return pending_updates()     # offline: the daily look tries again in an hour
    _write_json(updates_path(), {"checked": int(time.time()), "apps": found})
    return pending_updates()
