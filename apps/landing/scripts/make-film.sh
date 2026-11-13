#!/usr/bin/env bash
# Builds the stand-in film (an animatic) from the product shots in public/images.
# It holds the place of the real 40 s screen recording until that exists: same length, same five
# chapters at 0:00, 0:08, 0:16, 0:24 and 0:32, so the chapters and captions files stay valid.
#
# Needs ImageMagick 7 (magick) and ffmpeg with libx264. Run from apps/landing:
#   bash scripts/make-film.sh
set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Chapter order: Hover a part, Record its motion, Saved with its parts, Find it in your library, Copy it for your AI.
shots=(shot-extension shot-motion shot-colours hero-library ai-result)

# One 1280 x 720 slide per chapter: the shot on the card colour (#1A1A1A), with a hairline border.
i=0
for shot in "${shots[@]}"; do
  i=$((i + 1))
  magick "public/images/${shot}.webp" -resize 1040x600 -bordercolor '#3a3a3a' -border 1 "$work/shot.png"
  magick -size 1280x720 xc:'#1a1a1a' "$work/shot.png" -gravity center -composite "$work/slide$i.png"
done

# Each slide drifts in by 4 percent over its chapter. Slides are upscaled first so the zoom does not jitter.
# Clips are 8.5 s (the last one 8 s) and cross fade for 0.5 s, so chapters start exactly 8 s apart.
for i in 1 2 3 4 5; do
  len=8.5
  [ "$i" -eq 5 ] && len=8
  frames=$(awk "BEGIN { print int($len * 30) }")
  ffmpeg -v error -y -framerate 30 -loop 1 -t "$len" -i "$work/slide$i.png" \
    -vf "scale=3840:2160,zoompan=z='1+0.04*on/${frames}':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=1:s=1280x720:fps=30,format=yuv420p" \
    -frames:v "$frames" -c:v libx264 -crf 18 -preset veryfast "$work/clip$i.mp4"
done

ffmpeg -v error -y \
  -i "$work/clip1.mp4" -i "$work/clip2.mp4" -i "$work/clip3.mp4" -i "$work/clip4.mp4" -i "$work/clip5.mp4" \
  -filter_complex "\
[0][1]xfade=transition=fade:duration=0.5:offset=8[a];\
[a][2]xfade=transition=fade:duration=0.5:offset=16[b];\
[b][3]xfade=transition=fade:duration=0.5:offset=24[c];\
[c][4]xfade=transition=fade:duration=0.5:offset=32,format=yuv420p[v]" \
  -map "[v]" -an -c:v libx264 -crf 26 -preset slow -movflags +faststart public/media/film.mp4

# The muted preview loop: the first chapter only.
ffmpeg -v error -y -i public/media/film.mp4 -t 8 -an -c:v libx264 -crf 28 -preset slow -movflags +faststart public/media/film-preview.mp4

ls -la public/media/film.mp4 public/media/film-preview.mp4
