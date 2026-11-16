#!/bin/bash
# Step 6: records the real pick of the DesignCheer hero for the Sections tab (record-pick.mjs), then encodes it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
check_real_untouched
node "$HERE/record-pick.mjs"
check_real_untouched
"$HERE/encode.sh"
