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
  `save-targets.sh` and `record-pick.sh` start that host once before Chrome does (`creativevault-host --version`):
  the first start of a new build can take several seconds while macOS checks it, longer than the extension waits for
  its first ping (4 s), and the popup would then say the app is not answering instead of offering Start capturing.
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
| 2 | `capture/save-targets.sh` | Saves every target in `targets.json` with the extension (headless Chrome), checks that each save is in its space, and keeps each receipt as a reference |
| 3 | `capture/prepare.sh` | Titles and folders, with the app's own Rename and Move to (`LandingClaimsTests/prepare`) |
| 4 | `capture/shoot-app.sh hero-library --page all` | Runs the app (it reads every save and writes its derived records), then one still of its window |
|   | `capture/shoot-app.sh space-inspiration --page space/inspiration` | The Inspiration space with its Heroes folder (card D) |
|   | `capture/shoot-app.sh kind-<name> --open <save id>` | The detail view of a save: `kind-animation` (start), `kind-colours` (palette), `kind-fonts` (fonts), `kind-images` (photo), `kind-links` (link) |
| 5 | `capture/claims.sh` | What the real search finds for each candidate in `claims.json`, and the hero's Copy for AI lines |
| 6 | `capture/record-pick.sh` | The Sections loop: the real pick of the DesignCheer hero, recorded with Chrome's screencast, then `encode.sh`. Its page keeps the window's own size and its Chrome shows no debugging bar (`--silent-debugger-extension-api`, this temporary profile only), so every frame is 1440 by 900; the run stops on any other size |
|   | `capture/record-motion.sh` | The Animations loop: the real Motion › Record of the moving ticker, saved to Motion, recorded the same way, then `encode.sh motion kind-animation`. Its Chrome may take the tab's picture without the toolbar button (`--allowlisted-extension-id`, this temporary profile only), and its page keeps the window's own size, or the recorded area comes out 45 px too high |
| 7 | Measure `crops` in `targets.json` | Card rectangles in the raw hero still (`cards`, `previews`) and the top of the space still (`folderPocket`), in pixels of the raw stills: measure again after a retake at another scale |
| 8 | `capture/build-manifest.sh` | `lib/captured.json`, the pictures, the Open Graph image |
| 9 | `rm -rf "$CV"` | Once the assets are checked |

The save ids for step 4 are in `$CV/targets.saved.json`. `CAPTURE_ONLY=hero,fonts capture/save-targets.sh` saves
targets again.

## How the scripts use the extension

`drive.mjs` works the extension the way a person does, through its current interface. `save-targets.mjs` and
`record-pick.mjs` both use it.

- **Start capturing.** The popup has one action, Start capturing (the test build opens it for the page with its
  `?tab=` hook). It opens the capture bar on the page. When the popup stays open instead, the error gives the message
  it showed and its console.
- **The capture bar.** Every other action is an item of the bar: the modes (Section, Motion, Image), Fonts and
  colours, and Link. Icons are picked in Image mode: an inline SVG keeps its markup in code/index.html; an icon in an img tag (the spark is one) keeps its tag in code/index.html and a preview drawn from its file (preview.webp), with screenshot.png of the page around it. A picked target is aimed at
  before the bar opens and again after, without scrolling, so a target that moves is found where it is now; when the
  selector matches several elements, the first one wholly in the window is the target. The pointer goes there, ↑
  climbs to the target and Return picks it. A motion target then gets its own bar (Record, Save timing, Cancel), and
  the capture chooses Save timing.
- **Save to.** For a pick or a link that asks for a space, the space picker's search field is clicked and given the
  start of the space's name, and Return chooses it once the list shows only that space. The Fonts and colours panel has its own Save to:
  its space button opens the same picker, the button must then show the space, and Save goes straight there.
- **The space check.** `save-targets.mjs` stops when a new save is not in its target's space, so a missed Save to
  never leaves a save in the wrong space unnoticed.
- **Reduced motion for a moving band.** A target with `"reducedMotion": "reduce"` loads its page asking for reduced
  motion. That stops a band that moves (the ticker the spark icon sits in), so the picker can point at it. The saved
  file is the same either way.

## Files

- `targets.json`: what to save, where, with which title and folder, the measured crops, and `reducedMotion` for a
  target in a band that moves.
- `drive.mjs`: how the scripts use the extension (above).
- `claims.json`: the search grid and the candidate queries of card A. `build-manifest.mjs` keeps the first candidate
  whose target is a hit with the right reason, that lights 1 to 4 of the six saves (one of them on phones), and, for
  words, whose words are in no title, kind, space, domain or note, so only the picture can match.
- `receipt-rules.mjs`: a line by line copy of the extension's receipt rules; the extension's receipt test keeps them
  equal.

## The run of 30 November 2026

- The app stills were taken on a 1x display (the OMEN 24), as the founder chose for this run, so the hero still and
  the kinds stills are 1280 by 800 pixels scaled up. For sharper pictures, make the built in Retina display the main
  one and run steps 4, 7 and 8 again (the crops are in pixels of the raw stills, so they change with the scale).
- Card A's grid is hero, palette, photo, fonts, contact and steps (`claims.json`). designcheer.com uses one palette and
  one set of fonts everywhere, and the Start button's code carries the whole font stack, so with it in the grid every
  font query lit five of the six saves; the Old TV photo holds no fonts. #2A2A2F, #55555B and #8E8E95 are colour
  candidates for the same reason.
- encode.sh keeps the page's real time: before 30 Nov it gave every screencast frame at least 1/30 s, which slowed a
  loop down whenever Chrome sent more than 30 frames a second (the Sections loop played 10.2 s of the page in 13.7 s).
