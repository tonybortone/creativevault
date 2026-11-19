#!/bin/sh
# Installs the owner build of CreativeVault on this Mac: licensed, no save limit, for as
# long as you keep it. It works only on this Mac (bound to its hardware UUID); copied to
# another Mac it behaves like the standard build. Never for distribution.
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

# Bind the build to this Mac: compile in a fingerprint of its hardware UUID (never the UUID
# itself). On any other Mac the owner licence does not apply. The file is git ignored and
# removed again after the build.
UUID="$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformUUID/ { print $4 }' | tr '[:lower:]' '[:upper:]')"
if [ -z "$UUID" ]; then
    echo "error: could not read this Mac's hardware UUID" >&2
    exit 1
fi
FINGERPRINT="$(printf '%s' "creativevault-owner:$UUID" | shasum -a 256 | awk '{ print $1 }')"
GENERATED="Sources/CreativeVaultCore/Generated"
mkdir -p "$GENERATED"
trap 'rm -rf "$GENERATED"' EXIT
cat > "$GENERATED/OwnerMachine.swift" <<SWIFT
// Written by scripts/install-owner.sh for this Mac only. Not in git.
#if CREATIVEVAULT_OWNER
enum OwnerMachine {
    static let fingerprint = "$FINGERPRINT"
}
#endif
SWIFT

swift build $FLAGS --product CreativeVault
swift build $FLAGS --product creativevault-host
BIN="$(swift build $FLAGS --show-bin-path)"

# Packaged and signed in the system temporary folder: in a checkout on an iCloud synced
# Desktop or Documents, macOS tags the bundle with Finder info again right after it is
# stripped, and codesign refuses it.
OUT="${TMPDIR:-/tmp}/creativevault-owner"
APP="$OUT/CreativeVault.app"
mkdir -p "$OUT"
scripts/package-app.sh "$BIN" "$APP"
case "$("$APP/Contents/MacOS/creativevault-host" --version)" in
    *"owner build, this Mac"*) ;;
    *) echo "error: $APP is not an owner build bound to this Mac" >&2; exit 1 ;;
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

echo "Installed $DEST (owner build). It writes the Chrome host manifest when it opens."
echo "Load the extension in Chrome, then press Control Shift C on any page."
