#!/bin/bash
# Step 1 of the capture: a new temporary home for the run, and nothing else. Prints the CV to export.
#   $CV/library, $CV/support, $CV/home                the captured library, the debug app's support folder and home
#   $CV/library-rec, $CV/support-rec                  the recorded pick's own library and support folder
#   $CV/raw                                            raw stills, receipts and video frames (never in the repository)
# Both libraries start from the sample library's spaces and the heroes folder, without its saves (all of them
# third party samples with drawn previews) and without the Clients space, which would sit empty in the hero still.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
SAMPLE="$ROOT/apps/mac/Tests/CreativeVaultCoreTests/Fixtures/SampleLibrary"

CV=$(mktemp -d "${TMPDIR:-/tmp}/cv-landing.XXXXXX")
CV=$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$CV")
mkdir -p "$CV/home" "$CV/support" "$CV/support-rec" "$CV/raw"
for lib in library library-rec; do
  cp -R "$SAMPLE" "$CV/$lib"
  find "$CV/$lib/spaces" -name save.json -print0 | while IFS= read -r -d '' f; do rm -rf "$(dirname "$f")"; done
  rm -rf "$CV/$lib/spaces/clients"
done
printf '{"libraryPath":"%s","setupComplete":true,"theme":"dark","viewMode":"grid","cardSize":"medium"}\n' "$CV/library" > "$CV/support/config.json"
printf '{"libraryPath":"%s","setupComplete":true,"theme":"dark"}\n' "$CV/library-rec" > "$CV/support-rec/config.json"

mtime() { if [ -e "$1" ]; then stat -f %m "$1"; else echo absent; fi; }
REAL_HOME=$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$HOME")
cat > "$CV/env" <<EOF
CREATIVEVAULT_LIBRARY='$CV/library'
CREATIVEVAULT_SUPPORT_DIR='$CV/support'
CREATIVEVAULT_HOME='$CV/home'
CV_LIBRARY_REC='$CV/library-rec'
CV_SUPPORT_REC='$CV/support-rec'
CV_SEEN_HOST_MANIFEST='$(mtime "$REAL_HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json")'
CV_SEEN_CONFIG='$(mtime "$REAL_HOME/Library/Application Support/CreativeVault/config.json")'
EOF

# Check what was written with the fence itself.
export CV
# shellcheck source=env.sh
. "$HERE/env.sh"
echo "export CV='$CV'"
