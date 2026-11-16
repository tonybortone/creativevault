#!/bin/sh
# Compiles Icon/AppIcon.icon into Icon/Assets.car and writes Icon/Assets.car.source-sha256.
# Needs actool from Xcode at least the major in Icon/xcode-major (the Icon Composer format the
# file is written in). CI runs it in the "Compile the app icon" job of .github/workflows/mac.yml.
#
#   scripts/compile-icon.sh
set -eu
cd "$(dirname "$0")/.."
WANT="$(tr -d '[:space:]' < Icon/xcode-major)"
HAVE="$(xcrun actool --version --output-format human-readable-text 2>/dev/null | awk -F': ' '/short-bundle-version/ { print int($2) }' || true)"
if [ -z "$HAVE" ] || [ "$HAVE" -lt "$WANT" ]; then
    echo "error: Icon/AppIcon.icon is in the format of Icon Composer $WANT, so it needs actool from Xcode $WANT or later (found: ${HAVE:-none}). Select that Xcode with xcode-select and run this again." >&2
    exit 1
fi
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
if ! xcrun actool Icon/AppIcon.icon --compile "$OUT" \
        --output-format human-readable-text --errors --warnings --notices \
        --output-partial-info-plist "$OUT/partial.plist" \
        --app-icon AppIcon --include-all-app-icons \
        --enable-on-demand-resources NO --development-region en \
        --target-device mac --platform macosx --minimum-deployment-target 14.0 > "$OUT/actool.txt" 2>&1; then
    cat "$OUT/actool.txt" >&2
    echo "error: actool could not compile Icon/AppIcon.icon (its output is above)" >&2
    exit 1
fi
cat "$OUT/actool.txt"
if grep -q "error:" "$OUT/actool.txt" || [ ! -f "$OUT/Assets.car" ]; then
    echo "error: actool reported an error and wrote no usable Assets.car (its output is above)" >&2
    exit 1
fi
if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$OUT/partial.plist" 2>/dev/null || true)" != "AppIcon" ]; then
    echo "error: actool did not take AppIcon as the app icon. Check that the file is named AppIcon.icon." >&2
    exit 1
fi
cp "$OUT/Assets.car" Icon/Assets.car
scripts/icon-source-hash.sh > Icon/Assets.car.source-sha256
echo "Wrote Icon/Assets.car and Icon/Assets.car.source-sha256 with actool $HAVE. Commit both."
