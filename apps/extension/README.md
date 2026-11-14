# CreativeVault for Chrome

The Chrome extension (Manifest V3, TypeScript, no framework). It picks a part of any page, collects its code, fonts, colours, motion timing and a screenshot, and sends the save to the Mac app through Chrome native messaging. The Mac app writes it to the library folder.

Status: version 1 capture flows work end to end against a mock of the Mac app. The technical test is done, see [TECH-TEST.md](TECH-TEST.md).

## Commands

```bash
npm install
npm run build          # typecheck, then dist/ (load this folder in Chrome)
npm test               # Vitest unit tests (extension and packages/core)
npm run test:e2e       # Playwright end to end tests, needs a build first
npm run test:all       # all three
npm run techtest       # the technical test, see TECH-TEST.md
npm run host:install   # mock Mac app for Google Chrome, see below
```

Node 20 or newer. The end to end tests use Playwright's Chrome for Testing; if it is missing, `npm run e2e:setup` downloads it (about 380 MB).

### If the Desktop syncs with iCloud

iCloud may evict files in `node_modules` when the disk is nearly full, and then builds and tests hang. Keep dependencies in a folder iCloud skips:

```bash
npm install && mv node_modules node_modules.nosync && ln -s node_modules.nosync node_modules
```

Run it again after every `npm install`, because npm replaces the link with a real folder.

## Try it in Chrome

1. `npm run build`
2. Chrome › Extensions › turn on Developer mode › Load unpacked › pick `apps/extension/dist`.
3. Until the Mac app exists, install the mock host and name the spaces you want: `npm run host:install -- --space "Moodboard" --space "Web:pink"`. It writes saves to `~/CreativeVault Mock`. Restart Chrome after installing.
4. Open any website, press ⌃ ⇧ C (or click the toolbar button, then Pick something on this page).

The mock library starts empty, like the real app before its setup flow; it only has the spaces you name. It answers like the Swift host in `apps/mac`: `library_missing` while the library folder does not exist, saves counted for ever (deleting one gives nothing back), 50 MB per save in all, the same id in the same space answered with the existing folder, folder names with the whole id in upper case, and `bad_request` for a save that breaks the schema. Environment for tests: `CV_MOCK_FREE_SAVES`, `CV_MOCK_LICENSED=1`, `CV_MOCK_SUPPORT_DIR`, `CV_MOCK_FAIL`. The mock refuses to replace a real CreativeVault host. Options: `--browser chrome|chromium|chrome-for-testing`, `--library <folder>`, `--space <name[:colour]>` (repeat it), `--force`. Remove it with `npm run host:uninstall`.

## No sample content

Everything the extension shows about your library comes from the Mac app through native messaging, and starts empty on first use:

- Spaces in Save to and in Found on this page: only the spaces you created. With none, the list says "No spaces yet. Create one in the app." and Save stays off.
- Free saves: the number the app reports ("20 free saves left" on first use, "1 free save left"), nothing when the app is licensed or not connected.
- Previews: only real captures. The popup has no Recent list yet; if one comes, it is filled from the app, hidden or a short empty line when there is nothing.
- How it works shows drawings of the three steps, not saves or space names.

Test data (the three spaces of the end to end tests, fixture pages) lives only in `test/` and in the mock host. A unit test scans the shipped source for the test space names and demo words.

## How it works

```
popup ─┐                                   ┌─ content script (on demand, activeTab)
⌃⇧C ───┴─> background service worker ──────┤    picker, capture bar, Save to, Found on this page,
                │                          │    How it works, progress, HTML and CSS extraction
                │  captureVisibleTab ◀─────┘    (asks the worker for screenshots)
                ▼
     native messaging: com.designcheer.creativevault ──> Mac app ──> library folder
```

| Folder | What is in it |
| --- | --- |
| `src/background` | Service worker: routes messages, injects the content script, screenshots (crop and stitch), native messaging client |
| `src/content` | Content script: `controller.ts` runs the flows; `extract/` reads HTML, CSS, fonts, colours and motion; `ui/` draws the overlay in one shadow root |
| `src/popup` | Toolbar popup: ready, app missing, Can't capture |
| `src/shared` | Messages between the parts, restricted pages, settings |
| `src/ui` | Icons, tokens from `packages/tokens`, tiny DOM helpers |
| `../../packages/core` | Shared with the Mac app and MCP: save types, validation, folder names, colour and font helpers, the native messaging contract, Copy for AI |
| `test/unit` | Vitest |
| `test/e2e` | Playwright specs and fixtures |
| `test/mock-host` | Mock native host used by the end to end tests and `host:install` |
| `test/fixtures` | Pages the tests capture |

