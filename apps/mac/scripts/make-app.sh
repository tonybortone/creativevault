#!/bin/sh
# Builds the distribution CreativeVault.app: release, universal (arm64 and x86_64), with the
# Chrome host inside, then checks it with check-distribution.sh (never an owner build).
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
if [ "$ARCHS" = "arm64 x86_64" ] || [ "$ARCHS" = "x86_64 arm64" ]; then
    scripts/check-distribution.sh "$APP"
else
    ALLOW_SINGLE_ARCH=1 scripts/check-distribution.sh "$APP"
fi

echo "Built $APP ($CONFIG, $ARCHS)"
