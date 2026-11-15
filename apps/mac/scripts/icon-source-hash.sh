#!/bin/sh
# Prints one sha256 over every file in Icon/AppIcon.icon (icon.json and Assets/), so a test can tell
# that Icon/Assets.car was compiled from an older AppIcon.icon. Same result on macOS and Linux.
#
#   scripts/icon-source-hash.sh
set -eu
cd "$(dirname "$0")/../Icon/AppIcon.icon"
find . -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | awk '{ print $1 }'
