#!/bin/bash
# Step 5: what the real search finds for each candidate in claims.json, and the hero's Copy for AI lines
# (LandingClaimsTests/claims). Needs the derived records the app wrote in shoot-app.sh. Writes $CV/claims.result.json.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
cd "$HERE/../../mac"
CREATIVEVAULT_LANDING_LIBRARY="$CREATIVEVAULT_LIBRARY" \
CREATIVEVAULT_LANDING_TARGETS="$CV/targets.saved.json" \
CREATIVEVAULT_LANDING_RESULT="$CV/claims.result.json" \
  swift test --filter 'LandingClaimsTests/claims'
check_real_untouched
