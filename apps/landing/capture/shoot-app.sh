#!/bin/bash
# Step 4: pictures of the app. Runs the debug app on the captured library (temporary support folder, home and
# library) and takes one still of its own window with `screencapture -x -o -l <window id>`: never the full screen.
# The installed /Applications/CreativeVault.app, the real ~/CreativeVault and the real Chrome stay untouched; the
# debug app is stopped by its own process id only.
#
#   shoot-app.sh <name> [app flags...]    for example: shoot-app.sh hero-library --page all
#                                                      shoot-app.sh kind-colours --open <save id>
# The first run waits until the app has a derived record, with its text read, for every save (claims.sh needs them).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
NAME=$1
shift
APP="$HERE/../../mac/.build/debug/CreativeVault"
[ -x "$APP" ] || cv_fence_fail "No debug app at $APP. Run swift build in apps/mac."
check_real_untouched

env CREATIVEVAULT_SUPPORT_DIR="$CREATIVEVAULT_SUPPORT_DIR" CREATIVEVAULT_HOME="$CREATIVEVAULT_HOME" \
    CREATIVEVAULT_LIBRARY="$CREATIVEVAULT_LIBRARY" \
    "$APP" --library "$CREATIVEVAULT_LIBRARY" --window-size 1280x800 "$@" >"$CV/raw/app-$NAME.log" 2>&1 &
PID=$!
stop() { kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; }
trap stop EXIT
caffeinate -dimsu -w "$PID" &

# The app writes its host manifest into the temporary home, never the real one.
for _ in $(seq 1 40); do
  [ -f "$CREATIVEVAULT_HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json" ] && break
  sleep 0.25
done
check_real_untouched

WINDOW=""
for _ in $(seq 1 60); do
  WINDOW=$(osascript -l JavaScript "$HERE/window.js" "$PID" 2>/dev/null || true)
  [ -n "$WINDOW" ] && [ "$WINDOW" != "null" ] && break
  sleep 0.5
done
[ -n "$WINDOW" ] && [ "$WINDOW" != "null" ] || { echo "The debug app showed no window" >&2; exit 1; }
WID=$(python3 -I -c 'import json, sys; print(json.loads(sys.argv[1])["id"])' "$WINDOW")

# Every save gets a derived record with its text read (DerivedIndexer.update); an empty folder never passes.
SAVES=$(find "$CREATIVEVAULT_LIBRARY/spaces" -name save.json | wc -l | tr -d ' ')
for _ in $(seq 1 600); do
  # The folder appears with the app's first record, so it is looked up on every pass, and a missing folder counts
  # as no records (set -e and pipefail would otherwise end the script here without a word).
  DERIVED=$(cv_derived_dir)
  RECORDS=$( (find "$DERIVED" -name '*.json' 2>/dev/null || true) | wc -l | tr -d ' ')
  READ=$( (grep -l '"textRead" *: *true' "$DERIVED"/*.json 2>/dev/null || true) | wc -l | tr -d ' ')
  [ "$SAVES" -gt 0 ] && [ "$RECORDS" -ge "$SAVES" ] && [ "$READ" -ge "$SAVES" ] && break
  sleep 1
done
[ "$READ" -ge "$SAVES" ] || { echo "Derived records: $READ of $SAVES read" >&2; exit 1; }

# Let previews load and the window settle, then one still of the window alone, with no shadow and no sound.
sleep "${SETTLE:-3}"
screencapture -x -o -l"$WID" "$CV/raw/$NAME.png"
echo "$CV/raw/$NAME.png $(sips -g pixelWidth -g pixelHeight "$CV/raw/$NAME.png" | awk '/pixel/ {printf "%s ", $2}')"
stop
trap - EXIT
check_real_untouched
