#!/bin/sh
# Wraps the SwiftPM build in an unsigned CreativeVault.app, until an Xcode project
# takes over signing and notarisation. This is the distribution build: it refuses to
# package an owner build (-D CREATIVEVAULT_OWNER, see install-owner.sh).
#
#   scripts/make-app.sh            debug build  -> build/CreativeVault.app
#   scripts/make-app.sh release    release build
set -eu

cd "$(dirname "$0")/.."
CONFIG="${1:-debug}"

swift build -c "$CONFIG" --product CreativeVault
swift build -c "$CONFIG" --product creativevault-host
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/CreativeVault.app"
scripts/package-app.sh "$BIN" "$APP"
scripts/check-not-owner.sh "$APP"

echo "Built $APP"
