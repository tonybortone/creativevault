#!/bin/sh
# Fails unless a packaged CreativeVault.app is fit to distribute:
#   - neither the app nor the Chrome host is an owner build (CREATIVEVAULT_OWNER), and
#   - both are universal (arm64 and x86_64), since the app supports every Mac on macOS 14, and
#   - it carries the app icon: Info.plist names AppIcon, AppIcon.icns is whole, and Assets.car holds
#     the AppIcon icon stack and the images for macOS 14 and 15, and
#   - it carries Phosphor Icons' MIT notice (Resources/Phosphor-LICENSE.txt), and
#   - its Polar settings may ship: the app and the host print the same word after "polar", Info.plist
#     agrees, a sandbox build passes only with ALLOW_SANDBOX=1, REQUIRE_PAYMENTS=1 asks for production
#     with a real organization id (polar_ok), and no Polar access token is inside.
#
#   scripts/check-distribution.sh <path/to/CreativeVault.app>
#   ALLOW_SINGLE_ARCH=1 scripts/check-distribution.sh <app>    local builds only
#   ALLOW_NO_ASSET_CATALOG=1 scripts/check-distribution.sh <app>    local builds only, before Icon/Assets.car exists
#   ALLOW_SANDBOX=1 scripts/check-distribution.sh <app>        Polar sandbox test builds only (make-app.sh sets it)
#   REQUIRE_PAYMENTS=1 scripts/check-distribution.sh <app>     CI, once Config/polar-production.env is filled
#   scripts/check-distribution.sh --self-test                  checks the architecture and Polar rules themselves
set -eu

# True when the space separated list $1 holds both arm64 and x86_64, in any order.
is_universal() {
    case " $1 " in *" arm64 "*) ;; *) return 1 ;; esac
    case " $1 " in *" x86_64 "*) ;; *) return 1 ;; esac
}

# True when $1 is a UUID.
is_uuid() {
    printf '%s\n' "$1" | grep -Eq '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$'
}

# polar_ok <printed word> <organization id> <REQUIRE_PAYMENTS> <ALLOW_SANDBOX>: true when a build
# whose binaries print "polar <word>" may ship. Only 1 counts as set.
#   off: no Polar account yet, nothing unlocks. Fine until payments are required.
#   production: fine; with REQUIRE_PAYMENTS=1 only with a real organization id.
#   sandbox: a test build. Only with ALLOW_SANDBOX=1, never with REQUIRE_PAYMENTS=1.
polar_ok() {
    case "$1" in
        off) [ "$3" != "1" ] ;;
        production) [ "$3" != "1" ] || is_uuid "$2" ;;
        sandbox) [ "$3" != "1" ] && [ "$4" = "1" ] ;;
        *) return 1 ;;
    esac
}

# The word after "polar " at the end of a --version or --build-info line, or nothing.
polar_word() {
    printf '%s\n' "$1" | sed -n 's/.*, polar \([a-z]*\)$/\1/p'
}

# polar_words_agree <host word> <app word>: both binaries printed a word, and the same one.
polar_words_agree() {
    [ -n "$1" ] && [ "$1" = "$2" ]
}

