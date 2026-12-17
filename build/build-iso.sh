#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Build a bootable freemac live ISO (BIOS + UEFI) for x86-64.
#
#   sudo ./build/build-iso.sh
#
# Settings (environment variables):
#   BASE      debian (default) or ubuntu (fallback base for hosts that can only
#             reach Ubuntu mirrors)
#   SUITE     release to build from (default: trixie for debian, noble for ubuntu)
#   MIRROR    archive URL (default: the base's main mirror)
#   SNAPSHOT  snapshot.debian.org timestamp such as 20261101T000000Z; pins every
#             package to that moment for a reproducible build (debian only)
#   VERSION   image version string (default: contents of VERSION file)
#   WORKDIR   scratch directory (default: ./work)
#   OUTDIR    output directory (default: ./out)
#   FERRY_DEB path to Ferry's package (freemac-ferry_*.deb, from
#             ferry/packaging/build-deb.sh) to put on the image; without it
#             the image has no Ferry, and Mac apps don't open
#   SOURCE_DATE_EPOCH  timestamp used for every file in the image (default: last
#             git commit time, or the VERSION file's mtime)

set -eu

REPO=$(cd "$(dirname "$0")/.." && pwd)
BASE=${BASE:-debian}
VERSION=${VERSION:-$(cat "$REPO/VERSION")}
WORKDIR=${WORKDIR:-$REPO/work}
OUTDIR=${OUTDIR:-$REPO/out}
ARCH=amd64

