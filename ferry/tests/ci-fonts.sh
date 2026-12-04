#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   tests/ci-fonts.sh
#
# Gives a CI runner the same fonts as the machine Ferry's tests were written
# on. Text measures and wraps by its font, so many AppKit and SwiftUI tests'
# expected sizes hold only with this set of fonts. The runner's other fonts
# are taken away; Ferry reads /usr/share/fonts itself as well as through
# fontconfig. The test machine also has two fontconfig settings of its own,
# copied here: Inter is the plain sans-serif (and the system font's
# stand-ins), and text is drawn without hinting or colour fringes. Used by
# ferry-tests.yml and swift-runtime.yml (freemac 1.317).
set -eu
FONT_PKGS="fonts-crosextra-caladea fonts-crosextra-carlito fonts-dejavu-core fonts-dejavu-mono fonts-freefont-ttf fonts-inter fonts-ipafont-gothic fonts-jetbrains-mono fonts-liberation fonts-liberation2 fonts-noto-color-emoji fonts-opensymbol fonts-tlwg-loma-otf fonts-unifont fonts-wqy-zenhei"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $FONT_PKGS
keep="${RUNNER_TEMP:-/tmp}/fonts-kept"
for p in $FONT_PKGS; do dpkg -L "$p"; done | sort -u > "$keep"
find /usr/share/fonts /usr/local/share/fonts \( -type f -o -type l \) 2> /dev/null |
  while read -r f; do
    grep -qxF "$f" "$keep" && continue
    # a link (an alternative) to a kept font stays
    [ -L "$f" ] && grep -qxF "$(readlink -f "$f")" "$keep" && continue
    case "$f" in *.ttf|*.otf|*.ttc|*.otc|*.pfb|*.pcf|*.pcf.gz|*.woff|*.woff2) sudo rm -f "$f" ;; esac
  done
sudo tee /etc/fonts/conf.d/56-prefer-inter.conf > /dev/null << 'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <alias><family>system-ui</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>ui-sans-serif</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>-apple-system</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>BlinkMacSystemFont</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>SF Pro Text</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>SF Pro Display</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>Segoe UI</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>Helvetica Neue</family><prefer><family>Inter</family></prefer></alias>
  <alias><family>sans-serif</family><prefer><family>Inter</family></prefer></alias>
</fontconfig>
EOF
sudo tee /etc/fonts/conf.d/12-unhinted-grayscale.conf > /dev/null << 'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <match target="pattern">
    <edit name="antialias" mode="assign"><bool>true</bool></edit>
    <edit name="hinting" mode="assign"><bool>false</bool></edit>
    <edit name="hintstyle" mode="assign"><const>hintnone</const></edit>
    <edit name="autohint" mode="assign"><bool>false</bool></edit>
    <edit name="rgba" mode="assign"><const>none</const></edit>
    <edit name="lcdfilter" mode="assign"><const>lcdnone</const></edit>
  </match>
</fontconfig>
EOF
sudo fc-cache -f
fc-match sans-serif
fc-list : family | sort -u
