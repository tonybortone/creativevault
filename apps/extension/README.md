# CreativeVault for Chrome

The Chrome extension (Manifest V3, TypeScript, no framework). It picks a part of any page, collects its code, fonts, colours, motion timing and a screenshot, and sends the save to the Mac app through Chrome native messaging. The Mac app writes it to the library folder.

Status: version 1 capture flows work end to end against the Mac app in `apps/mac`, and against a mock of it for work without the app. The technical test is done, see [TECH-TEST.md](TECH-TEST.md).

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

Node 24, or Node 22.13 or later in the 22 line (vitest does not run on Node 23 or 25). The end to end tests use Playwright's Chrome for Testing; if it is missing, `npm run e2e:setup` downloads it (about 380 MB).

### If the Desktop syncs with iCloud

iCloud may evict files in `node_modules` when the disk is nearly full, and then builds and tests hang. Keep dependencies in a folder iCloud skips:

```bash
npm install && mv node_modules node_modules.nosync && ln -s node_modules.nosync node_modules
```

Run it again after every `npm install`, because npm replaces the link with a real folder.

## Try it in Chrome

1. `npm run build`. It ends with `scripts/check-dist.mjs`, which also fails when `dist` lacks `LICENSE` (a copy of the repository's GNU GPL, kept the same in `public/`) or `THIRD_PARTY_NOTICES.txt` (the Phosphor and Lucide notices).
2. Chrome › Extensions › turn on Developer mode › Load unpacked › pick `apps/extension/dist`.
3. To work without the Mac app, install the mock host and name the spaces you want: `npm run host:install -- --space "Moodboard" --space "Web:pink"`. It writes saves to `~/CreativeVault Mock`. Restart Chrome after installing.
4. Click the toolbar button and choose Agree on the consent screen. It comes once, before the extension reads any page ([`docs/chrome-web-store.md`](../../docs/chrome-web-store.md#consent-screen)). On a website, Agree also opens the capture bar at once.
5. Open any website, press ⌃ ⇧ C (or click the toolbar button, then Start capturing).

The mock library starts empty, like the real app before its setup flow; it only has the spaces you name. It answers like the Swift host in `apps/mac`: `library_missing` while the library folder does not exist, no limit on the number of saves, 50 MB per save in all, the same id in the same space answered with the existing folder, folder names with the whole id in upper case, and `bad_request` for a save that breaks the schema. Environment for tests: `CV_MOCK_SUPPORT_DIR`, `CV_MOCK_FAIL`, `CV_MOCK_LEGACY=1`. The mock refuses to replace a real CreativeVault host. Options: `--browser chrome|chromium|chrome-for-testing`, `--library <folder>`, `--space <name[:colour]>` (repeat it), `--force`. Remove it with `npm run host:uninstall`.

## No sample content

Everything the extension shows about your library comes from the Mac app through native messaging, and starts empty on first use:

- Spaces in Save to and in Found on this page: only the spaces you created. With none, the list says "No spaces yet. Create one in the app." and Save stays off.
- Previews: only real captures. The popup has no Recent list yet; if one comes, it is filled from the app, hidden or a short empty line when there is nothing.
- How it works shows drawings of the three steps, not saves or space names.

Test data (the three spaces of the end to end tests, fixture pages) lives only in `test/` and in the mock host. A unit test scans the shipped source for the test space names and demo words.

## How it works

```
popup ─┐                                   ┌─ content script (on demand, activeTab)
⌃⇧C ───┴─> background service worker ──────┤    picker, capture bar, Save to, Found on this page,
                │                          │    How it works, progress, HTML and CSS extraction
                │  captureVisibleTab ◀─────┘    (asks the worker for screenshots;
                │  debugger, one capture         a part taller than the window
                │                                is drawn whole by Chrome)
                ▼
     native messaging: com.designcheer.creativevault ──> Mac app ──> library folder
```

| Folder | What is in it |
| --- | --- |
| `src/background` | Service worker: routes messages, injects the content script, screenshots (crop, full size capture, stitch), native messaging client |
| `src/content` | Content script: `controller.ts` runs the flows; `extract/` reads HTML, CSS, fonts, colours and motion; `ui/` draws the overlay in one shadow root |
| `src/popup` | The mini popup: Start capturing, How it works, Settings, one status line and Open library; when saving cannot work, one line and at most one action instead of the button (`view.ts`). Until the person agrees, the consent screen instead, also as `index.html?consent` in a tab. Before either, when Chrome still runs the background of another build (the app refreshed the folder), one card with Finish update, which reloads the extension. The shortcut and the menu check the same on the page (`src/shared/build.ts`) |
| `src/shared` | Messages between the parts, restricted pages, settings |
| `src/ui` | Icons, tokens from `packages/tokens`, tiny DOM helpers |
| `../../packages/core` | Shared with the Mac app and MCP: save types, validation, folder names, colour and font helpers, the native messaging contract, Copy for AI |
| `test/unit` | Vitest |
| `test/e2e` | Playwright specs and fixtures |
| `test/mock-host` | Mock native host used by the end to end tests and `host:install` |
| `test/fixtures` | Pages the tests capture |

### Capture flows

- The mini popup: one card for the page in front, with its name and icon, a status line with a dot (Ready to capture, App not found, App not connected, Setup not finished, Update needed, Can't capture here), then Start capturing with the shortcut, or in its place one short line with at most one action (Open CreativeVault, Open Chrome extensions, Open extension settings). Under the card: Open library and the gear, only when the app is on this Mac, and the "?" for How it works. Chrome's own pages get a calm note, never a warning; right after installing it says CreativeVault is ready.
- The capture bar, at the bottom while picking: Section · Area · Motion · Image | Fonts and colours · Whole page · Link | Done. The first four choose what a click or a drag picks (Image takes images and icons); the next three save at once; Done ends. Keys 1 to 7 choose, Tab goes to the bar, ← → move along it, and Esc in the bar does what Esc does on the page. When the window is too narrow, Fonts and colours, Whole page and Link fold into More.
- Pick: hover highlights (text picks the block around it), ↑ parent, ↓ child, ← → siblings, Enter or click saves, Esc or Done stops, the shortcut again stops. In Motion mode the label says what moves. Clicks while picking never reach the page. After a part is saved, picking carries on for the next one in the same mode. While the receipt shows, C copies the save for AI and O opens it in the app (a save has no undo, so there is no U). ? shows every shortcut in a small sheet over the page (Esc closes it), and How it works lists them too. In Save to, while the search is empty, 1 to 9 save to the space in that row and N starts a new space whose name the search then takes; a key that starts a word of a space's name ("2025 Moodboard", "Nav bars") types instead, so a search for it still works, and the line under the list names only the keys that pick. Keys typed in a field of the page that took the focus back only type into the search. No shortcut fires while the focus is in a field of the page.
- Section: clean HTML document (no scripts, handlers, typed values, hidden inputs or comments; absolute URLs), the author CSS rules that apply (or computed values when the site blocks its CSS), fonts, colours, the part alone as a WebP preview (stitched for tall parts), and the visible page with the part's box on it.
- Area: drag a rectangle with the crosshair; four corner and four edge handles adjust it, dragging inside moves it, and once the pointer moves, holding it near the window's top or bottom scrolls the page, so an area can be taller than the window (a press alone never scrolls). Drawing or resizing past an edge of the page cuts the rectangle there, and the side the drag started from stays put; the page's edge is its content, never a classic scrollbar. The label reads "Area · 520 × 150" with a Save button; Return saves, Esc removes the rectangle and Esc again ends. The arrow keys move it 1 px (10 px with Shift), and Option with the arrows resizes it from its right and bottom edges. Saved as a Section whose screenshot.png and preview are exactly the rectangle (one capture when it fits the window, else Chrome's one render, else the stitch), whose box is the rectangle (its own viewport, scrolled to its corner), and whose code is the smallest element that holds it all. In a tall area, fixed bars are left out, and a sticky table head, sidebar or bottom bar inside it is drawn once, where a window as tall as the area would show it. Its fonts and colours come only from what shows inside it: not from what only touches it or lies outside, and not from what is hidden (display none, visibility hidden, opacity 0, or clipped off by a parent, like a closed menu or the next slide). These rules are for an Area only: a Section, the whole page and the Found on this page panel count the whole part, as before, so what is scrolled out of an inner scroll container or waits in a scroll reveal wrapper still counts there. Title: the nearest heading inside, else "Area on <domain>". At least 24 × 24, at most 12000 tall.
- Motion, recorded: in Motion, click a part or drag an area, and the bar offers Record (R or Return), Save timing (T, a part's timing alone) and Cancel (Esc goes back too). Record never moves the page when the area, as it will be recorded (cut to the window with room for the label and the bar), is in view already; else one instant scroll, the least that brings it in. While it records, the page works as usual, the frame turns red with "Recording this area · 0:03", and the bar shows the time, Stop and save, and Cancel (its button only), at the top when the area is near the bottom. Esc stops and saves from anywhere but a field of the page. S and Return stop and save on the bar, which Record leaves the focus on; on the page they stay the page's own (a button, a menu, a game). A window that changes size meanwhile (a browser's sharing bar, Dia's web view) never scrolls the page: the crop follows, and when the page lays itself out again (a hero as tall as the window above the area) or the browser scrolls to keep the content in place, the crop moves with the part, or with the page's element under the middle of an area drawn. The bar's tips name each key, beside the bar so they are never in the video. It stops by itself at 30 seconds, counting down the last 5. The video is only the area: Chrome lends the tab's picture (`chrome.tabCapture`), and an offscreen document crops every frame to the area at the page's density up to 2x, longest side 1600 px, 30 frames a second, no sound, under 20 MB (the bitrate gives way, never the length), MP4 (H.264) where Chrome records it, else WebM. Saved as `files.video` and `motion.video` next to the timing. Its `preview.webp` and `screenshot.png` are a frame of the video itself, the first written that is not blank (`PosterChoice`), never a screenshot taken after Save to, when the page may have scrolled or the player changed; its `box` is the recorded rectangle, the whole of that frame, as for an Area. Cancel, closing or reloading the tab, or switching tabs keeps nothing, and the page says so.
- Motion: CSS transitions, keyframes and Web Animations give duration, easing, delay, properties and trigger. JavaScript frame by frame motion is marked `trigger: script`.
- Image and icon: a preview from the file itself, the visible page with the box, and the `<img>` or `<svg>` markup.
- Fonts and colours: the Found on this page panel, every font and the palette, each one can be turned off.
- Whole page: the page stitched, with its first screen as the preview.
- Link: the page's address, title and sharing picture. Posts and videos are recognised from the address: a video on YouTube, Vimeo or TikTok, or any page whose `og:type` is a video; a post on Instagram (posts, reels), X or Twitter, Threads, Pinterest pins, Dribbble shots, Behance galleries and LinkedIn posts (`src/shared/pagePicture.ts`). They are saved as the `video` and `post` kinds; YouTube gives its own thumbnail. A post whose page names no sharing picture (x.com) shows the cover of its video: the `<video poster>`, else the post's first large picture (`src/content/post.ts`). The video itself is never downloaded; Motion records it.
- Posts in a feed (`src/content/post.ts`): a post is an article with a time stamp link (around a `<time>` or words such as "2h") whose whole address is a post's on X, Threads, Bluesky, Mastodon, LinkedIn or Instagram (`/kai/status/1`, `/@ann/113`, `/profile/kai/post/3k`). A blog's, a news site's or a Substack's article is none, whatever it links to (another `/p/` article, a month archive), so a part saved there keeps the page's address and its usual name. A part saved inside a post keeps the post's own address as `source.url`, the link around its time stamp when it is on the same site, so Open and Copy for AI reach the post, not the feed. A part in a post quoted inside another belongs to the quoted post: its author and words, and the page's address (the quote links none of its own). A Motion save, or a save of a video, is named after the post ("Mara Pod: shapes.dev hit 418k views"), never after the player's buttons or time (Play, Pause (k), Riproduci, Vollbild, 0:05, -0:05, LIVE); outside a post, the nearest heading, the page title without its site, or "Video from x.com". A part named like a button with no video by it (an icon named Settings) keeps its name.
- Save to: with one space a pick saves at once; with more, or Shift, Save to opens at the bar: type to filter, ↑ ↓, Enter, the last space first, and New space “name” for a name no space has (createSpace). Spaces are asked for when picking starts, so it never shows a loading row. It is one compact panel: what is being saved (a selection or a code block) at the top, then the search with an esc hint (the line under it turns 2 px and light while it has focus), then the spaces, each a colour dot, its name and its count, and a line at the bottom with the keys as key caps (↵ Save to Book, 1 to 8 picks, N new space). The row under the pointer or the arrows is lit with a soft fill and brighter words. It opens from its bottom edge where the bar was; the first key that filters holds its top edge instead, so the search stays put and the panel shrinks from the bottom (`src/content/ui/spacePicker.ts`, SpacePicker.pin). The same panel opens from Found on this page's space button.
- The receipt: the progress card shows only for saves over half a second; the preview lifts into the toast, which says what was kept (Code · 4 colours · 2 fonts), shows up to five colours, and has Copy for AI and Open (the app's open message, creativevault://save/<id>). It stays 8 seconds once the pointer and focus leave it.
- Errors say what happened and the one thing to do, with Try again where it helps. No app or setup not done show as picking starts. A card focuses its button for the keyboard, with no focus ring until a key is pressed. The extension pings the app on install, update and Chrome start.
- After an update: a copy of the content script left on an open tab by the old extension is taken over by the new one, which removes what it drew. A copy from a build before that takeover (814176c or earlier) that was in use cannot be reached and may still take the page's clicks, so on that tab the new copy only says "Refresh this page to use CreativeVault here". The line has no button and takes no focus, since that copy would take the click or the Return, and it goes by itself after a few seconds.

### Native messaging contract

Defined in `packages/core/src/messages.ts`. Host name `com.designcheer.creativevault`. One request per `sendNativeMessage` call: `ping`, `listSpaces`, `save` (save.json plus files as text or data URLs). Error codes: `library_missing`, `no_space`, `too_big`, `write_failed`, `bad_request`; the extension adds `not_installed`, `not_allowed`, `other_copy`, `disconnected`, `timeout`, `bad_reply`, `update_app`, `update_extension`.

The `key` in `public/manifest.json` fixes the unpacked extension's ID to `mlpepodlbdlfobmbcnfmamochhhnohgg` (`EXTENSION_ID` in core). The Chrome Web Store copy has the ID the Store gave it (`STORE_EXTENSION_ID`), because its zip leaves the key out (`npm run store-zip`, see [`docs/chrome-web-store.md`](../../docs/chrome-web-store.md)). The app's host manifest lists both in `allowed_origins`, and the app writes that manifest on every launch.

### When Chrome cannot reach the app

What the popup and the Save to notice say, checked in real Chrome by `npm run test:host-errors` (each case on its own temporary profile and host manifest):

| What happened | Chrome says | Code | Popup: status, then title and next step |
| --- | --- | --- | --- |
| App not installed | `Specified native messaging host not found.` | `not_installed` | App not found. Open the CreativeVault app once: opening it connects Chrome to your library. Not installed yet? Install CreativeVault on your Mac first, then open it |
| App installed, never opened | the same | `not_installed` | the same: opening it writes Chrome's host manifest |
| App opened once, then moved or deleted | the same (Chrome gives no other text when the manifest points at a host that is gone) | `not_installed` | the same: opening it from its new place points Chrome there |
| Another copy of the extension, with another ID (one built without the key) | `Access to the specified native messaging host is forbidden.` | `other_copy` | App not connected. This copy of the extension can't reach the app: remove it in chrome://extensions, then click Add to Chrome in the app's setup. A button opens the extensions page |
| This extension, but the manifest lacks its ID (lost, or written by an app older than the Chrome Web Store copy) | the same | `not_allowed` | App not connected. Open CreativeVault on your Mac once: the app adds the ID back on launch. The Save to notice adds: Still not working? Update CreativeVault |
| The host exits without answering | `Native host has exited.` | `disconnected` | App not answering. Open CreativeVault on your Mac, then try again |
| App opened, no library chosen yet | `ping` answers, `listSpaces` says `library_missing` | `library_missing` | Setup not finished. Open the app and choose where your library lives. Then save again |

The extension tells `other_copy` from `not_allowed` by its own ID, against `EXTENSION_IDS` in core: Chrome gives the same text for both.

### Permissions

`activeTab`, `scripting`, `storage`, `nativeMessaging`, `contextMenus`, `debugger`, `tabCapture` and `offscreen`. No host permissions and no content scripts on every page: the extension only reads a page after the user clicks the toolbar button, presses the shortcut or chooses Save selection to CreativeVault. A unit test keeps it that way.

`debugger` is used only while a part taller than the window is captured, on the tab in front: the extension attaches to that tab, holds the page at the window size the person saw (`Emulation.setDeviceMetricsOverride` with the tab's own size, since Chrome's "started debugging this browser" bar makes the window shorter for that moment), asks for one `Page.captureScreenshot` of the part beyond the window (the clip in device independent pixels, so browser zoom is covered), then puts the size back and lets go at once, also when the capture fails. Chrome lets several debugging clients share a tab, so before attaching the extension asks `chrome.debugger.getTargets()`: when DevTools or another client is on the tab, it stitches instead and never touches the device size that client may hold. It also stitches when Chrome refuses to attach. The person is told nothing either way. Store listing note: the debugger permission is used only during a capture, on the tab being saved, to draw the part the person picked; it reads nothing from the page through it.

`tabCapture` and `offscreen` are used only while Motion records an area the person chose: Chrome lends that tab's picture after the person started capturing on it, and an offscreen document records it, cropped to the area, until Stop and save, Cancel or 30 seconds. Store listing note: tabCapture and offscreen record only the area the person chose, only while the red frame shows; no sound is recorded.

## Previews, screenshot and box

The Mac app shows every save as a card: a neutral canvas with the preview inside, like an artboard. So `preview.webp` is the thing alone, sharp. `screenshot.png` is the page it came from, as it looked, and `save.json`'s `box` says where the thing is on it, so the app can outline it there ("where it came from").

| Kind | `preview.webp` | `screenshot.png` | `box` |
| --- | --- | --- | --- |
| Motion, recorded | A frame of the recording itself, the first that is not blank, at most 2400 px on the long side | The same frame at the video's size | The recorded rectangle, the whole of the frame, as for an Area |
| Section, motion timing | The part at the device pixel ratio, cropped to its border box plus an even margin for its box shadow, so it sits in the centre of the file. Where the window cuts one side, the other side is cut as much. Rounded corners are transparent when there is no shadow. Taller than the window: drawn whole by Chrome in one render through its debugger (up to 12000 CSS px tall). Before it, the part is scrolled through once, a window at a time, so what loads when scrolled to (lazy pictures and frames, pictures swapped in by an IntersectionObserver) is there, and put back exactly where it was, so what moves with the scroll is drawn where the person saw it. Reveals that play once on scroll stay as they ended. Stitched screen by screen when DevTools or another client is on the tab, or Chrome will not lend the debugger. At most 2400 px on the long side, quality 0.92. Cut where the part is as the picture is taken, measured after Chrome's half second between pictures and after our UI left, and taken again when the page moved while Chrome took it (a feed that scrolls). Never the picker outline, a hover state or a fixed site header | The visible tab at the moment of capture, at its full pixel size, with the page's fixed headers and banners as they were and none of our UI. For a part that fits the window, after it was scrolled into view if needed; for a taller part, with its top in view | Placed (see below) |
| Image | Made from the original file: the widest `srcset` candidate, at its own size up to 4096 px. An SVG file is drawn at vector size. The original itself is `image.<ext>` | The visible tab, as for a section | Placed |
| Icon | Rendered from its SVG at twice its size or more (512 px on the long side at least). `code/index.html` holds the SVG, with the page's colours and strokes inlined and sprites resolved | The visible tab, as for a section | Placed |
| Page | The first screen | The whole page, stitched (up to 12000 CSS px tall) | `width` and `height` of the page only |
| Link | The site's sharing picture, else the first screen | None | None |
| Font, colours | None. The app draws these cards from the data: family, weights and usage; hex, name, role and coverage | None | None |

What `box` means, for a placed save (all values in CSS pixels, rounded to whole pixels):

| Field | Meaning |
| --- | --- |
| `width`, `height` | The element's border box (`getBoundingClientRect`), without its shadow |
| `x`, `y` | The top left corner of that box on `screenshot.png`, measured from the screenshot's top left corner, which is the top left of the browser window (the layout viewport). Negative, or past the edges, when the part did not fit in the window (a tall part reaches past the bottom) |
| `viewportWidth`, `viewportHeight` | The area `screenshot.png` shows. Its pixel width divided by `viewportWidth` is the scale: the device pixel ratio times the browser zoom (2 on a Retina display at 100 %, 3 at 150 %). Draw the outline at `x × scale`, `y × scale`, `width × scale`, `height × scale` and clip it to the image |
| `scrollX`, `scrollY` | The page's scroll offset when `screenshot.png` was taken. `x + scrollX`, `y + scrollY` is the box's place on the whole page, the same whatever the scroll. A part in a fixed header has the same `x`, `y` at any scroll |

Either all six placing fields are there or none. Saves made before this, and page saves, have `width` and `height` only. The fields sit next to `width` and `height` in `box`, which the schema already allows; the Swift `Save.Box` keeps them in `extras` until it reads them by name.

Every save also sends the site icon as `files.favicon`, a 128 px PNG with the icon whole and centred. The extension tries `apple-touch-icon` (largest first), then icons with sizes of 64 px or more, then an SVG icon, then smaller icons, then `/favicon.ico`. The app writes `favicon.png` and fills `source.favicon`. When no icon loads, none is sent.

When a page does not let the extension read a file (another origin without CORS, a strict CSP), the image or icon falls back to a crop of the screen. The crop and scale rules are in `src/shared/crop.ts` and the icon order in `src/shared/favicon.ts`, both with unit tests.

`npm run test:sites` runs the whole flow on six real websites in Google Chrome against a built Swift host, with a temporary library and support folder, and writes a report with a small copy of every preview and favicon (see `test/sites/run.mjs`).

`npm run test:accuracy` proves a save is the element the user picked, on 18 targets on 8 real sites (cards in grids, a nav bar, a button, a part reached with ↑, a part below the fold, a part under a fixed header, a turned element, a running animation, full width heroes, an image in a link, an SVG icon, a part taller than the window away from the left edge, a page zoomed to 200 % and scrolled sideways, a page zoomed to 150 %). Under browser zoom Playwright's own screenshots are wrong, so there the element screenshot is cut from Chrome's `captureVisibleTab` by the runner. For each one it records what is meant before saving (tag, id, classes, text, the box in page coordinates and an element screenshot), picks it as a person does, then compares the outline, the `box`, the root of `code/index.html`, `preview.webp` (shape and pixels) and `screenshot.png` cut at the box, and writes the meant and saved images side by side (see `test/sites/accuracy.mjs`). It needs a debug host: the `CREATIVEVAULT_*` overrides only work in debug builds.

```bash
(cd ../mac && swift build --product creativevault-host --scratch-path .build/debug-host)
CV_REAL_HOST=../mac/.build/debug-host/debug/creativevault-host ACCURACY_OUT="$(mktemp -d)" npm run test:accuracy
```

## Motion and layout

One motion language for everything the extension draws: one curve (`--cv-ease`) and three lengths, 160 ms for small state changes, 220 ms for things that rise in, 280 ms for the side panel. Only `transform` and `opacity` move, except the outline's size.

- The picker outline glides to a new part on a soft spring (`src/content/ui/highlight.ts`, damped just under critical: 89 % of the way in 150 ms, settled in under half a second, no overshoot). Once settled it tracks the part exactly, so scrolling never lags. The size label and the key hint ride along.
- The capture bar, Save to, cards and How it works rise in and settle; the Found panel slides in a short way and fades.
- After a save the card settles into a small toast with the real preview (or the colours, the font or the site icon) and "Saved to <space>", then fades after 2.4 s.
- Reduced motion: things fade, nothing moves or scales, and the outline jumps.

Layout: tokens only, spacing on a 4 px grid (except inside keycaps, and Save to's list: a 6 px inset, 2 px between rows and a 14 px row edge), every control at least 24 px, no text under 12 px, a 2 px focus ring on every control (the Save to search shows it as a 2 px line under the field instead), and hover styles also on focus. The popup fits Chrome's 600 px limit without scrolling. `npm run test:shots` takes screenshots of every state on a light, a dark and a busy real site.

## Security

- The UI on a page lives in a closed shadow root: the page cannot read the user's spaces or counts from it.
- The background takes popup actions only from the popup page, and capture and save only from our content script in a tab's top frame. A save must follow the schema and come from the page in that tab.
- Production builds carry no test hooks; `scripts/check-dist.mjs` fails the build if one reaches `dist`. Tests use `dist-test` (`npm run build:test`).
- Every saved address (source.url, the code files, src, srcset, lazy loading attributes, CSS url()) loses secret parameters and OAuth fragments (`packages/core/src/privacy.ts`).
- Fetches of addresses a page chose (`src/shared/safeFetch.ts`): web only, never another device on the network unless it is the page itself, no cookies or referrer, redirects only within the page's site, 8 s, 8 MB for images, 512 KB for icons, 2 MB for CSS, checked while streaming, and images over 40 megapixels refused before decoding.
- A long capture stops with a clear message if the user switches tabs, so another tab never ends up in a save.
- A whole page save leaves out text that does not render; a part leaves out text hidden from eyes and screen readers at once.

## Tests

- Unit (Vitest): the receipt words and the flight, the block around text, motion hints, the bar's keys, createSpace and open (core, client, mock host), the error voice, where a part sits on screenshot.png (the box), what counts as covering a part, fetch guards, message senders, the outline spring, crop and scale rules for previews, no sample content in the shipped source, keeping tokens out of saved URLs and attributes, emoji titles, the contract version check, core types against the JSON schema (checked with ajv), ULID, folder names, colour parsing (rgb, hsl, oklch, lab, display p3), palettes, fonts, Copy for AI, native messaging client and its errors and timeout, restricted pages, manifest and extension ID, CSS text helpers, HTML cleaning, titles, and the mock host process.
- End to end (Playwright): the built extension in Chrome for Testing with the mock host installed in a fresh profile per test. Popup states (the consent screen with Agree and Not now, nothing injected before Agree from the popup, the shortcut or the menu, the consent screen in a tab, ready, app not answering, app not found, a calm Can't capture, ready on chrome://extensions, first run starting to pick after Agree, before setup, first use making its first space, no count or price), the ping on install, one click with one space and Shift for Save to, Open on the receipt, Done, focus in Save to and the Found panel, no hover state while picking, no fixed header over a saved part, a new space after `no_space` with the same id, Escape on a failed save, section with code, an exact 2x preview and the visible page with the box on the part, keyboard picking, clicks blocked, motion timing, Motion's video recording, image and icon, stitching (also a tall part away from the left edge), Found on this page, link and whole page, write errors with Try again, an older app's trial code with the general words, and the computed CSS fallback for blocked stylesheets. Every save.json is checked against `schema/save.schema.json`.

The end to end copy of the extension gets two test only permissions (`<all_urls>` and `tabs`), because a test cannot click the toolbar button to grant `activeTab`. Profiles and libraries live in the system temp folder; a failed test keeps its library and prints the path.

Against the real Mac app host: build it in debug from `apps/mac` and point the suite at it. The tests set `CREATIVEVAULT_LIBRARY` and `CREATIVEVAULT_SUPPORT_DIR` to the test's temp folder, so your library is never touched (only debug builds read those two variables).

```bash
(cd ../mac && swift build --product creativevault-host)
CV_REAL_HOST="$(cd ../mac && swift build --show-bin-path)/creativevault-host" npm run test:e2e
```

Failures come from a read only space folder and a deleted space, so they work on both hosts. One test needs the mock (an app that goes away without replying) and is skipped on the real host. After each test the fixtures check that the Swift host answered.

Not covered by automated tests: a real press of the ⌃ ⇧ C shortcut on the browser (the tests call the handler Chrome calls), and Chrome lending a tab's picture to the recorder (the recording tests give it a stand in for the tab).
