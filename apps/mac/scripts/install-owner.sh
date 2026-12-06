#!/bin/sh
# Installs a release build of CreativeVault in /Applications on this Mac, for the owner's own
# copy. It is the same app anyone can build from this repository: there is no licence and no
# save limit, so nothing in it is special. Never for distribution (scripts/make-app.sh is).
#
#   scripts/install-owner.sh
#
# Builds release for this Mac (in its own build folder), packages CreativeVault.app with the
# Chrome host and the MCP helper inside, signs it ad hoc, replaces /Applications/CreativeVault.app,
# and opens it once so it writes the Chrome host manifest.
set -eu

cd "$(dirname "$0")/.."
SCRATCH=".build/owner"
FLAGS="-c release --scratch-path $SCRATCH"

swift build $FLAGS --product CreativeVault
swift build $FLAGS --product creativevault-host
swift build $FLAGS --product creativevault-mcp
BIN="$(swift build $FLAGS --show-bin-path)"

# Packaged and signed in the system temporary folder: in a checkout on an iCloud synced
# Desktop or Documents, macOS tags the bundle with Finder info again right after it is
# stripped, and codesign refuses it.
OUT="${TMPDIR:-/tmp}/creativevault-owner"
APP="$OUT/CreativeVault.app"
mkdir -p "$OUT"
scripts/package-app.sh "$BIN" "$APP"
case "$("$APP/Contents/MacOS/creativevault-host" --version)" in
    "creativevault-host, protocol "*", version "*) ;;
    *) echo "error: the Chrome host in $APP does not answer --version" >&2; exit 1 ;;
esac
# Standard input is empty, so a helper that ignored --version would stop at once instead of serving.
case "$("$APP/Contents/MacOS/creativevault-mcp" --version </dev/null)" in
    "creativevault-mcp, version "*) ;;
    *) echo "error: the MCP helper in $APP does not answer --version" >&2; exit 1 ;;
esac
# Any extended attribute left from the copied files would fail codesign too.
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

DEST="/Applications/CreativeVault.app"
# Quit a running copy before replacing it.
pkill -x -f "$DEST/Contents/MacOS/CreativeVault" 2>/dev/null || true
sleep 1
rm -rf "$DEST"
ditto "$APP" "$DEST"
# Refresh Finder and the Dock so the new icon shows at once.
touch "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
open "$DEST"

echo "Installed $DEST. It writes the Chrome host manifest when it opens."
echo "Load the extension in Chrome, then press Control Shift C on any page."
