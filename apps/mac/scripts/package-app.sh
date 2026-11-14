#!/bin/sh
# Wraps a SwiftPM bin folder in an unsigned CreativeVault.app, with the Chrome host inside.
#
#   scripts/package-app.sh <bin folder> <path/to/CreativeVault.app>
#
# Used by make-app.sh (distribution) and install-owner.sh (owner build).
set -eu

BIN="$1"
APP="$2"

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
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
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
