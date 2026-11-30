#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds freemac-ferry_VERSION_amd64.deb. The freemac ISO installs it (see
# FERRY_DEB in build/build-iso.sh); on another computer: sudo apt install ./freemac-ferry_*.deb
set -eu
top=$(cd "$(dirname "$0")/.." && pwd)
out=${OUTDIR:-$top/packaging/out}
make -C "$top" -s
version=$("$top/ferry" --version | awk '{print $2}')
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
make -C "$top" -s install DESTDIR="$root" PREFIX=/usr
# Swift's runtime and Ferry's Swift modules, when packaging/build-swift.sh
# has built them: a Mac app written in Swift needs them, and Ferry looks for
# them in /usr/lib/ferry/frameworks/swift (freemac 1.261).
if ls "$top"/frameworks/swift/*.dylib >/dev/null 2>&1; then
    install -d "$root/usr/lib/ferry/frameworks/swift"
    install -m755 "$top"/frameworks/swift/*.dylib "$root/usr/lib/ferry/frameworks/swift/"
fi
install -Dm644 "$top/README.md" "$root/usr/share/doc/freemac-ferry/README.md"
install -d "$root/DEBIAN"
size=$(du -sk "$root/usr" | cut -f1)
cat > "$root/DEBIAN/control" <<CONTROL
Package: freemac-ferry
Version: $version
Architecture: amd64
Maintainer: freemac project <noreply@freemac.invalid>
Installed-Size: $size
Depends: libc6
Recommends: systemd, libcairo2, libpangocairo-1.0-0, libpango-1.0-0, libharfbuzz0b, libgtk-3-0, libgdk-pixbuf-2.0-0, libpoppler-glib8, zlib1g, libbz2-1.0, liblzma5, libxml2, libsqlite3-0, 7zip | p7zip-full, libcurl4t64 | libcurl4, libc++1-18 | libc++1, libc++abi1-18 | libc++abi1, libwebkit2gtk-4.1-0, libturbojpeg, clang, lld, libvulkan1, glslang-tools
Section: otherosfs
Priority: optional
Description: Ferry, runs simple Intel Mac programs
 Ferry loads 64-bit Intel Mach-O programs and connects them to this system's
 C library through its own small libSystem layer, Objective-C runtime,
 Foundation, Core Graphics, Core Text and AppKit, written from public
 documentation. It runs command-line programs and simple windowed AppKit
 programs (windows, views, buttons, text fields, menus' keyboard
 shortcuts), built in code or from nib files (both of Xcode's formats),
 drawn with this system's Cairo and Pango and shown through GTK 3 on
 Wayland or X11, with Grand Central Dispatch, scroll and text views. It
 has its own Installer for Mac installer packages (.pkg) and disk images
 (.dmg, opened with 7-Zip), which installs for the user alone. Larger Mac
 apps start but do not run all the way yet; App Store apps do not run.
CONTROL
cat > "$root/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
set -e
if [ "$1" = configure ] && [ -d /run/systemd/system ]; then
    systemctl restart systemd-binfmt.service >/dev/null 2>&1 || true
fi
POSTINST
cat > "$root/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -e
for f in ferry ferry-fat; do
    if [ -e /proc/sys/fs/binfmt_misc/$f ]; then
        echo -1 > /proc/sys/fs/binfmt_misc/$f 2>/dev/null || true
    fi
done
POSTRM
chmod 755 "$root/DEBIAN/postinst" "$root/DEBIAN/postrm"
mkdir -p "$out"
dpkg-deb --root-owner-group --build "$root" "$out/freemac-ferry_${version}_amd64.deb"
