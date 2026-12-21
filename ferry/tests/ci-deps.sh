#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   tests/ci-deps.sh
#
# Installs on a CI runner what building Ferry and running its tests need.
# Used by ferry-tests.yml and swift-runtime.yml (freemac 1.317).
set -eu
# Ubuntu's package servers sometimes answer 503 for a few minutes: retry with backoff
echo 'Acquire::Retries "8";' | sudo tee /etc/apt/apt.conf.d/80-retries >/dev/null
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  clang lld llvm make python3 python3-gi gir1.2-glib-2.0 \
  libc++-dev libc++1 libc++abi1 \
  7zip openssl dbus weston xvfb imagemagick lsof \
  libgtk-3-0t64 libcairo2 libpango-1.0-0 libpangocairo-1.0-0 libharfbuzz0b \
  libgdk-pixbuf-2.0-0 librsvg2-common libpoppler-glib8t64 libheif1 libheif-plugin-libde265 libturbojpeg libxml2 libsqlite3-0 \
  zlib1g libbz2-1.0 liblzma5 libcurl4-openssl-dev libblas3 liblapack3 \
  libwebkit2gtk-4.1-0 libjavascriptcoregtk-4.1-0 \
  libfluidsynth3 fluid-soundfont-gm libopenal1 libpcap0.8t64 libxslt1.1 pulseaudio pulseaudio-utils \
  libgstreamer1.0-0 libgstreamer-plugins-base1.0-0 gstreamer1.0-plugins-base gstreamer1.0-plugins-good \
  libvulkan1 libvulkan-dev mesa-vulkan-drivers glslang-tools spirv-tools \
  libgl-dev libegl1 libegl-mesa0 libgl1-mesa-dri libglu1-mesa \
  pipewire wireplumber libpipewire-0.3-dev \
  adwaita-icon-theme hicolor-icon-theme humanity-icon-theme ubuntu-mono
