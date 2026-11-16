#!/bin/bash
# Step 3: gives each save its title and folder from targets.json with the app's own Rename and Move to
# (LandingClaimsTests/prepare in apps/mac, skipped everywhere but here).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
cd "$HERE/../../mac"
CREATIVEVAULT_LANDING_PREPARE=1 \
CREATIVEVAULT_LANDING_LIBRARY="$CREATIVEVAULT_LIBRARY" \
CREATIVEVAULT_LANDING_TARGETS="$CV/targets.saved.json" \
  swift test --filter 'LandingClaimsTests/prepare'
check_real_untouched
