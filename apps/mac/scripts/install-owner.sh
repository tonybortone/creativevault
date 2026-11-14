#!/bin/sh
# Installs the owner build of CreativeVault on this Mac: licensed, no save limit, for as
# long as you keep it. Only for the owner's own Mac, never for distribution.
#
#   scripts/install-owner.sh
#
# Builds release with -D CREATIVEVAULT_OWNER (in its own build folder), packages
# CreativeVault.app with the Chrome host inside, signs it ad hoc, replaces
# /Applications/CreativeVault.app, and opens it once so it writes the Chrome host manifest.
set -eu

cd "$(dirname "$0")/.."
SCRATCH=".build/owner"
FLAGS="-c release --scratch-path $SCRATCH -Xswiftc -DCREATIVEVAULT_OWNER"

swift build $FLAGS --product CreativeVault
swift build $FLAGS --product creativevault-host
BIN="$(swift build $FLAGS --show-bin-path)"

APP="build/owner/CreativeVault.app"
mkdir -p build/owner
scripts/package-app.sh "$BIN" "$APP"
case "$("$APP/Contents/MacOS/creativevault-host" --version)" in
    *"owner build"*) ;;
    *) echo "error: $APP is not an owner build" >&2; exit 1 ;;
esac
codesign --force --deep --sign - "$APP"

DEST="/Applications/CreativeVault.app"
# Quit a running copy before replacing it.
pkill -x -f "$DEST/Contents/MacOS/CreativeVault" 2>/dev/null || true
sleep 1
rm -rf "$DEST"
ditto "$APP" "$DEST"
open "$DEST"

echo "Installed $DEST (owner build). It writes the Chrome host manifest when it opens."
echo "Load the extension in Chrome, then press Control Shift C on any page."