### Capture flows

- Pick: hover highlights, ↑ parent, ↓ child, ← → siblings, Enter or click saves, Esc stops, Tab goes to the capture bar, 1 to 7 switch mode (Section, Motion, Image, Icon, Fonts, Colours, Page). Clicks while picking never reach the page.
- Section: clean HTML document (no scripts, handlers, typed values, hidden inputs or comments; absolute URLs), the author CSS rules that apply (or computed values when the site blocks its CSS), fonts, colours, a screenshot at full resolution (stitched for tall parts) and a 600 px WebP preview.
- Motion: CSS transitions, keyframes and Web Animations give duration, easing, delay, properties and trigger. JavaScript frame by frame motion is marked `trigger: script`.
- Image and icon: screenshot plus the `<img>` or `<svg>` markup.
- Fonts and colours: the Found on this page panel, every font and the palette, each one can be turned off.
- Link and whole page from the popup.
- Save to: type to filter, ↑ ↓, Enter; the last space comes first.
- Errors from the app show what to do, with Try again where it helps (not for trial ended).

### Native messaging contract

Defined in `packages/core/src/messages.ts`. Host name `com.designcheer.creativevault`. One request per `sendNativeMessage` call: `ping`, `listSpaces`, `save` (save.json plus files as text or data URLs). Error codes: `no_space`, `too_big`, `write_failed`, `trial_ended`; the extension adds `not_installed`, `disconnected`, `timeout`, `bad_reply`.

The `key` in `public/manifest.json` fixes the development extension ID to `mlpepodlbdlfobmbcnfmamochhhnohgg`. The host manifest must list `chrome-extension://mlpepodlbdlfobmbcnfmamochhhnohgg/` in `allowed_origins`. The Chrome Web Store build will get its own ID; list both then.

### Permissions

`activeTab`, `scripting`, `storage`, `nativeMessaging`. No host permissions and no content scripts on every page: the extension only reads a page after the user clicks the toolbar button or presses the shortcut. A unit test keeps it that way.

## Previews

The Mac app shows every save as a card: a neutral canvas with the preview inside, like an artboard. So each preview is the thing alone, sharp:

| Kind | `screenshot.png` | `preview.webp` |
| --- | --- | --- |
| Section, motion | The part at the device pixel ratio, cropped to its border box plus an even margin for its box shadow, so it sits in the centre of the file. Where the window cuts one side, the other side is cut as much. Rounded corners are transparent when there is no shadow. Never the picker outline, a hover state or a fixed site header | The same, at most 2400 px on the long side, quality 0.92 |
| Image | The original file: the widest `srcset` candidate, at its own size up to 4096 px. An SVG file is drawn at vector size | Made from that file |
| Icon | Rendered from its SVG at twice its size or more (512 px on the long side at least). `code/index.html` holds the SVG, with the page's colours and strokes inlined and sprites resolved | Made from that render |
| Page | The whole page, stitched | The first screen |
| Link | The first screen | The same |
| Font, colours | None. The app draws these cards from the data: family, weights and usage; hex, name, role and coverage | None |

Every save also sends the site icon as `files.favicon`, a 128 px PNG with the icon whole and centred. The extension tries `apple-touch-icon` (largest first), then icons with sizes of 64 px or more, then an SVG icon, then smaller icons, then `/favicon.ico`. The app writes `favicon.png` and fills `source.favicon`. When no icon loads, none is sent.

When a page does not let the extension read a file (another origin without CORS, a strict CSP), the image or icon falls back to a crop of the screen. The crop and scale rules are in `src/shared/crop.ts` and the icon order in `src/shared/favicon.ts`, both with unit tests.

`npm run test:sites` runs the whole flow on six real websites in Google Chrome against a built Swift host, with a temporary library and support folder, and writes a report with a small copy of every preview and favicon (see `test/sites/run.mjs`).

## Motion and layout

