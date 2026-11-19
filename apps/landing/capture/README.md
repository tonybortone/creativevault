# The landing capture

Every example on the landing is a real save of a real website, made with the real extension and the real app, and
shown exactly as they wrote it. These scripts make those saves in a temporary library and turn them into
`lib/captured.json` and the pictures in `public/images/real` and `public/media`. Nothing is drawn by hand.

## What it never touches

`env.sh` (the fence, sourced by every script) stops the run unless every folder it writes to is inside one temporary
folder, `$CV`, and none of them is or holds `~/CreativeVault`, iCloud Drive, `~/Library/Application Support/CreativeVault`
or Chrome's data. Chrome runs on a temporary profile through the extension's own launcher
(`apps/extension/test/sites/launch.mjs`), which keeps its own fence. The app runs as the debug build on a temporary
support folder, home and library. `/Applications/CreativeVault.app` is never started, quit or changed.
`test/capture-env.test.mjs` checks the fence.

## Before

- 6 GB free on `/` (`preflight.sh` checks it and everything below).
- `swift build` in `apps/mac` (the debug app and host: only debug builds read the `CREATIVEVAULT_*` overrides).
- `npm ci` and `npm run build:test` in `apps/extension`.
- `ffmpeg` with libx264 and libvpx-vp9, ImageMagick with AVIF, `cwebp`, Google Chrome, the network.
- The terminal app that runs the scripts can record the screen (for `screencapture -l`, the debug app's own window
  only, never the full screen).

## Run

From `apps/landing`:

| Step | Command | What it does |
| --- | --- | --- |
| 0 | `capture/preflight.sh` | Checks the list above |
| 1 | `eval "$(capture/seed.sh | tail -1)"` | A new `$CV` with the libraries, support folders and home; exports `CV` |
| 2 | `capture/save-targets.sh` | Saves every target in `targets.json` with the extension (headless Chrome), and keeps each receipt as a reference |
| 3 | `capture/prepare.sh` | Titles and folders, with the app's own Rename and Move to (`LandingClaimsTests/prepare`) |
| 4 | `capture/shoot-app.sh hero-library --page all` | Runs the app (it reads every save and writes its derived records), then one still of its window |
|   | `capture/shoot-app.sh space-inspiration --page space/inspiration` | The space with the heroes folder pocket |
|   | `capture/shoot-app.sh kind-<name> --open <save id>` | The detail view of a save: `kind-animation` (start), `kind-colours` (palette), `kind-fonts` (fonts), `kind-images` (photo), `kind-links` (link), `kind-posts` (post) |
| 5 | `capture/claims.sh` | What the real search finds for each candidate in `claims.json`, and the hero's Copy for AI lines |
| 6 | `capture/record-pick.sh` | The Sections loop: the real pick of the DesignCheer hero, recorded with Chrome's screencast, then `encode.sh` |
| 7 | Measure `crops` in `targets.json` | Card rectangles in the raw hero still (`cards`, `previews`) and the folder pocket in the space still, in pixels |
| 8 | `capture/build-manifest.sh` | `lib/captured.json`, the pictures, the Open Graph image |
| 9 | `rm -rf "$CV"` | Once the assets are checked |

The save ids for step 4 are in `$CV/targets.saved.json`. `CAPTURE_ONLY=hero,fonts capture/save-targets.sh` saves
targets again.

## Files

- `targets.json`: what to save, where, with which title and folder, and the measured crops.
- `claims.json`: the search grid and the candidate queries of card A. `build-manifest.mjs` keeps the first candidate
  whose target is a hit with the right reason, that lights 1 to 4 of the six saves (one of them on phones), and, for
  words, whose words are in no title, kind, space, domain or note, so only the picture can match.
- `receipt-rules.mjs`: a line by line copy of the extension's receipt rules; the extension's receipt test keeps them
  equal.
