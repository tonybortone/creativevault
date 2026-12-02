#!/bin/bash
# The fence of the landing capture. Every capture script sources this file first; the .mjs scripts also call
# assertFenced() from fence.mjs. It stops the run (exit 64) unless every folder the run writes to is inside one
# temporary folder, $CV, made by seed.sh, and none of them is or holds the real library, the real support folder,
# iCloud Drive or Chrome's data. So the capture never touches the real library or Chrome.
#
#   CV            $TMPDIR/cv-landing.*, printed by seed.sh. $CV/env holds the rest.
#   CREATIVEVAULT_LIBRARY, CREATIVEVAULT_SUPPORT_DIR, CREATIVEVAULT_HOME
#                 the captured library, the debug app's support folder and the home it writes its Chrome host
#                 manifest into (debug builds only read these).
#   CV_LIBRARY_REC, CV_SUPPORT_REC
#                 the library and support folder of the recorded pick, so the recording adds no save to the
#                 captured library.
#
# It also defines check_real_untouched (the real host manifest and config.json are unchanged since seed.sh) and
# cv_derived_dir (where the app writes its derived records for the captured library).

cv_fence_fail() {
  echo "capture fence: $*" >&2
  exit 64
}

# The real path of a path that may not exist yet. python3 -I: no user site packages, no local modules.
cv_real() {
  python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

[ -n "${CV:-}" ] || cv_fence_fail "CV is not set. Run capture/seed.sh and export the CV it prints."
CV_TMP_REAL=$(cv_real "${TMPDIR:-/tmp}")
CV_REAL=$(cv_real "$CV")
case "$CV_REAL" in
  "$CV_TMP_REAL"/cv-landing.*) ;;
  *) cv_fence_fail "CV ($CV_REAL) must be a folder named cv-landing.* right inside $CV_TMP_REAL." ;;
esac
case "${CV_REAL#"$CV_TMP_REAL"/}" in
  */*) cv_fence_fail "CV ($CV_REAL) must be right inside $CV_TMP_REAL, not deeper." ;;
esac
[ -f "$CV/env" ] || cv_fence_fail "$CV/env is missing. Run capture/seed.sh."
# shellcheck source=/dev/null
. "$CV/env"

CV_HOME_REAL=$(cv_real "$HOME")
CV_FORBIDDEN=(
  "$CV_HOME_REAL/CreativeVault"
  "$CV_HOME_REAL/Library/Mobile Documents"
  "$CV_HOME_REAL/Library/Application Support/CreativeVault"
  "$CV_HOME_REAL/Library/Application Support/Google"
  "$CV_HOME_REAL/Library/Application Support/Chromium"
)
for bad in "${CV_FORBIDDEN[@]}"; do
  case "$CV_REAL/" in "$bad"/*) cv_fence_fail "CV ($CV_REAL) is inside $bad." ;; esac
done

for name in CREATIVEVAULT_LIBRARY CREATIVEVAULT_SUPPORT_DIR CREATIVEVAULT_HOME CV_LIBRARY_REC CV_SUPPORT_REC; do
  value="${!name:-}"
  [ -n "$value" ] || cv_fence_fail "$name is not set or empty."
  real=$(cv_real "$value")
  case "$real/" in
    "$CV_REAL"/?*) ;;
    *) cv_fence_fail "$name ($real) is not inside $CV_REAL." ;;
  esac
  for bad in "${CV_FORBIDDEN[@]}"; do
    case "$real/" in "$bad"/*) cv_fence_fail "$name ($real) is inside $bad." ;; esac
    case "$bad/" in "$real"/*) cv_fence_fail "$name ($real) holds $bad." ;; esac
  done
done
export CV CREATIVEVAULT_LIBRARY CREATIVEVAULT_SUPPORT_DIR CREATIVEVAULT_HOME CV_LIBRARY_REC CV_SUPPORT_REC

CV_REAL_HOST_MANIFEST="$CV_HOME_REAL/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.designcheer.creativevault.json"
CV_REAL_CONFIG="$CV_HOME_REAL/Library/Application Support/CreativeVault/config.json"

cv_mtime() {
  if [ -e "$1" ]; then stat -f %m "$1"; else echo absent; fi
}

# Stops the run if the real host manifest or the real config.json changed since seed.sh recorded them.
check_real_untouched() {
  [ "$(cv_mtime "$CV_REAL_HOST_MANIFEST")" = "${CV_SEEN_HOST_MANIFEST:-}" ] || cv_fence_fail "The real Chrome host manifest changed: $CV_REAL_HOST_MANIFEST"
  [ "$(cv_mtime "$CV_REAL_CONFIG")" = "${CV_SEEN_CONFIG:-}" ] || cv_fence_fail "The real config.json changed: $CV_REAL_CONFIG"
}

# Where the app keeps the derived records of the captured library (LibraryStore.cacheURL/derived).
# The app keeps a library's derived records in the support folder (AppPaths.libraryCacheDirectory:
# support/Libraries/<id>/derived); older builds kept them in the library itself. Prints the first that exists, else the
# support folder's Libraries folder, which holds nothing yet (the app makes the folder on its first record).
cv_derived_dir() {
  local found
  found=$(ls -d "$CREATIVEVAULT_SUPPORT_DIR"/Libraries/*/derived 2>/dev/null | head -1 || true)
  if [ -n "$found" ]; then
    echo "$found"
  elif [ -d "$CREATIVEVAULT_LIBRARY/.creativevault/derived" ]; then
    echo "$CREATIVEVAULT_LIBRARY/.creativevault/derived"
  else
    echo "$CREATIVEVAULT_SUPPORT_DIR/Libraries"
  fi
}
