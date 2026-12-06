# SPDX-License-Identifier: GPL-3.0-or-later
"""Harbor's Mac apps, with made-up releases and a tiny made-up app: nothing
here goes on the network (a call that tries fails the test).

What's checked: the newest Intel build is picked from a release (never one
for Apple silicon alone), versions compare as people expect, downloads stay
on the maker's own hosts, a download that doesn't match its published
digest is deleted, a .zip unpacks with its links and can't write outside
its folder, an installed app is found under a temporary home, the daily
look for updates, Remove, and that the catalogue and pages hold together.

    python3 -m unittest discover -s shell/tests
"""
import hashlib
import io
import json
import os
import plistlib
import stat
import sys
import tempfile
import threading
import types
import unittest
import urllib.request
import zipfile
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

from freemac_shell import harbor_mac, mac_catalogue, macapps  # noqa: E402

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data")
THING = {"id": "thing", "name": "Thing", "bundle": "Thing.app", "summary": "Does things",
         "description": "A made-up app for the tests.", "categories": ["Utility"],
         "homepage": "https://example.org/thing", "licence": "MIT",
         "source": {"github": "maker/thing", "asset": r"^Thing-[\d.]+-mac.*\.zip$"}}


def release_json():
    with open(os.path.join(DATA, "harbor-release.json")) as f:
        return json.load(f)


def no_network(*args, **kwargs):
    raise AssertionError("a test tried to use the network")


class FakeResponse(io.BytesIO):
    """What open_url hands back, from bytes."""

    def __init__(self, data, url="https://github.com/maker/thing/x.zip"):
        super().__init__(data)
        self.headers = {"Content-Length": str(len(data))}
        self.url = url

    def geturl(self):
        return self.url


