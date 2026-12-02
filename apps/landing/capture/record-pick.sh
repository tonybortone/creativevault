#!/bin/bash
# Step 6: records the real pick of the DesignCheer hero for the Sections tab (record-pick.mjs), then encodes it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
check_real_untouched
# Start the debug host once before Chrome does. The first start of a new build can take several seconds while macOS
# checks it, longer than the extension waits for its first ping (4 s), and the popup then says the app is not
# answering instead of Start capturing.
"${CV_HOST:-$HERE/../../mac/.build/debug/creativevault-host}" --version </dev/null >/dev/null
node "$HERE/record-pick.mjs"
check_real_untouched
"$HERE/encode.sh"
