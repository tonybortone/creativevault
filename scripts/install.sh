#!/bin/sh
# Installs CreativeVault on this Mac from its latest GitHub release:
#
#   curl -fsSL https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh | sh
#
# In order, it:
#   1. checks that this is a Mac with macOS 14 or later;
#   2. asks GitHub for the latest release (or CREATIVEVAULT_VERSION);
#   3. downloads the Mac zip and SHA256SUMS.txt with curl, and checks the zip against its checksum;
#   4. checks the app's signature;
#   5. quits CreativeVault if it is running from the folder it installs to;
#   6. puts CreativeVault.app there, in /Applications, keeping the older copy until the new one is in place;
#   7. opens it, so its setup starts (setup adds the Chrome extension).
# It never uses sudo and changes nothing else on the Mac. Read it before you run it: it is short on purpose.
#
# Why the app then opens with no warning: CreativeVault is signed ad hoc and not notarised by Apple, so macOS stops
# its first open when a browser downloaded it, because browsers mark their downloads as quarantined. curl does not, so
# the installed app opens as an app built on this Mac would. The checksum makes sure the zip is the one the release
# published, and the signature check that nothing in the app changed since it was signed.
#
# Settings, for a different place or for testing:
#   CREATIVEVAULT_INSTALL_DIR   where the app goes (default /Applications)
#   CREATIVEVAULT_VERSION       a release tag such as v0.1.1 (default: the latest release)
#   CREATIVEVAULT_NO_OPEN=1     install without opening the app
#
# Everything runs inside main, called on the last line: piped into sh, the whole script is read before anything runs.

main() {
  set -eu

  REPO="tonybortone/creativevault"
  BUNDLE_ID="com.designcheer.creativevault"
  DEST="${CREATIVEVAULT_INSTALL_DIR:-/Applications}"
  APP="$DEST/CreativeVault.app"

  say() { printf '%s\n' "$*"; }
  fail() {
    printf 'CreativeVault was not installed: %s\n' "$*" >&2
    exit 1
  }

  # 1. This Mac.
  [ "$(uname -s)" = "Darwin" ] || fail "this installer is for macOS."
  version=$(sw_vers -productVersion)
  major=${version%%.*}
  [ "$major" -ge 14 ] 2>/dev/null || fail "CreativeVault needs macOS 14 or later, and this Mac has macOS $version."
  for tool in curl shasum ditto codesign; do
    command -v "$tool" >/dev/null 2>&1 || fail "$tool is missing on this Mac."
  done

  # 2. The release.
  if [ -n "${CREATIVEVAULT_VERSION:-}" ]; then
    api="https://api.github.com/repos/$REPO/releases/tags/$CREATIVEVAULT_VERSION"
  else
    api="https://api.github.com/repos/$REPO/releases/latest"
  fi
  if ! json=$(curl -fsSL -H "Accept: application/vnd.github+json" "$api" </dev/null 2>/dev/null); then
    [ -n "${CREATIVEVAULT_VERSION:-}" ] && fail "GitHub has no release $CREATIVEVAULT_VERSION, or did not answer."
    fail "GitHub did not answer. Check the connection, then run the command again."
  fi
  field() { printf '%s\n' "$json" | grep -o "\"$1\": *\"[^\"]*$2\"" | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/'; }
  tag=$(field tag_name "")
  zip_url=$(field browser_download_url "-mac\.zip")
  sums_url=$(field browser_download_url "/SHA256SUMS\.txt")
  [ -n "$tag" ] && [ -n "$zip_url" ] && [ -n "$sums_url" ] || fail "the release has no Mac zip or no checksums."

  # 3. Download and check.
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/creativevault-install.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  zip_name=${zip_url##*/}
  say "Downloading CreativeVault $tag from GitHub..."
  curl -fsSL "$zip_url" -o "$tmp/$zip_name" </dev/null || fail "the download did not finish."
  curl -fsSL "$sums_url" -o "$tmp/SHA256SUMS.txt" </dev/null || fail "the checksums did not download."
  expected=$(awk -v name="$zip_name" '$2 == name || $2 == "*" name { print $1 }' "$tmp/SHA256SUMS.txt")
  actual=$(shasum -a 256 "$tmp/$zip_name" | awk '{ print $1 }')
  [ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "the download does not match the release's checksum."
  say "Checksum verified."

  # 4. Unpack and check the signature.
  ditto -x -k "$tmp/$zip_name" "$tmp/unpacked" </dev/null || fail "the zip could not be opened."
  new="$tmp/unpacked/CreativeVault.app"
  [ -d "$new" ] || fail "the zip holds no CreativeVault.app."
  codesign --verify --deep --strict "$new" </dev/null 2>/dev/null || fail "the app's signature does not verify."

  # 5. Quit a copy running from that place, so it can be replaced.
  mkdir -p "$DEST" 2>/dev/null || fail "$DEST cannot be created."
  [ -w "$DEST" ] || fail "this account cannot write to $DEST. Set CREATIVEVAULT_INSTALL_DIR to a folder it can write to, such as \$HOME/Applications."
  if pgrep -f "$APP/Contents/MacOS/CreativeVault" >/dev/null 2>&1; then
    say "Quitting CreativeVault, to replace it..."
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" </dev/null >/dev/null 2>&1 || true
    tries=0
    while pgrep -f "$APP/Contents/MacOS/CreativeVault" >/dev/null 2>&1; do
      tries=$((tries + 1))
      [ "$tries" -le 20 ] || fail "CreativeVault is still open. Quit it, then run the command again."
      sleep 0.5
    done
  fi

  # 6. Put it in place. The older copy waits in the temporary folder until the new one is there, and comes back if
  # copying fails.
  if [ -e "$APP" ]; then
    mv "$APP" "$tmp/previous.app" || fail "the older copy in $DEST could not be moved aside."
  fi
  if ! ditto "$new" "$APP" </dev/null; then
    rm -rf "$APP"
    [ -e "$tmp/previous.app" ] && mv "$tmp/previous.app" "$APP"
    fail "the app could not be copied to $DEST."
  fi
  xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
  say "CreativeVault $tag is in $DEST."

  # 7. Open it.
  if [ "${CREATIVEVAULT_NO_OPEN:-}" != "1" ]; then
    open "$APP" </dev/null || fail "the app is installed but did not open. Open it from $DEST."
    say "CreativeVault is opening. Its setup adds the Chrome extension."
  fi
}

main "$@"