case "$BASE" in
  debian)
    SUITE=${SUITE:-trixie}
    if [ -n "${SNAPSHOT:-}" ]; then
      MIRROR=${MIRROR:-http://snapshot.debian.org/archive/debian/$SNAPSHOT}
    else
      MIRROR=${MIRROR:-http://deb.debian.org/debian}
    fi
    COMPONENTS=main,contrib,non-free-firmware
    KERNEL=linux-image-amd64
    ID_LIKE=debian
    ;;
  ubuntu)
    SUITE=${SUITE:-noble}
    MIRROR=${MIRROR:-http://archive.ubuntu.com/ubuntu}
    COMPONENTS=main,universe
    KERNEL=linux-image-generic
    ID_LIKE="ubuntu debian"
    ;;
  *)
    echo "BASE must be debian or ubuntu" >&2
    exit 1
    ;;
esac

if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
  SOURCE_DATE_EPOCH=$(git -C "$REPO" log -1 --format=%ct 2>/dev/null || stat -c %Y "$REPO/VERSION")
fi
export SOURCE_DATE_EPOCH

ROOTFS=$WORKDIR/rootfs
ISOTREE=$WORKDIR/iso
ISO=$OUTDIR/freemac-$VERSION-$ARCH.iso

log() { printf '\n==> %s\n' "$*"; }

need() {
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || {
      echo "Missing tool: $tool (see README.md for the packages to install)" >&2
      exit 1
    }
  done
}

[ "$(id -u)" -eq 0 ] || { echo "Run as root (the build uses chroot)." >&2; exit 1; }
need debootstrap mksquashfs xorriso grub-mkrescue mformat mcopy mkfs.vfat python3
[ "$BASE" = ubuntu ] && need curl gpg

# Package list: shared packages plus the base's own extras.
PACKAGES=$(cat "$REPO/build/packages/common.list" "$REPO/build/packages/desktop.list" \
  "$REPO/build/packages/installer.list" "$REPO/build/packages/$BASE.list" | grep -v '^[[:space:]]*#' | tr -s ' \n' ' ')

umount_chroot() {
  for m in dev/pts dev proc sys run; do
    if mountpoint -q "$ROOTFS/$m" 2>/dev/null; then umount -l "$ROOTFS/$m"; fi
  done
}
trap umount_chroot EXIT INT TERM

log "freemac $VERSION: $BASE $SUITE from $MIRROR (SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH)"
umount_chroot
rm -rf "$WORKDIR"
mkdir -p "$ROOTFS" "$ISOTREE/live" "$OUTDIR"

log "Bootstrapping minimal root filesystem"
debootstrap --arch="$ARCH" --variant=minbase --components="$COMPONENTS" \
  "$SUITE" "$ROOTFS" "$MIRROR"

# Sources for apt inside the image (also used for the install step below):
# the release, its updates and its security fixes, so Harbor's Updates page
# and the daily check have something to offer.
COMPS=$(echo "$COMPONENTS" | tr ',' ' ')
case "$BASE" in
  debian)
    if [ -n "${SNAPSHOT:-}" ]; then
      SECURITY=${SECURITY_MIRROR:-http://snapshot.debian.org/archive/debian-security/$SNAPSHOT}
    else
      SECURITY=${SECURITY_MIRROR:-http://security.debian.org/debian-security}
    fi
    ;;
  ubuntu) SECURITY=${SECURITY_MIRROR:-http://security.ubuntu.com/ubuntu} ;;
esac
{
  printf 'deb %s %s %s\n' "$MIRROR" "$SUITE" "$COMPS"
  printf 'deb %s %s-updates %s\n' "$MIRROR" "$SUITE" "$COMPS"
  printf 'deb %s %s-security %s\n' "$SECURITY" "$SUITE" "$COMPS"
} > "$ROOTFS/etc/apt/sources.list"
[ -n "${SNAPSHOT:-}" ] && printf 'Acquire::Check-Valid-Until "false";\n' \
  > "$ROOTFS/etc/apt/apt.conf.d/10freemac-snapshot"
# While building, a mirror that stops answering is given up on after 30
# seconds and tried again, rather than holding the build until the CI job's
# time runs out (two release builds hung for hours on one stalled download).
cat > "$ROOTFS/etc/apt/apt.conf.d/99freemac-build" <<'APT'
Acquire::Retries "5";
Acquire::http::Timeout "30";
Acquire::https::Timeout "30";
APT

mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sys "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"
mount -t tmpfs tmpfs "$ROOTFS/run"

in_chroot() { LC_ALL=C DEBIAN_FRONTEND=noninteractive chroot "$ROOTFS" "$@"; }

log "Installing packages"
# Do not start services inside the build chroot.
printf '#!/bin/sh\nexit 101\n' > "$ROOTFS/usr/sbin/policy-rc.d"
chmod 755 "$ROOTFS/usr/sbin/policy-rc.d"
in_chroot apt-get update
# The base system comes from the release itself; bring it up to date, so the
# image starts with today's security fixes rather than dozens of updates.
in_chroot apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade
# shellcheck disable=SC2086
in_chroot apt-get install -y --no-install-recommends $KERNEL $PACKAGES

# Firefox, the everyday browser: one people trust for their bank and their
# social sites, kept up to date by its maker. Debian packages Firefox ESR
# itself. Ubuntu ships Firefox only as a snap, which doesn't run here, so
# Ubuntu-based images take it from Mozilla's own APT repository, whose
# signing key is checked against the fingerprint Mozilla publishes before
# the image trusts it; its updates arrive with the system's own, and the
# automatic security updates include them. If Firefox can't be added, the
# image still has Web (Epiphany), and links open there (mimeapps.list lists
# Firefox first and Web after it).
MOZILLA_FPR=35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3
case "$BASE" in
  debian)
    in_chroot apt-get install -y --no-install-recommends firefox-esr \
      || log "Warning: couldn't add Firefox ESR; links open in Web"
    ;;
  ubuntu)
    log "Adding Firefox from Mozilla's APT repository"
    KEY=$WORKDIR/packages.mozilla.org.asc
    if curl -fsSL --retry 3 -o "$KEY" https://packages.mozilla.org/apt/repo-signing-key.gpg \
      && [ "$(gpg --show-keys --with-colons "$KEY" 2>/dev/null | awk -F: '$1 == "fpr" {print $10; exit}')" = "$MOZILLA_FPR" ]; then
      mkdir -p "$ROOTFS/etc/apt/keyrings" "$ROOTFS/etc/apt/preferences.d"
      install -m 0644 "$KEY" "$ROOTFS/etc/apt/keyrings/packages.mozilla.org.asc"
      printf 'deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main\n' \
        > "$ROOTFS/etc/apt/sources.list.d/mozilla.list"
      # Mozilla's Firefox, never Ubuntu's package that only installs the snap
      printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' \
        > "$ROOTFS/etc/apt/preferences.d/mozilla"
      printf 'Unattended-Upgrade::Origins-Pattern { "site=packages.mozilla.org"; };\n' \
        > "$ROOTFS/etc/apt/apt.conf.d/51freemac-firefox-updates"
      if ! { in_chroot apt-get update && in_chroot apt-get install -y --no-install-recommends firefox; }; then
        log "Warning: couldn't add Firefox; links open in Web"
        rm -f "$ROOTFS/etc/apt/sources.list.d/mozilla.list" "$ROOTFS/etc/apt/preferences.d/mozilla" \
          "$ROOTFS/etc/apt/apt.conf.d/51freemac-firefox-updates"
      fi
    else
      log "Warning: couldn't fetch or check Mozilla's signing key; links open in Web"
    fi
    rm -f "$KEY"
    ;;
