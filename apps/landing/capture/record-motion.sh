#!/bin/bash
# Step 6b: records the real Motion › Record of the DesignCheer ticker for the Animations tab (record-motion.mjs),
# then encodes it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
check_real_untouched
# Start the debug host once before Chrome does. The first start of a new build can take several seconds while macOS
# checks it, longer than the extension waits for its first ping (4 s).
"${CV_HOST:-$HERE/../../mac/.build/debug/creativevault-host}" --version </dev/null >/dev/null
node "$HERE/record-motion.mjs"
check_real_untouched
"$HERE/encode.sh" motion kind-animation
