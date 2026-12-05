#!/bin/sh
# Builds the distribution CreativeVault.app: release, universal (arm64 and x86_64), with the
# Chrome host, the MCP helper and the built extension inside, signs it ad hoc, then checks it with
# check-distribution.sh; debug and single architecture builds may lack Icon/Assets.car.
# Ad hoc signed, not notarized: there is no Apple Developer ID, so people allow the app once
# in System Settings (the README says how). The Release workflow runs this script.
#
#   scripts/make-app.sh                      release, universal -> build/CreativeVault.app
#   scripts/make-app.sh debug                debug, universal
#   ARCHS=arm64 scripts/make-app.sh debug    one architecture, for quick local runs only
#   REQUIRE_EXTENSION=1 scripts/make-app.sh  also fail when the extension is not inside
set -eu

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
ARCHS="${ARCHS:-arm64 x86_64}"

UNIVERSAL="build/universal-$CONFIG"
rm -rf "$UNIVERSAL"
mkdir -p "$UNIVERSAL"
for PRODUCT in CreativeVault creativevault-host creativevault-mcp; do
    INPUTS=""
    for ARCH in $ARCHS; do
        SCRATCH=".build/$ARCH"
        swift build -c "$CONFIG" --triple "$ARCH-apple-macosx14.0" --scratch-path "$SCRATCH" --product "$PRODUCT"
        INPUTS="$INPUTS $(swift build -c "$CONFIG" --triple "$ARCH-apple-macosx14.0" --scratch-path "$SCRATCH" --show-bin-path)/$PRODUCT"
    done
    # shellcheck disable=SC2086
    lipo -create $INPUTS -output "$UNIVERSAL/$PRODUCT"
done

APP="build/CreativeVault.app"
# Packaged and signed in a temporary folder, then copied here without extended attributes: in a
# checkout on a Desktop or Documents folder that iCloud syncs, macOS adds Finder info to the bundle
# again right after it is stripped, and codesign refuses to sign it.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
scripts/package-app.sh "$UNIVERSAL" "$STAGE/CreativeVault.app"

# Ad hoc signature, so the bundle is sealed and a downloaded copy can be allowed in System Settings
# instead of being reported as damaged. The two helpers are nested code, so they are signed before
# the app: the Chrome host (creativevault-host) and the MCP helper AI apps start (creativevault-mcp).
# No hardened runtime and no entitlements: the app is not sandboxed and uses no protected API.
# Each helper gets a fixed identifier: without one, codesign names it after a hash that changes with
# every build, so each release would look like a different program.
xattr -cr "$STAGE/CreativeVault.app"
codesign --force --sign - --identifier com.designcheer.creativevault.host "$STAGE/CreativeVault.app/Contents/MacOS/creativevault-host"
codesign --force --sign - --identifier com.designcheer.creativevault.mcp "$STAGE/CreativeVault.app/Contents/MacOS/creativevault-mcp"
codesign --force --sign - "$STAGE/CreativeVault.app"
rm -rf "$APP"
ditto --noextattr --norsrc "$STAGE/CreativeVault.app" "$APP"
# Release and universal is the distribution build, so every check applies. Debug and single
# architecture builds stay on this Mac: they may be one architecture and lack Icon/Assets.car.
case "$ARCHS" in
    "arm64 x86_64"|"x86_64 arm64") SINGLE=0 ;;
    *) SINGLE=1 ;;
esac
if [ "$CONFIG" = "release" ] && [ "$SINGLE" = "0" ]; then NO_CAR=0; else NO_CAR=1; fi
ALLOW_SINGLE_ARCH="$SINGLE" ALLOW_NO_ASSET_CATALOG="$NO_CAR" scripts/check-distribution.sh "$APP"

echo "Built $APP ($CONFIG, $ARCHS, signed ad hoc)"