# lipo prints the architectures in no fixed order: both orders must pass, anything less must not.
# Every row of the Polar table must give its result.
self_test() {
    for LIST in "arm64 x86_64" "x86_64 arm64" "x86_64  arm64"; do
        is_universal "$LIST" || { echo "error: self test: \"$LIST\" should count as universal" >&2; return 1; }
    done
    for LIST in "arm64" "x86_64" "arm64e x86_64h" ""; do
        if is_universal "$LIST"; then echo "error: self test: \"$LIST\" should not count as universal" >&2; return 1; fi
    done
    # Printed word, organization id, REQUIRE_PAYMENTS, ALLOW_SANDBOX, result. "-" is empty.
    while read -r WORD ORG REQUIRE ALLOW WANT; do
        [ "$WORD" = "-" ] && WORD=""
        [ "$ORG" = "-" ] && ORG=""
        [ "$REQUIRE" = "-" ] && REQUIRE=""
        [ "$ALLOW" = "-" ] && ALLOW=""
        if polar_ok "$WORD" "$ORG" "$REQUIRE" "$ALLOW"; then GOT=pass; else GOT=fail; fi
        if [ "$GOT" != "$WANT" ]; then
            echo "error: self test: polar ${WORD:-(nothing)}, organization ${ORG:-(empty)}, REQUIRE_PAYMENTS=${REQUIRE:-unset}, ALLOW_SANDBOX=${ALLOW:-unset} should $WANT" >&2
            return 1
        fi
    done <<'ROWS'
off - - - pass
off - - 1 pass
off - - 0 pass
production - - - pass
production - - 1 pass
production 00000000-0000-4000-8000-000000000001 - - pass
sandbox 00000000-0000-4000-8000-000000000001 - 1 pass
sandbox 00000000-0000-4000-8000-000000000001 - - fail
sandbox 00000000-0000-4000-8000-000000000001 - 0 fail
off - 1 - fail
off - 1 1 fail
sandbox 00000000-0000-4000-8000-000000000001 1 - fail
sandbox 00000000-0000-4000-8000-000000000001 1 1 fail
production 00000000-0000-4000-8000-000000000001 1 - pass
production 00000000-0000-4000-8000-000000000001 1 1 pass
production - 1 - fail
production 00000000-0000-4000-8000-00000000000 1 - fail
production not-a-uuid 1 - fail
- - - - fail
banana - - 1 fail
ROWS
    for PAIR in "off off" "production production" "sandbox sandbox"; do
        # shellcheck disable=SC2086
        polar_words_agree $PAIR || { echo "error: self test: \"$PAIR\" should agree" >&2; return 1; }
    done
    for PAIR in "production off" "off sandbox" "sandbox production" "- -"; do
        HOST_WORD="${PAIR% *}"; APP_WORD="${PAIR#* }"
        [ "$HOST_WORD" = "-" ] && HOST_WORD=""
        [ "$APP_WORD" = "-" ] && APP_WORD=""
        if polar_words_agree "$HOST_WORD" "$APP_WORD"; then echo "error: self test: \"$PAIR\" printed by the two binaries should fail" >&2; return 1; fi
    done
    for LINE in "creativevault-host, protocol 1, standard build, polar off:off" \
        "CreativeVault, standard build, polar production:production" \
        "CreativeVault, owner build, this Mac, polar sandbox:sandbox" \
        "CreativeVault, standard build:"; do
        WANT="${LINE##*:}"
        GOT="$(polar_word "${LINE%:*}")"
        [ "$GOT" = "$WANT" ] || { echo "error: self test: \"${LINE%:*}\" should give \"$WANT\", got \"$GOT\"" >&2; return 1; }
    done
}

if [ "${1:-}" = "--self-test" ]; then
    self_test && echo "self test passed"
    exit $?
fi
self_test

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

# True when assetutil's JSON lists a top level asset of type $2 named AppIcon.
has_app_icon() {
    awk -v want="$2" '/^    "AssetType" :/ { type = $0 } /^    "Name" : "AppIcon",/ { if (index(type, "\"" want "\"")) found = 1 } END { exit found ? 0 : 1 }' "$1"
}

check_icon() {
    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    for KEY in CFBundleIconFile CFBundleIconName; do
        VALUE="$(/usr/libexec/PlistBuddy -c "Print :$KEY" "$APP/Contents/Info.plist" 2>/dev/null || true)"
        if [ "$VALUE" != "AppIcon" ]; then
            echo "error: $APP has no $KEY of AppIcon in its Info.plist (has: ${VALUE:-nothing}). Build it with scripts/make-app.sh." >&2
            STATUS=1
        fi
    done
    ICNS="$APP/Contents/Resources/AppIcon.icns"
    if [ ! -f "$ICNS" ]; then
        echo "error: $APP has no AppIcon.icns, so Macs that cannot read Assets.car show a generic icon. Build it with scripts/make-app.sh." >&2
        STATUS=1
    elif ! iconutil -c iconset "$ICNS" -o "$TMP/AppIcon.iconset" 2>/dev/null \
        || [ ! -f "$TMP/AppIcon.iconset/icon_16x16.png" ] || [ ! -f "$TMP/AppIcon.iconset/icon_512x512@2x.png" ]; then
        echo "error: AppIcon.icns in $APP is damaged or lacks its 16 or 1024 px image. Export it again with packages/tokens/assets/icon/make-icon.sh." >&2
        STATUS=1
    fi
    CAR="$APP/Contents/Resources/Assets.car"
    if [ -f "$CAR" ]; then
        assetutil --info "$CAR" > "$TMP/car.json" 2>/dev/null || true
        if ! has_app_icon "$TMP/car.json" IconImageStack; then
            echo "error: Assets.car in $APP has no AppIcon icon stack, so macOS 26 cannot draw the icon. Compile it again with scripts/compile-icon.sh." >&2
            STATUS=1
        fi
        if ! has_app_icon "$TMP/car.json" "Icon Image"; then
            echo "error: Assets.car in $APP has no AppIcon images for macOS 14 and 15. Compile it again with scripts/compile-icon.sh, which targets macOS 14." >&2
            STATUS=1
        fi
    elif [ "${ALLOW_NO_ASSET_CATALOG:-0}" != "1" ]; then
        echo "error: $APP has no Assets.car, so macOS 26 may show the icon inside a grey tile. Commit apps/mac/Icon/Assets.car (from scripts/compile-icon.sh or the AppIcon-Assets artifact) and build again." >&2
        STATUS=1
    fi
}

