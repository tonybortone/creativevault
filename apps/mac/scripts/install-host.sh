#!/bin/sh
# Installs the Chrome native messaging host com.designcheer.creativevault for this user.
#
#   scripts/install-host.sh                 the unpacked dev extension (apps/extension)
#   scripts/install-host.sh <id> [<id> …]   other extension ids, for example the Web Store build
#
# Copies a release build of creativevault-host to ~/Library/Application Support/CreativeVault/bin
# and writes the host manifest into Chrome's NativeMessagingHosts folder (and those of other
# Chromium browsers that are installed). Restart Chrome afterwards.
set -eu

cd "$(dirname "$0")/.."
DEV_EXTENSION_ID="mlpepodlbdlfobmbcnfmamochhhnohgg"
if [ "$#" -eq 0 ]; then set -- "$DEV_EXTENSION_ID"; fi

swift build -c release --product creativevault-host
BIN="$(swift build -c release --show-bin-path)/creativevault-host"
DEST="$HOME/Library/Application Support/CreativeVault/bin"
mkdir -p "$DEST"
cp "$BIN" "$DEST/creativevault-host"
"$DEST/creativevault-host" --install "$@"
