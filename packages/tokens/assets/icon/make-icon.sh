#!/bin/sh
# Exports the CreativeVault icon PNGs and AppIcon.icns from the SVGs next to this script.
# Built in tools only, plus ImageMagick (magick) to recover transparency:
# qlmanage draws each SVG once on white and once on black, and the difference gives the alpha.
#
#   sh make-icon.sh [output folder]      default: ./export
#
# Writes:
#   mac/AppIcon.iconset/ (10 PNGs) and mac/AppIcon.icns     for apps/mac/Icon/
#   mac/glyph-1024.png                                        the Icon Composer glyph (icon-glyph-flat.svg) as a PNG
#
# The .icns is the fallback for a bundle without Assets.car. With Assets.car (from AppIcon.icon)
# every macOS from 14 on draws the icon from the catalog, so its 16 and 32 px art shows only there.
#   extension/icon-16.png, icon-32.png, icon-48.png, icon-128.png   for apps/extension/public/icons/
#   web/apple-icon.png (180, opaque), web/icon.svg (copied)   for apps/landing/app/
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$HERE/export}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cv-icon.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT/mac/AppIcon.iconset" "$OUT/extension" "$OUT/web"

command -v magick >/dev/null || { echo "error: needs ImageMagick (magick) to recover transparency" >&2; exit 1; }

# render <svg> <size> <out.png>: transparent PNG of <svg> at <size> px.
# The SVG is drawn at 1024 px, then reduced with a box filter so pixel tuned art stays sharp.
N=0
render() {
    N=$((N + 1))
    W="$WORK/w$N.svg"
    B="$WORK/b$N.svg"
    sed -E '1s/width="[0-9.]+" height="[0-9.]+"/width="1024" height="1024"/' "$1" > "$W"
    sed -E '1s|(<svg[^>]*>)|\1<rect x="-10%" y="-10%" width="120%" height="120%" fill="#000000"/>|' "$W" > "$B"
    qlmanage -t -s 1024 -o "$WORK" "$W" "$B" >/dev/null 2>&1
    magick "$W.png" "$B.png" -compose difference -composite -colorspace gray -negate "$WORK/a$N.png"
    magick "$B.png" "$WORK/a$N.png" -fx "v.r < 0.002 ? 0 : min(1, u / v.r)" "$WORK/c$N.png"
    magick "$WORK/c$N.png" "$WORK/a$N.png" -alpha off -compose CopyOpacity -composite \
        -filter Box -resize "$2x$2" -define png:color-type=6 "$3"
}

# Mac: pixel tuned art at 16 and 32, the master above that, light only. The .icns is read only
# when the bundle has no Assets.car (see the header).
SET="$OUT/mac/AppIcon.iconset"
render "$HERE/icon-16-light.svg" 16 "$SET/icon_16x16.png"
render "$HERE/icon-32-light.svg" 32 "$SET/icon_16x16@2x.png"
cp "$SET/icon_16x16@2x.png" "$SET/icon_32x32.png"
render "$HERE/icon-light.svg" 1024 "$WORK/master.png"
for S in 64:icon_32x32@2x 128:icon_128x128 256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512; do
    magick "$WORK/master.png" -filter Lanczos -resize "${S%%:*}x${S%%:*}" "$SET/${S#*:}.png"
done
cp "$WORK/master.png" "$SET/icon_512x512@2x.png"
iconutil -c icns "$SET" -o "$OUT/mac/AppIcon.icns"
render "$HERE/icon-glyph-flat.svg" 1024 "$OUT/mac/glyph-1024.png"

# Chrome extension
for S in 16 32 48 128; do
    render "$HERE/extension/icon-$S.svg" "$S" "$OUT/extension/icon-$S.png"
done

# Landing: apple-icon is opaque (iOS masks it), so the white render is the file.
sed -E '1s/width="[0-9.]+" height="[0-9.]+"/width="180" height="180"/' "$HERE/web/apple-icon.svg" > "$WORK/apple.svg"
qlmanage -t -s 180 -o "$WORK" "$WORK/apple.svg" >/dev/null 2>&1
magick "$WORK/apple.svg.png" -alpha off -resize 180x180 "$OUT/web/apple-icon.png"
cp "$HERE/web/icon.svg" "$OUT/web/icon.svg"

echo "Exported to $OUT"
