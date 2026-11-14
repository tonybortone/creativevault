#!/bin/sh
# Wraps the SwiftPM build in an unsigned CreativeVault.app, until an Xcode project
# takes over signing and notarisation.
#
#   scripts/make-app.sh            debug build  -> build/CreativeVault.app
#   scripts/make-app.sh release    release build
set -eu

cd "$(dirname "$0")/.."
CONFIG="${1:-debug}"

swift build -c "$CONFIG" --product CreativeVault
swift build -c "$CONFIG" --product creativevault-host
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/CreativeVault.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CreativeVault" "$APP/Contents/MacOS/CreativeVault"
cp "$BIN/creativevault-host" "$APP/Contents/MacOS/creativevault-host"
if [ -d "$BIN/CreativeVault_CreativeVault.bundle" ]; then
    cp -R "$BIN/CreativeVault_CreativeVault.bundle" "$APP/Contents/Resources/"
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
</dict>
</plist>
PLIST

echo "Built $APP"
