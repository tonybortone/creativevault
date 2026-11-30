#!/bin/bash
# Step 2: saves every target with the real extension into the captured library (save-targets.mjs).
# CAPTURE_ONLY=hero,fonts saves just those again; a target already in $CV/targets.saved.json is skipped otherwise.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
check_real_untouched
# Start the debug host once before Chrome does. The first start of a new build can take several seconds while macOS
# checks it, longer than the extension waits for its first ping (4 s), and the popup then says the app is not
# answering instead of Start capturing.
"${CV_HOST:-$HERE/../../mac/.build/debug/creativevault-host}" --version </dev/null >/dev/null
node "$HERE/save-targets.mjs"
check_real_untouched
