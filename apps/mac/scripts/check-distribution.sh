#!/bin/sh
# Fails unless a packaged CreativeVault.app is fit to distribute:
#   - both the app and the Chrome host answer with their version, the one in Info.plist, and
#   - both are universal (arm64 and x86_64), since the app supports every Mac on macOS 14, and
#   - it carries the app icon: Info.plist names AppIcon, AppIcon.icns is whole, and Assets.car holds
#     the AppIcon icon stack and the images for macOS 14 and 15, and
#   - it carries Phosphor Icons' MIT notice (Resources/Phosphor-LICENSE.txt).
#
#   scripts/check-distribution.sh <path/to/CreativeVault.app>
#   ALLOW_SINGLE_ARCH=1 scripts/check-distribution.sh <app>    local builds only
#   ALLOW_NO_ASSET_CATALOG=1 scripts/check-distribution.sh <app>    local builds only, before Icon/Assets.car exists
#   scripts/check-distribution.sh --self-test                  checks the architecture and version rules themselves
set -eu

# True when the space separated list $1 holds both arm64 and x86_64, in any order.
is_universal() {
    case " $1 " in *" arm64 "*) ;; *) return 1 ;; esac
    case " $1 " in *" x86_64 "*) ;; *) return 1 ;; esac
}

# The version after "version " in the host's --version line, or nothing.
host_version() {
    printf '%s\n' "$1" | sed -n 's/^creativevault-host, protocol [0-9][0-9]*, version \([^ ,]*\)$/\1/p'
}

# The version in the app's --build-info line ("CreativeVault 0.1.0"), or nothing.
app_version() {
    printf '%s\n' "$1" | sed -n 's/^CreativeVault \([^ ,]*\)$/\1/p'
}

# lipo prints the architectures in no fixed order: both orders must pass, anything less must not.
# The version lines must give their version, and anything else nothing.
self_test() {
    for LIST in "arm64 x86_64" "x86_64 arm64" "x86_64  arm64"; do
        is_universal "$LIST" || { echo "error: self test: \"$LIST\" should count as universal" >&2; return 1; }
    done
    for LIST in "arm64" "x86_64" "arm64e x86_64h" ""; do
        if is_universal "$LIST"; then echo "error: self test: \"$LIST\" should not count as universal" >&2; return 1; fi
    done
    for LINE in "creativevault-host, protocol 1, version 0.1.0:0.1.0" \
        "creativevault-host, protocol 12, version 1.2.3:1.2.3" \
        "creativevault-host, protocol 1, standard build:" \
        "creativevault-host, protocol 1, version :" \
        "CreativeVault 0.1.0:"; do
        WANT="${LINE##*:}"
        GOT="$(host_version "${LINE%:*}")"
        [ "$GOT" = "$WANT" ] || { echo "error: self test: \"${LINE%:*}\" should give \"$WANT\", got \"$GOT\"" >&2; return 1; }
    done
    for LINE in "CreativeVault 0.1.0:0.1.0" \
        "CreativeVault development:development" \
        "CreativeVault, standard build:" \
        "creativevault-host, protocol 1, version 0.1.0:"; do
        WANT="${LINE##*:}"
        GOT="$(app_version "${LINE%:*}")"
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

# Both binaries print the version of the Info.plist they sit next to, so it must be the same.
check_versions() {
    PLIST_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || true)"
    HOST_VERSION="$(host_version "$1")"
    APP_VERSION="$(app_version "$2")"
    if [ -z "$PLIST_VERSION" ] || [ "$HOST_VERSION" != "$PLIST_VERSION" ] || [ "$APP_VERSION" != "$PLIST_VERSION" ]; then
        echo "error: the app and the Chrome host in $APP do not answer with the version in its Info.plist (plist: ${PLIST_VERSION:-nothing}, host: \"$1\", app: \"$2\"). Build it with scripts/make-app.sh." >&2
        STATUS=1
    fi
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

HOST_INFO="$("$APP/Contents/MacOS/creativevault-host" --version)"
APP_INFO="$("$APP/Contents/MacOS/CreativeVault" --build-info)"
check_versions "$HOST_INFO" "$APP_INFO"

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
