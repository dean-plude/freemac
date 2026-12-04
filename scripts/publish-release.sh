#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Publish a built freemac release on GitHub: the ISO, the update bundle and
# Ferry's package (if it built), with notes from docs/ROADMAP.md.
#
#   GH_TOKEN=... scripts/publish-release.sh VERSION COMMIT ISO UPDATE [FERRY_DEB]
#
# Tries up to four times, two minutes apart: from 1.311 to 1.315 some
# releases' publish got "403 Resource not accessible by integration" with
# the same token and permissions that published others, so a release that
# passed every check isn't lost to one refusal (freemac 1.316).
# Original freemac code.
set -eu
VERSION=$1 COMMIT=$2 ISO=$3 UPDATE=$4 FERRY=${5:-}
TAG="v$VERSION"
SIZE=$(du -m "$ISO" | cut -f1)
python3 "$(dirname "$0")/release-notes.py" "$VERSION" "$SIZE" "$(cut -d' ' -f1 "$ISO.sha256")" \
  "$(basename "${FERRY:-}")" > notes.md

publish() {
  if gh release view "$TAG" >/dev/null 2>&1; then
    gh release upload "$TAG" "$ISO" "$ISO.sha256" "$UPDATE" "$UPDATE.sha256" $FERRY --clobber &&
      gh release edit "$TAG" --notes-file notes.md
  else
    gh release create "$TAG" "$ISO" "$ISO.sha256" "$UPDATE" "$UPDATE.sha256" $FERRY --target "$COMMIT" \
      --title "freemac $VERSION" --notes-file notes.md --prerelease
  fi
}

for try in 1 2 3 4; do
  if publish; then
    echo "published $TAG"
    exit 0
  fi
  [ "$try" = 4 ] || { echo "publishing $TAG failed (try $try); trying again in 2 minutes"; sleep 120; }
done
echo "::error title=Not published::$TAG passed its checks but GitHub refused to publish it; the build is kept as this run's artifact, and the Publish a release workflow can publish it from there"
exit 1