class Home(unittest.TestCase):
    """A temporary home: ~/Applications, Harbor's cache and its records."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        self.apps = os.path.join(self.root, "Applications")
        self.data = os.path.join(self.root, "data")
        env = {"HOME": self.root, "XDG_CACHE_HOME": os.path.join(self.root, "cache"),
               "XDG_DATA_HOME": os.path.join(self.root, "share")}
        for patcher in (mock.patch.dict(os.environ, env),
                        mock.patch.object(macapps, "places", lambda _s: (self.apps, self.data)),
                        mock.patch.object(macapps, "refresh"),
                        mock.patch.object(harbor_mac, "open_url", no_network),
                        mock.patch.object(harbor_mac, "fetch_json", no_network),
                        mock.patch.object(harbor_mac, "_CATALOGUE", [harbor_mac.MacApp(THING)])):
            patcher.start()
            self.addCleanup(patcher.stop)
        self.app = harbor_mac.by_id("thing")

    def bundle(self, folder, version="2.1.0", name="Thing.app", extra=None):
        contents = os.path.join(folder, name, "Contents")
        os.makedirs(os.path.join(contents, "MacOS"), exist_ok=True)
        info = {"CFBundleName": "Thing", "CFBundleIdentifier": "org.example.thing",
                "CFBundleExecutable": "Thing", "CFBundleShortVersionString": version}
        info.update(extra or {})
        with open(os.path.join(contents, "Info.plist"), "wb") as f:
            plistlib.dump(info, f)
        return os.path.join(folder, name)

    def zip_of_app(self, version="2.1.0", link=None):
        """A .zip as a Mac makes one: Thing.app with an executable and a
        framework's Current link, plus Archive Utility's __MACOSX folder."""
        path = os.path.join(self.root, "Thing.zip")
        info = plistlib.dumps({"CFBundleName": "Thing", "CFBundleIdentifier": "org.example.thing",
                               "CFBundleExecutable": "Thing", "CFBundleShortVersionString": version})
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("Thing.app/Contents/Info.plist", info)
            program = zipfile.ZipInfo("Thing.app/Contents/MacOS/Thing")
            program.external_attr = (stat.S_IFREG | 0o755) << 16
            z.writestr(program, b"\xcf\xfa\xed\xfe")
            z.writestr("Thing.app/Contents/Frameworks/Lib.framework/Versions/A/Lib", b"lib")
            current = zipfile.ZipInfo("Thing.app/Contents/Frameworks/Lib.framework/Versions/Current")
            current.external_attr = (stat.S_IFLNK | 0o755) << 16
            z.writestr(current, link or "A")
            z.writestr("__MACOSX/Thing.app/._Info.plist", b"fork")
        return path


class Versions(unittest.TestCase):
    def test_compare(self):
        self.assertEqual(harbor_mac.version_tuple("v1.8.10"), (1, 8, 10))
        self.assertEqual(harbor_mac.version_tuple("release-184"), (184,))
        self.assertEqual(harbor_mac.version_tuple("2.0.0"), harbor_mac.version_tuple("v2"))
        self.assertTrue(harbor_mac.newer("v1.10.0", "1.9.3"))
        self.assertTrue(harbor_mac.newer("app-v0.8.2", "0.8.1"))
        self.assertFalse(harbor_mac.newer("v2.0", "2.0.0"))
        self.assertFalse(harbor_mac.newer("1.2", "1.10"))
        self.assertFalse(harbor_mac.newer("nightly", "1.0"))
        self.assertEqual(harbor_mac.display_version("v31.0.2"), "31.0.2")


class Hosts(unittest.TestCase):
    def test_allowed(self):
        hosts = harbor_mac.GITHUB_HOSTS
        self.assertTrue(harbor_mac.allowed("https://github.com/maker/thing/releases/download/v1/T.zip", hosts))
        self.assertTrue(harbor_mac.allowed("https://release-assets.githubusercontent.com/x", hosts))
        for url in ("http://github.com/maker/thing.zip",            # not HTTPS
                    "https://github.com.example.net/thing.zip",     # only looks like it
                    "https://evilgithub.com/thing.zip",
                    "https://user@github.com/thing.zip",
                    "https://github.com:8443/thing.zip",
                    "ftp://github.com/thing.zip",
                    "https://example.org/thing.zip"):
            self.assertFalse(harbor_mac.allowed(url, hosts), url)

    def test_redirect_elsewhere_refused(self):
        guard = harbor_mac._StayOnHosts(harbor_mac.GITHUB_HOSTS)
        request = urllib.request.Request("https://github.com/maker/thing/releases/download/v1/T.zip")
        for target in ("https://mirror.example.net/T.zip", "http://objects.githubusercontent.com/T.zip"):
            with self.assertRaises(harbor_mac.MacAppError):
                guard.redirect_request(request, None, 302, "Found", {}, target)
        onward = guard.redirect_request(request, None, 302, "Found", {},
                                        "https://objects.githubusercontent.com/T.zip")
        self.assertEqual(onward.full_url, "https://objects.githubusercontent.com/T.zip")

    def test_open_url_refuses_before_connecting(self):
        with mock.patch.object(urllib.request, "build_opener", no_network):
            with self.assertRaises(harbor_mac.MacAppError):
                harbor_mac.open_url("http://github.com/x.zip", harbor_mac.GITHUB_HOSTS)


class Releases(Home):
    def test_intel_build_picked(self):
        asked = []

        def fetch(url):
            asked.append(url)
            return release_json()
        found = harbor_mac.resolve(self.app, fetch)
        self.assertEqual(asked, ["https://api.github.com/repos/maker/thing/releases/latest"])
        self.assertEqual(found.name, "Thing-2.1.0-mac.zip")       # not the arm64 one
        self.assertEqual((found.version, found.size), ("v2.1.0", 20))
        self.assertEqual(found.digest, "abcdefabcdef" + "0" * 52)
        self.assertEqual(harbor_mac.kind_of(found.name), "zip")

    def test_older_release_when_newest_has_no_intel_build(self):
        latest = release_json()
        latest["tag_name"] = "v3.0.0"
        latest["assets"] = [a for a in latest["assets"] if "arm64" in a["name"]]
        older = release_json()
        beta = dict(release_json(), tag_name="v4.0.0-beta", prerelease=True)

        def fetch(url):
            return latest if url.endswith("/latest") else [beta, latest, older]
        self.assertEqual(harbor_mac.resolve(self.app, fetch).version, "v2.1.0")

    def test_no_releases_at_all(self):
        def fetch(url):
            if url.endswith("/latest"):
                raise harbor_mac.MacAppError("not found", 404)
            return []
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.resolve(self.app, fetch)

    def test_tag_filter(self):
        self.app.source["tag"] = r"^mac-"
        ios = dict(release_json(), tag_name="ios-7.0")
        mac = dict(release_json(), tag_name="mac-6.2")

        def fetch(url):
            self.assertFalse(url.endswith("/latest"))
            return [ios, mac]
        self.assertEqual(harbor_mac.resolve(self.app, fetch).version, "mac-6.2")

    def test_download_elsewhere_skipped(self):
        data = release_json()
        for asset in data["assets"]:
            asset["browser_download_url"] = asset["browser_download_url"].replace("github.com", "example.net")
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.resolve(self.app, lambda url: data if url.endswith("/latest") else [data])


class Downloads(Home):
    def release(self, data, digest):
        return harbor_mac.Release("v2.1.0", "https://github.com/maker/thing/releases/download/v2.1.0/T.zip",
                                  "Thing-2.1.0-mac.zip", len(data), digest, "v2.1.0")

    def folder(self):
        return os.path.join(harbor_mac.cache_dir(), "downloads")

    def test_digest_matches(self):
        data = b"a made-up download"
        seen = []
        with mock.patch.object(harbor_mac, "open_url", lambda *a, **k: FakeResponse(data)):
            path = harbor_mac.download(self.release(data, hashlib.sha256(data).hexdigest()),
                                       harbor_mac.GITHUB_HOSTS, lambda done, total: seen.append((done, total)))
        with open(path, "rb") as f:
            self.assertEqual(f.read(), data)
        self.assertEqual(seen[-1], (len(data), len(data)))

    def test_digest_mismatch_deletes(self):
        data = b"a made-up download"
        with mock.patch.object(harbor_mac, "open_url", lambda *a, **k: FakeResponse(data)):
            with self.assertRaises(harbor_mac.MacAppError) as caught:
                harbor_mac.download(self.release(data, hashlib.sha256(b"something else").hexdigest()),
                                    harbor_mac.GITHUB_HOSTS)
        self.assertIn("doesn't match", str(caught.exception))
        self.assertEqual(os.listdir(self.folder()), [])

    def test_cancel_deletes(self):
        cancel = threading.Event()
        cancel.set()
        with mock.patch.object(harbor_mac, "open_url", lambda *a, **k: FakeResponse(b"data")):
            with self.assertRaises(harbor_mac.Cancelled):
                harbor_mac.download(self.release(b"data", None), harbor_mac.GITHUB_HOSTS, cancel=cancel)
        self.assertEqual(os.listdir(self.folder()), [])

    def test_install_from_zip(self):
        with open(self.zip_of_app("2.1.0"), "rb") as f:
            data = f.read()
        release = self.release(data, hashlib.sha256(data).hexdigest())
        with mock.patch.object(harbor_mac, "open_url", lambda *a, **k: FakeResponse(data)):
            target = harbor_mac.install(self.app, release)
        self.assertEqual(target, os.path.join(self.apps, "Thing.app"))
        self.assertEqual(harbor_mac.installed_path(self.app), target)
        self.assertEqual(harbor_mac.current_version(self.app), "v2.1.0")
        self.assertEqual(os.listdir(self.folder()), [])                  # the download is gone
        self.assertEqual([n for n in os.listdir(harbor_mac.cache_dir()) if n.startswith("unpack-")], [])
        self.assertTrue(os.listdir(os.path.join(self.data, "applications")))   # in the app grid


class Unpacking(Home):
    def test_zip_keeps_links_and_programs(self):
        dest = os.path.join(self.root, "out")
        os.makedirs(dest)
        harbor_mac.extract_zip(self.zip_of_app(), dest)
        app = os.path.join(dest, "Thing.app")
        current = os.path.join(app, "Contents", "Frameworks", "Lib.framework", "Versions", "Current")
        self.assertEqual(os.readlink(current), "A")
        self.assertTrue(os.access(os.path.join(app, "Contents", "MacOS", "Thing"), os.X_OK))
        self.assertFalse(os.path.exists(os.path.join(dest, "__MACOSX")))
        self.assertEqual(harbor_mac.find_bundle(dest, "Thing.app"), app)

    def test_zip_link_outside_refused(self):
        dest = os.path.join(self.root, "out")
        os.makedirs(dest)
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.extract_zip(self.zip_of_app(link="../../../../../../.."), dest)
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.extract_zip(self.zip_of_app(link="/etc"), os.path.join(self.root, "out2"))

    def test_zip_path_outside_refused(self):
        path = os.path.join(self.root, "bad.zip")
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("Thing.app/../../escaped", b"no")
        dest = os.path.join(self.root, "out")
        os.makedirs(dest)
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.extract_zip(path, dest)
        self.assertFalse(os.path.exists(os.path.join(self.root, "escaped")))

    def test_zip_through_its_own_link_refused(self):
        # a link to outside, then a file written "inside" that link
        path = os.path.join(self.root, "bad.zip")
        outside = os.path.join(self.root, "outside")
        os.makedirs(outside)
        with zipfile.ZipFile(path, "w") as z:
            link = zipfile.ZipInfo("Thing.app/way")
            link.external_attr = (stat.S_IFLNK | 0o755) << 16
            z.writestr(link, "../../outside")
            z.writestr("Thing.app/way/planted", b"no")
        dest = os.path.join(self.root, "out")
        os.makedirs(dest)
        with self.assertRaises(harbor_mac.MacAppError):
            harbor_mac.extract_zip(path, dest)
        self.assertEqual(os.listdir(outside), [])


class Installed(Home):
    def test_found_and_version(self):
        self.assertIsNone(harbor_mac.installed_path(self.app))
        path = self.bundle(self.apps, "1.4.2")
        self.assertEqual(harbor_mac.installed_path(self.app), path)
        self.assertEqual(harbor_mac.installed_version(self.app), "1.4.2")
        self.assertEqual(harbor_mac.current_version(self.app), "1.4.2")

    def test_other_bundle_name(self):
        self.app.bundle_match = r"^Thing( Studio)? \d+\.app$"
        path = self.bundle(self.apps, "4.0", name="Thing Studio 4.app")
        self.assertEqual(harbor_mac.installed_path(self.app), path)

    def test_version_key(self):
        self.app.version_key = "CFBundleVersion"
        self.bundle(self.apps, "9.1", extra={"CFBundleVersion": "180"})
        self.assertEqual(harbor_mac.installed_version(self.app), "180")

    def test_recorded_tag_until_the_app_changes(self):
        path = self.bundle(self.apps, "9.1")
        harbor_mac._record(self.app, {"bundle": "Thing.app", "tag": "release-185", "plist_version": "9.1"})
        self.assertEqual(harbor_mac.current_version(self.app), "release-185")
        self.bundle(self.apps, "9.2")       # it updated itself
        self.assertEqual(harbor_mac.current_version(self.app, path), "9.2")


class Updates(Home):
    def test_daily_check(self):
        self.bundle(self.apps, "2.0.3")
        calls = []

        def fetch(url):
            calls.append(url)
            return release_json()
        found = harbor_mac.check_updates(fetch=fetch)
        self.assertEqual([(a.id, v) for a, v in found], [("thing", "v2.1.0")])
        harbor_mac.check_updates(fetch=fetch)                  # not again the same day
        self.assertEqual(len(calls), 1)
        harbor_mac.check_updates(force=True, fetch=fetch)      # unless asked
        self.assertEqual(len(calls), 2)

    def test_up_to_date(self):
        self.bundle(self.apps, "2.1")
        self.assertEqual(harbor_mac.check_updates(fetch=lambda url: release_json()), [])

    def test_only_installed_apps(self):
        self.assertEqual(harbor_mac.check_updates(fetch=no_network), [])

    def test_offline_tries_again(self):
        self.bundle(self.apps, "2.0")

        def offline(url):
            raise harbor_mac.MacAppError("Couldn't reach the app maker's site.")
        harbor_mac.check_updates(fetch=offline)
        self.assertEqual(harbor_mac.last_check(), 0)

    def test_update_gone_once_installed(self):
        self.bundle(self.apps, "2.0")
        harbor_mac.check_updates(fetch=lambda url: release_json())
        self.bundle(self.apps, "2.1.0")
        self.assertEqual(harbor_mac.pending_updates(), [])


class Remove(Home):
    def test_to_the_trash(self):
        source = self.bundle(os.path.join(self.root, "new"), "2.1.0")
        path = macapps.install(source)
        listed = os.path.join(self.data, "applications")
        self.assertTrue(os.listdir(listed))
        harbor_mac._record(self.app, {"bundle": "Thing.app", "tag": "v2.1.0", "plist_version": "2.1.0"})
        trash = os.path.join(self.root, "Trash")
        os.makedirs(trash)

        def to_trash(where):
            return types.SimpleNamespace(trash=lambda _c: os.rename(where, os.path.join(trash, "Thing.app")))
        gio = mock.MagicMock()
        gio.File.new_for_path.side_effect = to_trash
        with mock.patch.object(harbor_mac, "Gio", gio):
            harbor_mac.remove(self.app)
        gio.File.new_for_path.assert_called_once_with(path)
        self.assertFalse(os.path.exists(path))
        self.assertTrue(os.path.isdir(os.path.join(trash, "Thing.app")))
        self.assertEqual(os.listdir(listed), [])
        self.assertNotIn("thing", harbor_mac.load_state())
        self.assertIsNone(harbor_mac.installed_path(self.app))


class Catalogue(unittest.TestCase):
    def test_entries(self):
        from freemac_shell import harbor
        known = {c for _name, _icon, cats in harbor.CATEGORIES for c in cats}
        ids = [e["id"] for e in mac_catalogue.APPS]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(len(harbor_mac.catalogue()), len(mac_catalogue.APPS))   # all valid
        for app in harbor_mac.catalogue():
            self.assertTrue(set(app.categories) & known, app.id)
            self.assertTrue(app.summary and app.description and app.homepage.startswith("https://"), app.id)
            self.assertTrue(app.bundle.endswith(".app"), app.id)
            for key in ("asset", "tag"):
                if app.source.get(key):
                    harbor_mac.re.compile(app.source[key])
            if app.bundle_match:
                self.assertTrue(harbor_mac.re.match(app.bundle_match, app.bundle), app.id)
            self.assertFalse(harbor_mac.ARM_ONLY.search(app.source.get("asset", "")), app.id)
        self.assertEqual(len(harbor_mac.featured()), len(harbor_mac.FEATURED))

    def test_search(self):
        names = [a.name for a in harbor_mac.search("password")]
        self.assertIn("KeePassXC", names)
        self.assertEqual(harbor_mac.search("   "), [])


class Pages(Home):
    """The Mac app tile and page build, installed or not (needs a display)."""

    def setUp(self):
        super().setUp()
        from gi.repository import Gdk
        if Gdk.Display.get_default() is None:
            self.skipTest("no display")
        from freemac_shell import harbor
        self.harbor = harbor
        patcher = mock.patch.object(harbor_mac, "fetch_icon", lambda app: None)
        patcher.start()
        self.addCleanup(patcher.stop)

    def buttons(self, page):
        return [b.get_label() for b in page.buttons.get_children()]

    def test_page(self):
        window = types.SimpleNamespace(mac_job=None)
        with mock.patch.object(harbor_mac, "ferry_available", lambda: True):
            self.harbor.MacTile(self.app)
            self.assertEqual(self.buttons(self.harbor.MacDetails(window, self.app)), ["Install"])
            self.bundle(self.apps, "2.0")
            harbor_mac._write_json(harbor_mac.updates_path(),
                                   {"checked": 1, "apps": {"thing": {"version": "v2.1.0", "from": "2.0"}}})
            self.assertEqual(self.buttons(self.harbor.MacDetails(window, self.app)), ["Open", "Update", "Remove"])


if __name__ == "__main__":
    unittest.main()
