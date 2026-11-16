#!/bin/sh
# Builds the distribution CreativeVault.app: release, universal (arm64 and x86_64), with the
# Chrome host inside, then checks it with check-distribution.sh (never an owner build); debug and
# single architecture builds may lack Icon/Assets.car.
# Unsigned until an Xcode project takes over signing and notarisation.
#
#   scripts/make-app.sh                      release, universal -> build/CreativeVault.app
#   scripts/make-app.sh debug                debug, universal
#   ARCHS=arm64 scripts/make-app.sh debug    one architecture, for quick local runs only
set -eu

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
ARCHS="${ARCHS:-arm64 x86_64}"

UNIVERSAL="build/universal-$CONFIG"
rm -rf "$UNIVERSAL"
mkdir -p "$UNIVERSAL"
for PRODUCT in CreativeVault creativevault-host; do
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
scripts/package-app.sh "$UNIVERSAL" "$APP"
# Release and universal is the distribution build, so every check applies. Debug and single
# architecture builds stay on this Mac: they may be one architecture and lack Icon/Assets.car.
case "$ARCHS" in
    "arm64 x86_64"|"x86_64 arm64") SINGLE=0 ;;
    *) SINGLE=1 ;;
esac
if [ "$CONFIG" = "release" ] && [ "$SINGLE" = "0" ]; then NO_CAR=0; else NO_CAR=1; fi
ALLOW_SINGLE_ARCH="$SINGLE" ALLOW_NO_ASSET_CATALOG="$NO_CAR" scripts/check-distribution.sh "$APP"

echo "Built $APP ($CONFIG, $ARCHS)"