esac

# Secure Boot: the base's own shim (signed by Microsoft's UEFI CA, which PCs
# trust out of the box) and GRUB (signed by the base's key, which shim
# trusts), so the download and installed computers start with Secure Boot on.
# The kernel is already signed by the same key. The ISO's EFI image is made
# from these below; Keel's grub-install copies them to the disk.
in_chroot apt-get install -y --no-install-recommends shim-signed grub-efi-amd64-signed \
  || log "Warning: couldn't add the signed boot loader; turn Secure Boot off to start freemac"
# A second update, now that AppStream is installed, downloads the app
# catalogue (DEP-11) for Harbor and builds its cache.
in_chroot apt-get update || log "Warning: couldn't download the app catalogue; Harbor will fetch it later"

# Ferry, freemac's runner for Mac apps, from the package the release built
# just before (FERRY_DEB). Without it the image is the same desktop, and
# opening a Mac app says that Ferry isn't on this computer.
if [ -n "${FERRY_DEB:-}" ] && [ -f "$FERRY_DEB" ]; then
  log "Adding Ferry ($(basename "$FERRY_DEB"))"
  cp "$FERRY_DEB" "$ROOTFS/tmp/freemac-ferry.deb"
  FERRY_LIBS=$(grep -v '^[[:space:]]*#' "$REPO/build/packages/ferry.list" | tr -s ' \n' ' ')
  # shellcheck disable=SC2086
  in_chroot apt-get install -y --no-install-recommends /tmp/freemac-ferry.deb $FERRY_LIBS \
    || log "Warning: couldn't add Ferry; Mac apps won't open on this image"
  rm -f "$ROOTFS/tmp/freemac-ferry.deb"
fi

