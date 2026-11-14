#!/bin/sh
# Fails when a packaged CreativeVault.app is an owner build. The distribution build must
# never be one: an owner build is licensed with no save limit.
#
#   scripts/check-not-owner.sh <path/to/CreativeVault.app>
set -eu

APP="$1"
EDITION="$("$APP/Contents/MacOS/creativevault-host" --version)"
case "$EDITION" in
    *"owner build"*)
        echo "error: $APP is an owner build (CREATIVEVAULT_OWNER). It must not be distributed." >&2
        exit 1
        ;;
    *"standard build"*)
        ;;
    *)
        echo "error: could not tell which build $APP is: $EDITION" >&2
        exit 1
        ;;
esac
