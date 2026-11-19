#!/bin/bash
# Step 0: stops with the reason unless everything the capture needs is here. Changes nothing.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
fail() { echo "preflight: $*" >&2; exit 1; }
FREE_GB=$(df -g / | awk 'NR == 2 {print $4}')
[ "$FREE_GB" -ge 6 ] || fail "only $FREE_GB GB free on /, the capture needs 6 GB"
for tool in ffmpeg magick cwebp node python3 swift screencapture osascript sips; do command -v "$tool" >/dev/null || fail "$tool is missing"; done
ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libx264 || fail "ffmpeg has no libx264"
ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libvpx-vp9 || fail "ffmpeg has no libvpx-vp9"
magick -list format | grep -q '^ *AVIF' || fail "ImageMagick cannot write AVIF"
[ -x "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" ] || [ -n "${CHROME_PATH:-}" ] || fail "Google Chrome is missing"
for bin in CreativeVault creativevault-host; do
  [ -x "$ROOT/apps/mac/.build/debug/$bin" ] || fail "no debug $bin: run swift build in apps/mac (debug builds read the CREATIVEVAULT_* overrides; release builds do not)"
done
[ -f "$ROOT/apps/extension/dist-test/manifest.json" ] || fail "no extension test build: npm run build:test in apps/extension"
[ -d "$ROOT/apps/extension/node_modules/@playwright/test" ] || fail "no @playwright/test: npm ci in apps/extension"
curl -sfI -m 15 https://designcheer.com/ >/dev/null || fail "designcheer.com cannot be reached"
echo "preflight: ready ($FREE_GB GB free)"