log "Applying freemac overlay"
# Root owns everything the overlay adds. cp -a alone would keep the owner of
# the checkout (the build machine's own user, 1001 on GitHub's runners), and
# then /etc, /usr and the image's / belonged to whoever got that number next:
# the second account made on the computer.
cp -a --no-preserve=ownership "$REPO/build/overlay/." "$ROOTFS/"
chmod 0440 "$ROOTFS/etc/sudoers.d/freemac-live"
# The helpers in /usr/libexec are run by path (pkexec, systemd units), so
# they must be programs whatever mode the checkout gave them: the update
# helper went out as 0644, and Software Update couldn't start it.
chmod 0755 "$ROOTFS"/usr/libexec/freemac-*
# freemac's own shell (Topline, Pier, Seek, ...).
mkdir -p "$ROOTFS/usr/lib/python3/dist-packages"
rm -rf "$ROOTFS/usr/lib/python3/dist-packages/freemac_shell"
cp -r "$REPO/shell/freemac_shell" "$ROOTFS/usr/lib/python3/dist-packages/"
find "$ROOTFS/usr/lib/python3/dist-packages/freemac_shell" -name __pycache__ -prune -exec rm -rf {} +
# Compile it ahead, as Debian's own Python packages are: the folder isn't
# writable by the person using it, so otherwise every app recompiles its code
# each time it starts.
in_chroot python3 -m compileall -q /usr/lib/python3/dist-packages/freemac_shell
install -m 0755 "$REPO"/shell/bin/* "$ROOTFS/usr/bin/"
install -m 0644 "$REPO"/shell/applications/*.desktop "$ROOTFS/usr/share/applications/"
cat > "$ROOTFS/etc/os-release" <<EOF
PRETTY_NAME="freemac $VERSION"
NAME="freemac"
VERSION="$VERSION"
VERSION_ID="$VERSION"
ID=freemac
ID_LIKE="$ID_LIKE"
HOME_URL="https://github.com/dean-plude/freemac"
EOF
for d in Desktop Documents Downloads Music Pictures Videos; do
  mkdir -p "$ROOTFS/etc/skel/$d"
done
USER_GROUPS=sudo
for g in audio video render input plugdev bluetooth lpadmin; do
  in_chroot getent group "$g" >/dev/null && USER_GROUPS="$USER_GROUPS,$g"
done
in_chroot useradd --create-home --shell /bin/bash --groups "$USER_GROUPS" --user-group freemac
in_chroot passwd --delete freemac
in_chroot passwd --lock root
if in_chroot getent group netdev >/dev/null; then
  in_chroot usermod -aG netdev freemac
fi
# NetworkManager handles wired and Wi-Fi networks.
in_chroot systemctl enable NetworkManager.service
in_chroot systemctl enable seatd.service greetd.service
# seatd only lets the video group open the screen, keyboard and mouse, and the
# login screen runs as greetd's own user: without this, logging out (or a
# computer that doesn't log in automatically) leaves a black screen.
if in_chroot getent passwd _greetd >/dev/null; then
  in_chroot usermod -aG video _greetd
fi
# Remote Login (Dials > Sharing) starts off, and every computer makes its own
# SSH keys when it's turned on, rather than all sharing the image's.
in_chroot systemctl disable ssh.service ssh.socket >/dev/null 2>&1 || true
rm -f "$ROOTFS"/etc/ssh/ssh_host_*
# File Sharing starts off too.
in_chroot systemctl disable smbd.service nmbd.service samba-ad-dc.service wsdd-server.service >/dev/null 2>&1 || true
in_chroot systemctl set-default graphical.target
# Installs a new freemac that Software Update downloaded, while the computer restarts.
in_chroot systemctl enable freemac-update-install.service
# Sets the clock alarm for a scheduled start-up (Dials > Battery > Schedule…).
in_chroot systemctl enable freemac-power-wake.service
# Finishes a package installation that a power cut or a shutdown cut off, at the next start-up.
in_chroot systemctl enable freemac-package-repair.service
# Networks for virtual machines that Mac apps such as UTM ask for (Ferry's vmnet).
in_chroot systemctl enable freemac-vmnet.socket
in_chroot glib-compile-schemas /usr/share/glib-2.0/schemas
# freemac's own app icons (art/icons), then refresh the cache so apps and the
# dock find them.
install -d "$ROOTFS/usr/share/icons/hicolor/scalable/apps"
install -m 0644 "$REPO"/art/icons/*.svg "$ROOTFS/usr/share/icons/hicolor/scalable/apps/"
in_chroot gtk-update-icon-cache -f -t /usr/share/icons/hicolor
# freemac's own GTK theme, light and dark (art/gtk-theme), on top of GTK's Adwaita,
# and the same colours for GTK 4 and Qt apps in /usr/share/freemac.
python3 "$REPO/art/gtk-theme/make-theme.py" "$ROOTFS/usr/share/themes" "$ROOTFS/usr/share/freemac"
# The same look for Qt 5 apps: freemac's own Kvantum themes (art/kvantum).
python3 "$REPO/art/kvantum/make-kvantum.py" "$ROOTFS/usr/share/Kvantum"
# freemac's icon theme: our own folder and file-type icons, Adwaita for the rest.
rm -rf "$ROOTFS/usr/share/icons/freemac"
cp -r "$REPO/art/icon-theme" "$ROOTFS/usr/share/icons/freemac"
# freemac's own pointer (art/cursors), drawn into the same theme.
# It stays in the image, so Dials can draw the pointer in colours of your own.
install -D -m 0644 "$REPO/art/cursors/make-cursors.py" "$ROOTFS/usr/share/freemac/make-cursors.py"
in_chroot python3 /usr/share/freemac/make-cursors.py /usr/share/icons/freemac || log "Warning: couldn't draw freemac's pointer"
in_chroot gtk-update-icon-cache -f -t /usr/share/icons/freemac
# Every installed app's own icon on freemac's rounded-square tile. The apt hook
# in the overlay does the same for apps installed later.
in_chroot freemac-icon-tiles --system --quiet || log "Warning: couldn't make app icon tiles"
# Helpers that freemac sets up itself stay out of the app grid and Seek (Dials
# opens the printer one; the Qt and Kvantum ones only carry freemac's look).
for app in kvantummanager qt5ct qt6ct system-config-printer; do
  file="$ROOTFS/usr/share/applications/$app.desktop"
  if [ -f "$file" ] && ! grep -q '^NoDisplay=true' "$file"; then
    sed -i '/^\[Desktop Entry\]/a NoDisplay=true' "$file"
  fi
done
# Language & Region: generate every region Dials offers (the table is in
# freemac_shell/region.py) and write in US English unless the person picks
# another region. Before 1.189 only C.UTF-8 existed, so dates and numbers
# came out in the bare C style everywhere.
log "Generating the regions' locales"
python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); from freemac_shell import region; print("\n".join(region.build_list()))' "$REPO/shell" \
  > "$ROOTFS/etc/locale.gen"
in_chroot locale-gen
printf 'LANG=en_US.UTF-8\n' > "$ROOTFS/etc/default/locale"
# Strata's own Wayfire plugins (C++), compiled against the image's Wayfire:
# strata-decor (title bars and rounded window corners) and strata-shell
# (gtk-shell that hands app menus to Topline), plus Latch's lock screen
# module for gtklock. The build tools are removed again afterwards. If this Wayfire
# has a plugin API they don't support yet, Wayfire's stock plugins stay in use.
log "Building Strata's plugins"
STRATA_BUILD_DEPS="g++ pkg-config wayfire-dev wayland-protocols libwayland-bin nlohmann-json3-dev libgtk-3-dev"
# Only remove afterwards what this step added.
STRATA_NEW_DEPS=""
for pkg in $STRATA_BUILD_DEPS; do
  in_chroot dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q "install ok installed" \
    || STRATA_NEW_DEPS="$STRATA_NEW_DEPS $pkg"
done
rm -rf "$ROOTFS/tmp/strata"
cp -r "$REPO/strata" "$ROOTFS/tmp/strata"
if in_chroot apt-get install -y --no-install-recommends $STRATA_BUILD_DEPS \
   && in_chroot sh /tmp/strata/build.sh /tmp/strata/out; then
  plugdir=$(in_chroot pkg-config --variable=plugindir wayfire 2>/dev/null || true)
  [ -n "$plugdir" ] || plugdir=/usr/lib/$(in_chroot dpkg-architecture -qDEB_HOST_MULTIARCH 2>/dev/null || echo x86_64-linux-gnu)/wayfire
  for plugin in decor shell; do
    install -m 0644 "$ROOTFS/tmp/strata/out/libstrata-$plugin.so" "$ROOTFS$plugdir/libstrata-$plugin.so"
    install -D -m 0644 "$REPO/strata/$plugin/strata-$plugin.xml" "$ROOTFS/usr/share/wayfire/metadata/strata-$plugin.xml"
  done
  if [ -f "$ROOTFS/tmp/strata/out/libfreemac-zoom.so" ]; then
    gtkmods=$(in_chroot pkg-config --variable=libdir gtk+-3.0 2>/dev/null || true)
    [ -n "$gtkmods" ] || gtkmods=/usr/lib/x86_64-linux-gnu
    install -D -m 0644 "$ROOTFS/tmp/strata/out/libfreemac-zoom.so" "$ROOTFS$gtkmods/gtk-3.0/modules/libfreemac-zoom.so"
  fi
  if [ -f "$ROOTFS/tmp/strata/out/freemac-im" ]; then
    install -D -m 0755 "$ROOTFS/tmp/strata/out/freemac-im" "$ROOTFS/usr/local/bin/freemac-im"
  fi
  if [ -f "$ROOTFS/tmp/strata/out/freemac-latch.so" ]; then
    install -D -m 0644 "$ROOTFS/tmp/strata/out/freemac-latch.so" "$ROOTFS/usr/lib/gtklock/freemac-latch.so"
  fi
  for ini in "$ROOTFS/etc/skel/.config/wayfire.ini" "$ROOTFS/home/freemac/.config/wayfire.ini"; do
    if [ -f "$ini" ]; then
      sed -i -e 's/^\(plugins = .*\) decoration /\1 strata-decor /' \
             -e 's/^\(plugins = .*\) gtk-shell /\1 strata-shell /' "$ini"
    fi
  done
else
  log "Warning: Strata's plugins didn't build; using Wayfire's stock title bars and gtk-shell"
fi
if [ -n "$STRATA_NEW_DEPS" ]; then
  in_chroot apt-get purge -y --auto-remove $STRATA_NEW_DEPS || true
fi
rm -rf "$ROOTFS/tmp/strata"
mkdir -p "$ROOTFS/usr/share/backgrounds/freemac"
# Every scene in a day and a night version (Dials swaps them with the mode).
python3 "$REPO/art/make-wallpaper.py" --all "$ROOTFS/usr/share/backgrounds/freemac"
# freemac's own start-up sound, made from scratch
python3 "$REPO/art/sounds/make-sounds.py" "$ROOTFS/usr/share/sounds/freemac"
python3 "$REPO/art/sounds/make-background-sounds.py" "$ROOTFS/usr/share/sounds/freemac/background"
# Start-up screen: freemac's own Plymouth theme (overlay), built into the initramfs.
# Debian has plymouth-set-default-theme; Ubuntu picks the theme with an
# alternative instead.
THEME=/usr/share/plymouth/themes/freemac/freemac.plymouth
if in_chroot sh -c "command -v plymouth-set-default-theme >/dev/null && plymouth-set-default-theme freemac \
     || { update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth $THEME 300 \
          && update-alternatives --set default.plymouth $THEME; }"; then
  in_chroot update-initramfs -u || log "Warning: couldn't rebuild the initramfs with the start-up screen"
else
  log "Warning: couldn't set the start-up screen; the boot shows text instead"
fi

log "Cleaning the image"
rm -f "$ROOTFS/usr/sbin/policy-rc.d" "$ROOTFS/etc/apt/apt.conf.d/99freemac-build"
in_chroot apt-get clean
# The package lists stay: Harbor's app catalogue (AppStream DEP-11 data) and
# installs work straight away; Harbor refreshes them when they get old.
rm -rf "$ROOTFS"/var/lib/apt/lists/partial/* "$ROOTFS"/var/lib/apt/lists/lock \
  "$ROOTFS"/var/cache/apt/*.bin \
  "$ROOTFS"/var/log/*.log "$ROOTFS"/var/log/apt/* "$ROOTFS"/tmp/* \
  "$ROOTFS"/var/cache/debconf/*-old "$ROOTFS"/var/lib/dpkg/*-old
: > "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/var/lib/dbus/machine-id"

# Kernel and initramfs for the ISO (the initramfs contains live-boot).
cp "$(readlink -f "$ROOTFS/boot/vmlinuz")" "$ISOTREE/live/vmlinuz" 2>/dev/null \
  || cp "$ROOTFS"/boot/vmlinuz-* "$ISOTREE/live/vmlinuz"
cp "$(readlink -f "$ROOTFS/boot/initrd.img")" "$ISOTREE/live/initrd.img" 2>/dev/null \
  || cp "$ROOTFS"/boot/initrd.img-* "$ISOTREE/live/initrd.img"

# Done here once, so the live system doesn't redo them on every start-up:
# systemd rebuilds the library cache and the journal's message catalogue
# whenever /etc or /var looks older than /usr (the stamps below), and on a
# slow computer the library cache alone took most of the start-up.
in_chroot ldconfig
in_chroot journalctl --update-catalog || true

umount_chroot

log "Normalising timestamps"
find "$ROOTFS" -newermt "@$SOURCE_DATE_EPOCH" -print0 \
  | xargs -0r touch --no-dereference --date="@$SOURCE_DATE_EPOCH"
# systemd-update-done's stamps, as new as /usr now is: ldconfig.service,
# systemd-journal-catalog-update.service and the other first-start jobs that
# check ConditionNeedsUpdate see nothing to do. A Software Update that changes
# /usr makes it newer again, so they still run once after one.
for stamp in "$ROOTFS/etc/.updated" "$ROOTFS/var/.updated"; do
  printf '# This file was created by build-iso.sh.\nTIMESTAMP_NSEC=%s000000000\n' "$SOURCE_DATE_EPOCH" > "$stamp"
  touch --date="@$SOURCE_DATE_EPOCH" "$stamp"
done

log "Checking file owners"
# Nothing outside /home may belong to a person's account (1000 and up, apart
# from nobody), or that account could change the system.
strays=$(find "$ROOTFS" -xdev -path "$ROOTFS/home" -prune -o \
  \( \( -uid +999 ! -uid 65534 \) -o \( -gid +999 ! -gid 65534 \) \) -print | head -n 5)
if [ -n "$strays" ]; then
  echo "These files belong to a person's account, not to the system:" >&2
  echo "$strays" | sed "s|^$ROOTFS|  |" >&2
  exit 1
fi

log "Making the update bundle"
# What installed computers download from Dials > Software Update: freemac's own
# files from this image, with a manifest of their checksums.
python3 "$REPO/scripts/make-update-bundle.py" "$ROOTFS" "$VERSION" "${ID_LIKE%% *}" "$OUTDIR"

log "Creating squashfs"
# mksquashfs reads SOURCE_DATE_EPOCH itself for the image timestamps. /boot
# stays in the image so the installer can copy a complete system.
mksquashfs "$ROOTFS" "$ISOTREE/live/filesystem.squashfs" \
  -noappend -comp xz -b 1M -no-progress

log "Assembling ISO"
mkdir -p "$ISOTREE/boot/grub" "$ISOTREE/.disk"
sed "s/@VERSION@/$VERSION/g" "$REPO/build/grub.cfg" > "$ISOTREE/boot/grub/grub.cfg"
printf 'freemac %s %s %s\n' "$VERSION" "$ARCH" "$SUITE" > "$ISOTREE/.disk/info"
find "$ISOTREE" -exec touch --no-dereference --date="@$SOURCE_DATE_EPOCH" {} +

# The EFI image PCs start from (as a CD and as the USB stick's EFI partition):
# with Secure Boot pieces in the image, shim as the removable-media loader and
# the base's signed CD GRUB (which finds the ISO by /.disk/info and reads
# /boot/grub/grub.cfg) beside it, plus MokManager. grub-mkrescue makes its own
# unsigned image, so a small stand-in for xorriso swaps ours in just before
# the ISO is written; BIOS start-up is unchanged.
XORRISO=xorriso
SHIM=$ROOTFS/usr/lib/shim/shimx64.efi.signed
[ -e "$SHIM" ] || SHIM=$ROOTFS/usr/lib/shim/shimx64.efi.signed.latest
GCD=$ROOTFS/usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed
if [ -e "$SHIM" ] && [ -e "$GCD" ]; then
  log "Making the Secure Boot EFI image"
  EFIIMG=$WORKDIR/efi-secureboot.img
  rm -f "$EFIIMG"
  # Room for the three files and the FAT itself, in KiB, rounded up to 1 MiB
  KIB=$(( ( $(cat "$SHIM" "$GCD" "$ROOTFS/usr/lib/shim/mmx64.efi" 2>/dev/null | wc -c) / 1024 + 1024 ) / 1024 * 1024 + 1024 ))
  mkfs.vfat -C -n FREEMAC "$EFIIMG" "$KIB" >/dev/null
  mmd -i "$EFIIMG" ::/EFI ::/EFI/BOOT
  mcopy -i "$EFIIMG" "$(readlink -f "$SHIM")" ::/EFI/BOOT/BOOTX64.EFI
  mcopy -i "$EFIIMG" "$GCD" ::/EFI/BOOT/grubx64.efi
  [ -e "$ROOTFS/usr/lib/shim/mmx64.efi" ] && mcopy -i "$EFIIMG" "$ROOTFS/usr/lib/shim/mmx64.efi" ::/EFI/BOOT/mmx64.efi
  XORRISO=$WORKDIR/xorriso-secureboot
  cat > "$XORRISO" <<EOF
#!/bin/sh
# grub-mkrescue's xorriso, with freemac's Secure Boot EFI image in place of
# the unsigned one it made (in the directory after -r)
prev=
for a in "\$@"; do
  if [ "\$prev" = -r ] && [ -f "\$a/efi.img" ]; then cp "$EFIIMG" "\$a/efi.img"; fi
  prev=\$a
done
exec xorriso "\$@"
EOF
  chmod +x "$XORRISO"
else
  log "Warning: no signed boot loader; this ISO needs Secure Boot turned off"
fi

grub-mkrescue --xorriso="$XORRISO" -o "$ISO" "$ISOTREE" -- \
  -volid FREEMAC \
  -preparer_id "freemac build-iso.sh" \
  -application_id "freemac $VERSION"

(cd "$OUTDIR" && sha256sum "$(basename "$ISO")" > "$(basename "$ISO").sha256")

log "Done: $ISO ($(du -h "$ISO" | cut -f1))"
echo "Test it with: ./scripts/run-qemu.sh $ISO"
