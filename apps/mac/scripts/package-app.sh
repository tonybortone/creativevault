#!/bin/sh
# Wraps a SwiftPM bin folder in an unsigned CreativeVault.app, with the Chrome host, the app icon
# and the third party notices inside, and the public Polar settings in Info.plist.
#
#   scripts/package-app.sh <bin folder> <path/to/CreativeVault.app>
#   POLAR_ENV=sandbox scripts/package-app.sh <bin folder> <app>    Polar's sandbox (test builds only)
#
# Used by make-app.sh (distribution) and install-owner.sh (owner build).
set -eu

BIN="$1"
APP="$2"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# Polar settings: public values only (an organization id and two links), from
# Config/polar-$POLAR_ENV.env. The file is read line by line, never sourced, and every value must
# be made of plain URL characters, so nothing needs escaping. Empty values mean no Polar account
# yet: the app prints "polar off" and nothing unlocks.
POLAR_ENV="${POLAR_ENV:-production}"
case "$POLAR_ENV" in
    production|sandbox) ;;
    *) echo "error: POLAR_ENV must be production or sandbox (got: $POLAR_ENV)" >&2; exit 1 ;;
esac
POLAR_FILE="$SCRIPT_DIR/../Config/polar-$POLAR_ENV.env"
if [ ! -f "$POLAR_FILE" ]; then
    echo "error: $POLAR_FILE is missing" >&2
    exit 1
fi
polar_value() {
    if [ "$(grep -c "^$1=" "$POLAR_FILE")" -gt 1 ]; then
        echo "error: $1 appears more than once in $POLAR_FILE" >&2
        exit 1
    fi
    VALUE="$(sed -n "s/^$1=//p" "$POLAR_FILE")"
    if ! printf '%s\n' "$VALUE" | grep -Eq '^[A-Za-z0-9:/._?=&%-]*$'; then
        echo "error: $1 in $POLAR_FILE has characters a link or an id never has" >&2
        exit 1
    fi
    printf '%s' "$VALUE"
}
POLAR_ORGANIZATION_ID="$(polar_value POLAR_ORGANIZATION_ID)"
POLAR_PORTAL_URL="$(polar_value POLAR_PORTAL_URL)"
POLAR_CHECKOUT_URL="$(polar_value POLAR_CHECKOUT_URL)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CreativeVault" "$APP/Contents/MacOS/CreativeVault"
cp "$BIN/creativevault-host" "$APP/Contents/MacOS/creativevault-host"
if [ -d "$BIN/CreativeVault_CreativeVault.bundle" ]; then
    cp -R "$BIN/CreativeVault_CreativeVault.bundle" "$APP/Contents/Resources/"
fi

# The Chrome extension rides inside the app until the Chrome Web Store listing exists; setup
# copies it to Application Support for the person to load. EXTENSION_DIST overrides where the
# built extension is (default apps/extension/dist). Its manifest must keep its key, which
# fixes the extension id the host manifest allows.
EXTENSION_DIST="${EXTENSION_DIST:-$SCRIPT_DIR/../../extension/dist}"
if [ -f "$EXTENSION_DIST/manifest.json" ]; then
    if ! grep -q '"key"' "$EXTENSION_DIST/manifest.json"; then
        echo "error: $EXTENSION_DIST/manifest.json has no key, so the extension id would change" >&2
        exit 1
    fi
    cp -R "$EXTENSION_DIST" "$APP/Contents/Resources/Chrome Extension"
else
    echo "warning: no built extension at $EXTENSION_DIST; packaged without it (npm run build in apps/extension)" >&2
fi

# App icon. Assets.car is Icon/AppIcon.icon compiled by scripts/compile-icon.sh: the icon stack for
# macOS 26 and later and the images actool generates for macOS 14 and 15. AppIcon.icns is read only
# when a bundle has no Assets.car.
ICON_DIR="$SCRIPT_DIR/../Icon"
if [ -f "$ICON_DIR/Assets.car" ]; then
    cp "$ICON_DIR/Assets.car" "$APP/Contents/Resources/Assets.car"
else
    echo "warning: no Icon/Assets.car yet, so macOS 26 may show AppIcon.icns inside a grey tile (scripts/compile-icon.sh)" >&2
fi
cp "$ICON_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Third party notices: the MIT licence of Phosphor Icons, whose path data the app draws.
cp "$SCRIPT_DIR/../ThirdParty/phosphor/LICENSE" "$APP/Contents/Resources/Phosphor-LICENSE.txt"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>CreativeVault</string>
    <key>CFBundleDisplayName</key><string>CreativeVault</string>
    <key>CFBundleIdentifier</key><string>com.designcheer.creativevault</string>
    <key>CFBundleExecutable</key><string>CreativeVault</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.graphics-design</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>DesignCheer</string>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>com.designcheer.creativevault.save</string>
            <key>UTTypeDescription</key><string>CreativeVault save</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string></array>
        </dict>
    </array>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>com.designcheer.creativevault</string>
            <key>CFBundleURLSchemes</key><array><string>creativevault</string></array>
            <key>CFBundleTypeRole</key><string>Viewer</string>
        </dict>
    </array>
</dict>
</plist>
PLIST

# The Polar keys, after the quoted heredoc so it keeps fixed values only. PolarConfig reads them.
PLIST_FILE="$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CVPolarEnvironment string $POLAR_ENV" "$PLIST_FILE"
/usr/libexec/PlistBuddy -c "Add :CVPolarOrganizationID string $POLAR_ORGANIZATION_ID" "$PLIST_FILE"
/usr/libexec/PlistBuddy -c "Add :CVPolarPortalURL string $POLAR_PORTAL_URL" "$PLIST_FILE"
/usr/libexec/PlistBuddy -c "Add :CVPolarCheckoutURL string $POLAR_CHECKOUT_URL" "$PLIST_FILE"
