#!/bin/bash
# Step 2: saves every target with the real extension into the captured library (save-targets.mjs).
# CAPTURE_ONLY=hero,fonts saves just those again; a target already in $CV/targets.saved.json is skipped otherwise.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
check_real_untouched
node "$HERE/save-targets.mjs"
check_real_untouched