# Polar: both binaries read the same Info.plist, so they must print the same word, and the plist
# must name the same environment. Access tokens (Polar's prefixes polar_oat_, polar_pat_ and
# polar_at_) never ship in a binary or the plist.
check_polar() {
    PLIST="$APP/Contents/Info.plist"
    for FILE in "$APP/Contents/MacOS/CreativeVault" "$APP/Contents/MacOS/creativevault-host" "$PLIST"; do
        if strings -a "$FILE" | grep -Eq 'polar_(oat|pat|at)_'; then
            echo "error: $FILE holds a Polar access token. Tokens never ship: remove it and build again." >&2
            STATUS=1
        fi
    done
    HOST_WORD="$(polar_word "$1")"
    APP_WORD="$(polar_word "$2")"
    if ! polar_words_agree "$HOST_WORD" "$APP_WORD"; then
        echo "error: the app and the Chrome host in $APP print different Polar settings (host: polar ${HOST_WORD:-nothing}, app: polar ${APP_WORD:-nothing}). Build it with scripts/make-app.sh." >&2
        STATUS=1
        return 0
    fi
    if [ "$HOST_WORD" != "off" ]; then
        PLIST_ENV="$(/usr/libexec/PlistBuddy -c "Print :CVPolarEnvironment" "$PLIST" 2>/dev/null || true)"
        if [ "$PLIST_ENV" != "$HOST_WORD" ]; then
            echo "error: $APP prints polar $HOST_WORD but its Info.plist says CVPolarEnvironment ${PLIST_ENV:-nothing}. Build it with scripts/make-app.sh." >&2
            STATUS=1
        fi
    fi
    ORG="$(/usr/libexec/PlistBuddy -c "Print :CVPolarOrganizationID" "$PLIST" 2>/dev/null || true)"
    if ! polar_ok "$HOST_WORD" "$ORG" "${REQUIRE_PAYMENTS:-}" "${ALLOW_SANDBOX:-}"; then
        case "$HOST_WORD" in
            off) echo "error: $APP has no Polar settings (polar off), and REQUIRE_PAYMENTS=1 asks for them. Fill apps/mac/Config/polar-production.env and build again." >&2 ;;
            sandbox) echo "error: $APP is a Polar sandbox build, which never ships. Build it with scripts/make-app.sh release." >&2 ;;
            production) echo "error: $APP has no valid Polar organization id (CVPolarOrganizationID: ${ORG:-empty}), and REQUIRE_PAYMENTS=1 asks for one. Fix apps/mac/Config/polar-production.env and build again." >&2 ;;
            *) echo "error: could not tell the Polar settings of $APP (polar $HOST_WORD)." >&2 ;;
        esac
        STATUS=1
    fi
}

HOST_INFO="$("$APP/Contents/MacOS/creativevault-host" --version)"
APP_INFO="$("$APP/Contents/MacOS/CreativeVault" --build-info)"
check_edition "creativevault-host" "$HOST_INFO"
check_edition "CreativeVault" "$APP_INFO"
check_polar "$HOST_INFO" "$APP_INFO"

if [ "${ALLOW_SINGLE_ARCH:-0}" != "1" ]; then
    for BINARY in CreativeVault creativevault-host; do
        ARCHS="$(lipo -archs "$APP/Contents/MacOS/$BINARY" | xargs)"
        if ! is_universal "$ARCHS"; then
            echo "error: $BINARY in $APP is not universal (has: $ARCHS). Build with scripts/make-app.sh release." >&2
            STATUS=1
        fi
    done
fi

check_icon

# The app draws Phosphor Icons, whose MIT licence asks for its notice in every copy.
NOTICE="$APP/Contents/Resources/Phosphor-LICENSE.txt"
if [ ! -f "$NOTICE" ] || ! grep -q "MIT License" "$NOTICE" || ! grep -q "Phosphor Icons" "$NOTICE"; then
    echo "error: $APP lacks Phosphor Icons' MIT notice (Resources/Phosphor-LICENSE.txt). Build it with scripts/make-app.sh." >&2
    STATUS=1
fi

if [ "$STATUS" -eq 0 ]; then echo "$APP is fit to distribute"; fi
exit "$STATUS"
