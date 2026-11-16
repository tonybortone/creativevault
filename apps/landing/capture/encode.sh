#!/bin/bash
# Turns the screencast frames of record-pick.mjs into the Sections loop: 30 frames a second at 1440 x 900, each
# frame held as long as the page showed it, as MP4 (H.264) and WebM (VP9), plus the poster (the first frame, which
# is also the last). Writes into apps/landing/public/media.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=env.sh
. "$HERE/env.sh"
PICK="$CV/raw/pick"
MEDIA="$HERE/../public/media"
mkdir -p "$MEDIA"
# The concat list: each frame lasts until the next one; the last for one frame.
python3 -I - "$PICK" <<'PY'
import json, os, sys
pick = sys.argv[1]
frames = json.load(open(os.path.join(pick, "frames.json")))
with open(os.path.join(pick, "frames.txt"), "w") as out:
    out.write("ffconcat version 1.0\n")
    for i, f in enumerate(frames):
        nxt = frames[i + 1]["t"] if i + 1 < len(frames) else f["t"] + 1 / 30
        out.write(f"file '{f['file']}'\nduration {max(nxt - f['t'], 1 / 30):.4f}\n")
    out.write(f"file '{frames[-1]['file']}'\n")
PY
FILTER="scale=1440:900:flags=lanczos,fps=30,format=yuv420p"
ffmpeg -v error -y -f concat -safe 0 -i "$PICK/frames.txt" -vf "$FILTER" -an \
  -c:v libx264 -profile:v high -crf 24 -preset slow -movflags +faststart "$MEDIA/kind-section.mp4"
ffmpeg -v error -y -f concat -safe 0 -i "$PICK/frames.txt" -vf "$FILTER" -an \
  -c:v libvpx-vp9 -b:v 0 -crf 36 -row-mt 1 "$MEDIA/kind-section.webm"
FIRST=$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))[0]["file"])' "$PICK/frames.json")
magick "$PICK/$FIRST" -resize 1440x900 -strip png:"$PICK/poster.png"
cwebp -quiet -q 80 -m 6 "$PICK/poster.png" -o "$MEDIA/kind-section-poster.webp"
ls -la "$MEDIA" | awk 'NR > 1 {print $5, $9}'
