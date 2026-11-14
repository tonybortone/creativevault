#!/bin/sh
# Fails unless a packaged CreativeVault.app is fit to distribute:
#   - neither the app nor the Chrome host is an owner build (CREATIVEVAULT_OWNER), and
#   - both are universal (arm64 and x86_64), since the app supports every Mac on macOS 14.
#
#   scripts/check-distribution.sh <path/to/CreativeVault.app>
#   ALLOW_SINGLE_ARCH=1 scripts/check-distribution.sh <app>    local builds only
set -eu

APP="$1"
STATUS=0

check_edition() {
    NAME="$1"
    OUTPUT="$2"
    case "$OUTPUT" in
        *"owner build"*)
            echo "error: $NAME in $APP is an owner build (CREATIVEVAULT_OWNER). It must not be distributed." >&2
            STATUS=1
            ;;
        *"standard build"*)
            ;;
        *)
            echo "error: could not tell which build $NAME in $APP is: $OUTPUT" >&2
            STATUS=1
            ;;
    esac
}

check_edition "creativevault-host" "$("$APP/Contents/MacOS/creativevault-host" --version)"
check_edition "CreativeVault" "$("$APP/Contents/MacOS/CreativeVault" --build-info)"

if [ "${ALLOW_SINGLE_ARCH:-0}" != "1" ]; then
    for BINARY in CreativeVault creativevault-host; do
        ARCHS="$(lipo -archs "$APP/Contents/MacOS/$BINARY")"
        case " $ARCHS " in
            *" arm64 "*" x86_64 "* | *" x86_64 "*" arm64 "*) ;;
            *)
                echo "error: $BINARY in $APP is not universal (has: $ARCHS). Build with scripts/make-app.sh release." >&2
                STATUS=1
                ;;
        esac
    done
fi

if [ "$STATUS" -eq 0 ]; then echo "$APP is fit to distribute"; fi
exit "$STATUS"
