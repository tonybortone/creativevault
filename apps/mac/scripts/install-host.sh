#!/bin/sh
# Installs the native messaging host com.designcheer.creativevault for this user.
#
#   scripts/install-host.sh                 the ids the app lets in: the unpacked extension (apps/extension),
#                                           and the Chrome Web Store copy once it exists (HostInstaller.extensionIDs)
#   scripts/install-host.sh <id> [<id> …]   these extension ids instead
#
# Copies a release build of creativevault-host to ~/Library/Application Support/CreativeVault/bin
# and writes the host manifest into Chrome's NativeMessagingHosts folder (and into that of every
# other browser in ChromiumBrowser.all whose folder exists). Restart the browser afterwards.
set -eu

cd "$(dirname "$0")/.."

swift build -c release --product creativevault-host
BIN="$(swift build -c release --show-bin-path)/creativevault-host"
DEST="$HOME/Library/Application Support/CreativeVault/bin"
mkdir -p "$DEST"
cp "$BIN" "$DEST/creativevault-host"
"$DEST/creativevault-host" --install "$@"