One motion language for everything the extension draws: one curve (`--cv-ease`) and three lengths, 160 ms for small state changes, 220 ms for things that rise in, 280 ms for the side panel. Only `transform` and `opacity` move, except the outline's size.

- The picker outline glides to a new part on a soft spring (`src/content/ui/highlight.ts`, damped just under critical: 89 % of the way in 150 ms, settled in under half a second, no overshoot). Once settled it tracks the part exactly, so scrolling never lags. The size label and the key hint ride along.
- The capture bar, Save to, cards and How it works rise in and settle; the Found panel slides in a short way and fades.
- After a save the card settles into a small toast with the real preview (or the colours, the font or the site icon) and "Saved to <space>", then fades after 2.4 s.
- Reduced motion: things fade, nothing moves or scales, and the outline jumps.

Layout: tokens only, spacing on a 4 px grid (2 px only inside keycaps), every control at least 24 px, no text under 12 px, a 2 px focus ring on every control, and hover styles also on focus. The popup fits Chrome's 600 px limit without scrolling. `npm run test:shots` takes screenshots of every state on a light, a dark and a busy real site.

## Security

- The UI on a page lives in a closed shadow root: the page cannot read the user's spaces, counts or licence state from it.
- The background takes popup actions only from the popup page, and capture and save only from our content script in a tab's top frame. A save must follow the schema and come from the page in that tab.
- Production builds carry no test hooks; `scripts/check-dist.mjs` fails the build if one reaches `dist`. Tests use `dist-test` (`npm run build:test`).
- Every saved address (source.url, the code files, src, srcset, lazy loading attributes, CSS url()) loses secret parameters and OAuth fragments (`packages/core/src/privacy.ts`).
- Fetches of addresses a page chose (`src/shared/safeFetch.ts`): web only, never another device on the network unless it is the page itself, no cookies or referrer, redirects only within the page's site, 8 s, 8 MB for images, 512 KB for icons, 2 MB for CSS, checked while streaming, and images over 40 megapixels refused before decoding.
- A long capture stops with a clear message if the user switches tabs, so another tab never ends up in a save.
- A whole page save leaves out text that does not render; a part leaves out text hidden from eyes and screen readers at once.

## Tests

- Unit (Vitest, 154 tests): fetch guards, message senders, the outline spring, crop and scale rules for previews, no sample content in the shipped source, keeping tokens out of saved URLs and attributes, emoji titles, the contract version check, core types against the JSON schema (checked with ajv), ULID, folder names, colour parsing (rgb, hsl, oklch, lab, display p3), palettes, fonts, Copy for AI, native messaging client and its errors and timeout, restricted pages, manifest and extension ID, CSS text helpers, HTML cleaning, titles, and the mock host process.
- End to end (Playwright, 36 tests): the built extension in Chrome for Testing with the mock host installed in a fresh profile per test. Popup states (ready, app not answering, app not found, Can't capture, first run, before setup, first use with an empty library, one free save left), focus in Save to and the Found panel, no hover state while picking, no fixed header over a saved part, a new space after `no_space` with the same id, Escape on a failed save, section with code and exact 2x screenshot, keyboard picking, clicks blocked, motion timing, image and icon, stitching, Found on this page, link and whole page, write errors with Try again, trial ended, and the computed CSS fallback for blocked stylesheets. Every save.json is checked against `schema/save.schema.json`.

The end to end copy of the extension gets two test only permissions (`<all_urls>` and `tabs`), because a test cannot click the toolbar button to grant `activeTab`. Profiles and libraries live in the system temp folder; a failed test keeps its library and prints the path.

Against the real Mac app host: build it in debug from `apps/mac` and point the suite at it. The tests set `CREATIVEVAULT_LIBRARY` and `CREATIVEVAULT_SUPPORT_DIR` to the test's temp folder, so your library and licence are never touched (only debug builds keep the save counter in that folder).

```bash
(cd ../mac && swift build --product creativevault-host)
CV_REAL_HOST="$(cd ../mac && swift build --show-bin-path)/creativevault-host" npm run test:e2e
```

Failures come from a read only space folder and a deleted space, so they work on both hosts. One test needs the mock (an app that goes away without replying) and is skipped on the real host. After each test the fixtures check that the Swift host answered.

Not covered by automated tests: the ⌃ ⇧ C shortcut (needs a real key press on the browser) and motion video recording (1.1).
