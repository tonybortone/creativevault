#!/bin/sh
# Fails unless a packaged CreativeVault.app is fit to distribute:
#   - the app, the Chrome host and the MCP helper (Contents/MacOS/creativevault-mcp, which AI apps
#     start) answer with their version, the one in Info.plist; the MCP helper must be there and
#     executable, and
#   - all three are universal (arm64 and x86_64), since the app supports every Mac on macOS 14, and
#   - it carries the app icon: Info.plist names AppIcon, AppIcon.icns is whole, and Assets.car holds
#     the AppIcon icon stack and the images for macOS 14 and 15, and
#   - it carries its licence (Resources/LICENSE.txt, the GNU GPL version 3), the third party notices
#     (Resources/THIRD_PARTY_NOTICES.md) and Phosphor Icons' MIT notice (Resources/Phosphor-LICENSE.txt), and
#   - its ad hoc signature is valid (codesign --verify --deep --strict), the host is signed with the
#     identifier com.designcheer.creativevault.host and the MCP helper with
#     com.designcheer.creativevault.mcp, and
#   - with REQUIRE_EXTENSION=1, it carries the Chrome extension with its licence and the manifest key
#     that gives the extension id the host allows.
#
#   scripts/check-distribution.sh <path/to/CreativeVault.app>
#   ALLOW_SINGLE_ARCH=1 scripts/check-distribution.sh <app>    local builds only
#   ALLOW_NO_ASSET_CATALOG=1 scripts/check-distribution.sh <app>    local builds only, before Icon/Assets.car exists
#   REQUIRE_EXTENSION=1 scripts/check-distribution.sh <app>    releases: the extension must be inside
#   scripts/check-distribution.sh --self-test                  checks the architecture, version and id rules themselves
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

# The version in the MCP helper's --version line ("creativevault-mcp, version 0.1.0"), or nothing.
mcp_version() {
    printf '%s\n' "$1" | sed -n 's/^creativevault-mcp, version \([^ ,]*\)$/\1/p'
}

# True when the Info.plist version $1 is not empty and the host line $2, the app line $3 and the
# MCP helper line $4 all give exactly that version.
versions_match() {
    [ -n "$1" ] && [ "$(host_version "$2")" = "$1" ] && [ "$(app_version "$3")" = "$1" ] && [ "$(mcp_version "$4")" = "$1" ]
}

# The Chrome extension id for a manifest key: the first 32 hex digits of the SHA-256 of the decoded
# key, each digit 0 to f written as a to p. Read from standard input.
extension_id() {
    base64 -d 2>/dev/null | shasum -a 256 | cut -c1-32 | tr '0-9a-f' 'a-p'
}

# The id the host manifest allows (HostManifest.swift, pinned by apps/extension/test/unit/background.test.ts).
EXTENSION_ID="mlpepodlbdlfobmbcnfmamochhhnohgg"

