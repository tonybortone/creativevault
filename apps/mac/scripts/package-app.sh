#!/bin/sh
# Wraps a SwiftPM bin folder in an unsigned CreativeVault.app, with the Chrome host, the MCP helper,
# the app icon, the licence and the third party notices inside. make-app.sh and install-owner.sh sign it.
#
#   scripts/package-app.sh <bin folder> <path/to/CreativeVault.app>
#
# Used by make-app.sh (distribution) and install-owner.sh (the owner's own copy).
set -eu

BIN="$1"
APP="$2"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CreativeVault" "$APP/Contents/MacOS/CreativeVault"
cp "$BIN/creativevault-host" "$APP/Contents/MacOS/creativevault-host"
# The MCP helper AI apps start to read the library. Settings › AI apps points their settings at
# this file, next to the app's own executable.
cp "$BIN/creativevault-mcp" "$APP/Contents/MacOS/creativevault-mcp"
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

# The app's licence (GNU GPL, version 3 or later), which Settings › About opens, and the third party
# notices: all of them, and the MIT licence of Phosphor Icons, whose path data the app draws.
REPO_ROOT="$SCRIPT_DIR/../../.."
cp "$REPO_ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
cp "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"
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
    <key>CFBundleShortVersionString</key><string>0.1.2</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.graphics-design</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 DesignCheer. Free software under GPL-3.0-or-later.</string>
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
