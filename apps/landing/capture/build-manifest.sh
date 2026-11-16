#!/bin/bash
# Step 7: lib/captured.json and every captured asset, from the run's own files (build-manifest.mjs).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
node "$HERE/build-manifest.mjs"