# The signing identifiers scripts/make-app.sh gives the Chrome host and the MCP helper.
HOST_SIGNING_ID="com.designcheer.creativevault.host"
MCP_SIGNING_ID="com.designcheer.creativevault.mcp"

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
        "creativevault-mcp, version 0.1.0:" \
        "CreativeVault 0.1.0:"; do
        WANT="${LINE##*:}"
        GOT="$(host_version "${LINE%:*}")"
        [ "$GOT" = "$WANT" ] || { echo "error: self test: \"${LINE%:*}\" should give \"$WANT\", got \"$GOT\"" >&2; return 1; }
    done
    for LINE in "CreativeVault 0.1.0:0.1.0" \
        "CreativeVault development:development" \
        "CreativeVault, standard build:" \
        "creativevault-mcp, version 0.1.0:" \
        "creativevault-host, protocol 1, version 0.1.0:"; do
        WANT="${LINE##*:}"
        GOT="$(app_version "${LINE%:*}")"
        [ "$GOT" = "$WANT" ] || { echo "error: self test: \"${LINE%:*}\" should give \"$WANT\", got \"$GOT\"" >&2; return 1; }
    done
    for LINE in "creativevault-mcp, version 0.1.0:0.1.0" \
        "creativevault-mcp, version 1.2.3:1.2.3" \
        "creativevault-mcp, version development:development" \
        "creativevault-mcp, version :" \
        "creativevault-mcp, version 0.1.0 (debug):" \
        "creativevault-mcp version 0.1.0:" \
        "creativevault-host, protocol 1, version 0.1.0:" \
        "CreativeVault 0.1.0:"; do
        WANT="${LINE##*:}"
        GOT="$(mcp_version "${LINE%:*}")"
        [ "$GOT" = "$WANT" ] || { echo "error: self test: \"${LINE%:*}\" should give \"$WANT\", got \"$GOT\"" >&2; return 1; }
    done
    # Every binary must give the Info.plist version: one that is missing, older or empty fails.
    HOST_LINE="creativevault-host, protocol 1, version 0.1.0"
    APP_LINE="CreativeVault 0.1.0"
    MCP_LINE="creativevault-mcp, version 0.1.0"
    versions_match "0.1.0" "$HOST_LINE" "$APP_LINE" "$MCP_LINE" || { echo "error: self test: matching versions should pass" >&2; return 1; }
    for CASE in "0.1.1|$HOST_LINE|$APP_LINE|$MCP_LINE" \
        "|$HOST_LINE|$APP_LINE|$MCP_LINE" \
        "0.1.0|$HOST_LINE|$APP_LINE|creativevault-mcp, version 0.0.9" \
        "0.1.0|$HOST_LINE|$APP_LINE|" \
        "0.1.0|$HOST_LINE|CreativeVault development|$MCP_LINE" \
        "0.1.0||$APP_LINE|$MCP_LINE"; do
        PLIST="${CASE%%|*}"; REST="${CASE#*|}"
        HOST="${REST%%|*}"; REST="${REST#*|}"
        APPV="${REST%%|*}"; MCPV="${REST#*|}"
        if versions_match "$PLIST" "$HOST" "$APPV" "$MCPV"; then
            echo "error: self test: plist \"$PLIST\", host \"$HOST\", app \"$APPV\", mcp \"$MCPV\" should not match" >&2
            return 1
        fi
    done
    # The key YWJj is "abc" in base64. Its SHA-256 starts ba7816bf8f01cfea414140de5dae2223.
    GOT="$(printf 'YWJj' | extension_id)"
    [ "$GOT" = "lkhibglpipabmpokebebeanofnkocccd" ] || { echo "error: self test: the id of the key YWJj should be lkhibglpipabmpokebebeanofnkocccd, got \"$GOT\"" >&2; return 1; }
}

if [ "${1:-}" = "--self-test" ]; then
    self_test && echo "self test passed"
    exit $?
fi
self_test

APP="$1"
STATUS=0

# Every binary prints the version of the Info.plist it sits next to, so it must be the same.
# $1 is the host's --version line, $2 the app's --build-info line, $3 the MCP helper's --version line.
check_versions() {
    PLIST_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || true)"
    if ! versions_match "$PLIST_VERSION" "$1" "$2" "$3"; then
        echo "error: the app, the Chrome host and the MCP helper in $APP do not all answer with the version in its Info.plist (plist: ${PLIST_VERSION:-nothing}, host: \"$1\", app: \"$2\", MCP helper: \"$3\"). Build it with scripts/make-app.sh." >&2
        STATUS=1
    fi
}

# Fails unless the binary $1 in Contents/MacOS is signed with the identifier $2. $3 names it.
check_identifier() {
    GOT_ID="$(codesign --display --verbose=1 "$APP/Contents/MacOS/$1" 2>&1 | sed -n 's/^Identifier=//p')"
    if [ "$GOT_ID" != "$2" ]; then
        echo "error: $3 in $APP is signed as \"$GOT_ID\", not $2. Build it with scripts/make-app.sh." >&2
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
# AI apps start the MCP helper from Settings › AI apps, so the app is incomplete without it. Its
# standard input is empty, so a helper that ignored --version would stop at once instead of serving.
MCP="$APP/Contents/MacOS/creativevault-mcp"
MCP_INFO=""
if [ ! -f "$MCP" ] || [ ! -x "$MCP" ]; then
    echo "error: $APP has no executable MCP helper (Contents/MacOS/creativevault-mcp), so AI apps cannot connect. Build it with scripts/make-app.sh." >&2
    STATUS=1
else
    MCP_INFO="$("$MCP" --version </dev/null 2>/dev/null || true)"
fi
check_versions "$HOST_INFO" "$APP_INFO" "$MCP_INFO"

if [ "${ALLOW_SINGLE_ARCH:-0}" != "1" ]; then
    for BINARY in CreativeVault creativevault-host creativevault-mcp; do
        # A missing binary is reported above.
        [ -f "$APP/Contents/MacOS/$BINARY" ] || continue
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

# The GNU GPL asks every copy to carry the licence. Settings › About opens this file.
LICENCE="$APP/Contents/Resources/LICENSE.txt"
if [ ! -f "$LICENCE" ] || ! grep -q "GNU GENERAL PUBLIC LICENSE" "$LICENCE" || ! grep -q "Version 3, 29 June 2007" "$LICENCE"; then
    echo "error: $APP lacks the GNU GPL version 3 (Resources/LICENSE.txt). Build it with scripts/make-app.sh." >&2
    STATUS=1
fi
if [ ! -f "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md" ]; then
    echo "error: $APP lacks the third party notices (Resources/THIRD_PARTY_NOTICES.md). Build it with scripts/make-app.sh." >&2
    STATUS=1
fi

# make-app.sh signs ad hoc. A bundle without a valid seal is reported as damaged once downloaded.
# The check runs on a copy without extended attributes: in a folder that iCloud syncs, macOS adds
# Finder info to the bundle, which codesign refuses although it is not part of the signature.
VERIFY="$(mktemp -d)"
ditto --noextattr --norsrc "$APP" "$VERIFY/CreativeVault.app"
if ! codesign --verify --deep --strict "$VERIFY/CreativeVault.app" 2>/dev/null; then
    echo "error: the signature of $APP is missing or broken (codesign --verify --deep --strict). Build it with scripts/make-app.sh." >&2
    STATUS=1
fi
rm -rf "$VERIFY"

# Each helper keeps one signing identifier in every build, so anything keyed on it sees one program.
check_identifier creativevault-host "$HOST_SIGNING_ID" "the Chrome host"
if [ -f "$MCP" ]; then check_identifier creativevault-mcp "$MCP_SIGNING_ID" "the MCP helper"; fi

# A release carries the extension that setup installs, with its licence and the key that fixes its id.
EXTENSION="$APP/Contents/Resources/Chrome Extension"
if [ "${REQUIRE_EXTENSION:-0}" = "1" ]; then
    if [ ! -f "$EXTENSION/manifest.json" ]; then
        echo "error: $APP has no Chrome extension inside. Run npm run build in apps/extension, then scripts/make-app.sh." >&2
        STATUS=1
    else
        KEY="$(plutil -extract key raw -o - "$EXTENSION/manifest.json" 2>/dev/null || true)"
        GOT="$(printf '%s' "$KEY" | extension_id)"
        if [ -z "$KEY" ] || [ "$GOT" != "$EXTENSION_ID" ]; then
            echo "error: the extension inside $APP has the id \"$GOT\", not $EXTENSION_ID, so the host would refuse it. Keep the key in apps/extension/public/manifest.json." >&2
            STATUS=1
        fi
        if ! grep -q "GNU GENERAL PUBLIC LICENSE" "$EXTENSION/LICENSE" 2>/dev/null || [ ! -f "$EXTENSION/THIRD_PARTY_NOTICES.txt" ]; then
            echo "error: the extension inside $APP lacks LICENSE or THIRD_PARTY_NOTICES.txt. Run npm run build in apps/extension." >&2
            STATUS=1
        fi
    fi
fi

if [ "$STATUS" -eq 0 ]; then echo "$APP is fit to distribute"; fi
exit "$STATUS"
