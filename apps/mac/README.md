# Mac app

SwiftUI app for macOS 14 or later: setup flow, library, spaces, content, websites, search, save details, settings and licence. Plus `creativevault-host`, the Chrome native messaging host that writes saves into the library folder.

Design: Figma file `PRIVATE_FIGMA_FILE`, pages Screens › CreativeVault · Setup, App v2 (frames 01 to 25) and App v2 · Dark. Colours come only from `packages/tokens/dist/Theme.swift` (linked into `Sources/CreativeVault/Shared/DesignSystem/Theme.swift`).

## Build, run, test

Needs Swift 6 (the Command Line Tools are enough). From `apps/mac`:

```bash
swift build
```

```bash
swift test
```

```bash
swift run CreativeVault
```

### The app starts empty

The app opens exactly as it does for someone using it the first time: a three screen setup, then the library. It ships no sample saves, previews or counts. Every count starts at 0, the trial card says "20 free saves left", and the only space is "Inspiration", made in setup (rename it in the sidebar).

Setup, black and white: (1) welcome with "Where should your library live?" and two equal cards, nothing preselected: iCloud Drive ("Synced by Apple to your other Macs", greyed out when iCloud Drive is off) and Only on this Mac (`~/CreativeVault`, a folder iCloud never syncs), plus a small Choose another folder; Get started makes the library and the Inspiration space and opens it. (2) Add the Chrome extension, which moves on by itself when the extension pings, or Skip for now. (3) Try your first save: the save arrives live with its real preview, then the library opens.

Library, space, Recent, Starred, Content, Websites and Search all have honest empty states ("Nothing saved here yet" with Capture from a website and Import files). Cards work like a gallery: a soft panel with the save's own preview as an artboard (aspect kept, never cropped), the kind chip and the source inside, the title under it. Every preview comes from the save itself: an image save's original `image.<ext>` (SVG drawn as an image, never opened as a page), else `preview.webp` (the element alone, cropped by the extension) or `screenshot.png`, the colours as swatches, the fonts as an "Aa" specimen in the saved font file, a link's favicon and domain, an animation's video (first frame, playing on hover). "Preview missing" with the kind icon only for an unknown kind or a missing file. The Figma preview drawings are design stand ins and are not in the app.

The sample library in `Tests/CreativeVaultCoreTests/Fixtures` is only for the tests. The app never bundles or loads it.

Options for development: `--library <path>` preselects a folder in step 1 of setup (handy to keep test runs out of iCloud Drive), `--reset-setup` shows the setup flow again, `--window-size 1040x680` opens the library window at that size (1040 by 680 is the smallest), and `--reduce-motion` applies the reduced motion path (120 ms fades, no shimmer, no card growth) as if macOS asked for it. In a debug build, `--no-focus` opens the window without taking the keyboard: use it for every screenshot run, so a key typed in another app never lands in the test window. For books, `--new-book <query>` opens New Book with the query typed, `--import-highlights <file>` opens the import of a Kindle or Readwise file and `--import-confirm` imports it at once, and `CREATIVEVAULT_BOOKS_FIXTURE=<folder>` answers book searches from `search.json` and `covers/<id>.jpg` in that folder instead of Open Library (a query with "offline" in it answers as if there were no connection). Release builds ignore all four.

Motion all comes from `Motion` in `Shared/DesignSystem/Tokens.swift`: one spring (stiffness 300, damping 30) and a 120 ms fade for reduced motion. New saves spring into the grid while the others make room, a card grows into its detail view and back (Escape closes), cards lift and scale their artboard a little on hover or keyboard focus, the sidebar selection and the List, Grid, Stack highlight slide, toasts slide in and out, a downloading save has a quiet shimmer, and setup moves with a short push and lands the first save with a small settle. Spacing and padding are on the 4 px grid, and no text is under 12 pt.

Per Mac files live in `~/Library/Application Support/CreativeVault` (`config.json`, `extension.json`, `licence.lock`). In debug builds, `CREATIVEVAULT_SUPPORT_DIR=<folder>` uses another folder, for example while testing, and `CREATIVEVAULT_HOME=<folder>` puts the Chrome host manifest the app writes under that folder instead of your real Chrome setup (`CREATIVEVAULT_LIBRARY` does the same for the host's library). Release builds ignore all three.

The licence record (the save counter and the activation) lives in the login Keychain, item `com.designcheer.creativevault.licence`, not synchronised, readable by the app and its host. A count left in an old `licence.json` is carried over once. Only an activation that a `LicenceVerifier` accepts unlocks the app; activations come from Polar licence keys (`PolarRecordVerifier`); a build without Polar settings unlocks nothing. Debug builds started with `CREATIVEVAULT_SUPPORT_DIR` keep the record in `licence-test.json` in that folder instead, so tests never touch the real count; release builds ignore the variable. `CREATIVEVAULT_KEYCHAIN_TESTS=1 swift test` also runs the test against the real Keychain.

The Polar settings are public values only (the organization id, the purchase page and the checkout link), in `Config/polar-production.env` and `Config/polar-sandbox.env`. Both are empty until the Polar account exists, so builds print "polar off" (`CreativeVault --build-info`, `creativevault-host --version`) and nothing unlocks, as before. `package-app.sh` writes them into Info.plist; `POLAR_ENV=sandbox scripts/make-app.sh debug` makes a test build against Polar's sandbox, and a release build refuses anything but production. Restore purchase checks the key with Polar, then the app checks about once a day; offline it trusts the record, and only 3 definite answers over 72 hours turn a Mac off. To try it by hand without the real Keychain, start a debug build with its own `CREATIVEVAULT_SUPPORT_DIR`, `CREATIVEVAULT_HOME` and a temporary library, and set `CREATIVEVAULT_POLAR_ENV=sandbox`, `CREATIVEVAULT_POLAR_ORG`, `CREATIVEVAULT_POLAR_PORTAL`, plus `CREATIVEVAULT_MACHINE_FINGERPRINT` and `CREATIVEVAULT_MACHINE_NAME` for each simulated Mac and `CREATIVEVAULT_NOW_OFFSET` (seconds) to move its clock. Release builds ignore them all.

To get the distribution `build/CreativeVault.app` (unsigned, until Xcode takes over signing): release, universal (arm64 and x86_64, since macOS 14 includes Intel Macs), with the Chrome host inside:

```bash
scripts/make-app.sh
```

It ends with `scripts/check-distribution.sh`, which fails when the app or the host is an owner build (`CreativeVault --build-info`, `creativevault-host --version`) or either is not universal, when the two print different Polar settings, when a sandbox build is not allowed (`ALLOW_SANDBOX=1`, which `make-app.sh` sets for `POLAR_ENV=sandbox`), when `REQUIRE_PAYMENTS=1` finds no production organization id, or when a Polar access token is inside. CI runs the same two steps. For a quick local build of one architecture: `ARCHS=arm64 scripts/make-app.sh debug`.

### Owner build (free, on your own Mac)

```bash
scripts/install-owner.sh
```

Builds release with `-D CREATIVEVAULT_OWNER` in its own build folder (`.build/owner`), packages `CreativeVault.app` with the Chrome host inside, signs it ad hoc, replaces `/Applications/CreativeVault.app` and opens it once, so it writes the Chrome host manifest. The owner build is licensed with no save limit, in the app and in the host, but only on this Mac: the script compiles in a fingerprint of this Mac's hardware UUID (a hash, never the UUID itself, in a git ignored file it removes afterwards), and on any other Mac the binary behaves like the standard build. `creativevault-host --version` says "owner build, this Mac". Only this compile flag makes it; no file can, and it is never distributed. Settings › General › Open at login starts it when you log in (off by default).

## Install the messaging host

The app does this itself: on every launch, and again in the setup Chrome step, it points `com.designcheer.creativevault.json` at the `creativevault-host` next to its own executable (`CreativeVault.app/Contents/MacOS`), for the extension id `mlpepodlbdlfobmbcnfmamochhhnohgg`. It rewrites the file when the app has moved, keeps ids another tool added, and shows an error when the file cannot be written. Without the app, for example while working on the extension alone:

```bash
scripts/install-host.sh
```

This builds `creativevault-host` in release mode, copies it to `~/Library/Application Support/CreativeVault/bin` and writes `com.designcheer.creativevault.json` into `~/Library/Application Support/Google/Chrome/NativeMessagingHosts` (and into Chrome Beta, Canary, Chromium, Brave, Edge, Arc and Dia when they are installed). By default it allows the unpacked dev extension `mlpepodlbdlfobmbcnfmamochhhnohgg`. Pass other ids to allow them: `scripts/install-host.sh <id> <id>`. Restart Chrome afterwards.

The host can also do it by itself: `creativevault-host --install <id>`, or `--print-manifest <id>` to see the JSON.

### Contract

The full contract is `docs/messaging.md`. Each message is UTF8 JSON after a 32 bit little endian length. The host reads the library path from `config.json` (or `CREATIVEVAULT_LIBRARY`) for every message.

| Request | Reply |
| --- | --- |
| `{"type":"ping","shortcut":"⌃⇧C"}` | `{"ok":true,"version":"1","freeSavesLeft":N}` (`freeSavesLeft` left out once licensed), and records the extension in `extension.json` (Settings › Capture shows Connected). `shortcut` is optional: the picker shortcut set in Chrome, kept in `extension.json` and shown wherever the app names the shortcut; a ping without it keeps the last one, an empty one clears it, and one over 32 characters is ignored. Works before setup |
| `{"type":"listSpaces"}` | `{"ok":true,"spaces":[{"name","folder","colour","count"}]}` |
| `{"type":"createSpace","name":"Moodboard"}` | `{"ok":true,"created":true,"space":{"name","folder","colour","count"}}`. The name is trimmed and takes the app's rules (1 to 100 characters, no control characters, else `bad_request`); a space with the same name ignoring case comes back with `created` false; the colour is the next one the app picks; no library is `library_missing` |
| `{"type":"open","url":"creativevault://save/<ULID>"}` | `{"ok":true}` after the app opens one of its own links (`creativevault://open`, `settings` or `save/<ULID>`, exactly as written). Anything else is `bad_request`; a valid link macOS does not take is `write_failed`. Either way the extension opens it through Chrome |
| `{"type":"save","save":{…},"files":{"screenshot","preview","html","css"}}` | `{"ok":true,"id","path":"spaces/<space>/<folder>"}` |

`screenshot` and `preview` are data URLs (`favicon` and `video` are accepted too), read strictly per slot: `preview` and `screenshot` take WebP, PNG or JPEG (up to 20 MB and 40 MB), `favicon` PNG, WebP, JPEG, GIF or ICO (up to 512 KB, no SVG), `video` WebM, MP4 or QuickTime (up to 50 MB), `image` (the original image of an image save, written as `image.<ext>`) PNG, JPEG, GIF, WebP, AVIF, SVG or ICO (up to 20 MB), and the bytes must start like the declared type. `fonts` is a list of at most 10 `{ name, data }`, each a WOFF2, WOFF, TTF or OTF of the type its name ends in (up to 5 MB), written to `fonts/<name>`; a name must be a plain file name (at most 100 characters, no `/` or `\`, not hidden, unique ignoring case), else `bad_request`. `html` and `css` must be text, up to 10 MB each. Anything else is `bad_request` (`too_big` when over a slot's size), and nothing is written. File paths in the save itself (`files`, `source.favicon`, `motion.video`) are ignored: the host sets them from the files it writes. The save `id` is an idempotency key: when a save with that id is already in the space (top level or one folder down), the host replies `ok` with its path and writes and counts nothing, before the trial check. Errors: `{"ok":false,"error":{"code","message"}}` with `library_missing` (no library chosen, or its folder is missing), `no_space` (the space folder does not exist), `too_big` (files over 50 MB in total, one over its own limit, more than 10 fonts, or a message over Chrome's 64 MiB), `write_failed` (the write failed, or the library's disk does not have the save's size plus 100 MB free; the message says what is free), `trial_ended`, and `bad_request` for a message that is not JSON, has an unknown type or does not match `schema/save.schema.json`. Every new save counts towards the 20 free saves.

## Structure

```
Package.swift
Sources/
  CreativeVaultCore/          no UI, shared by the app, the host and the tests
    Models/                   Save (save.json), Space (space.json), LibrarySettings (library.json), AppConfig
    Services/                 LibraryStore, FolderWatcher (FSEvents), SearchIndex, CopyForAI,
                              Exporters (CSS, Tailwind, JSON tokens, Figma, .ase, fonts CSS), Licence, FolderNames, ULID
    NativeMessaging/          MessageFraming, NativeHost, HostManifest
    Icons/                    AppIcon: the app's icons, Phosphor path data (scripts/make-app-icons.py)
  CreativeVaultHost/          main.swift of creativevault-host
  CreativeVault/              the SwiftUI app, one folder per feature
    App/  Library/  Spaces/  SaveDetail/  Search/  Content/  Websites/  Settings/  Setup/  Licence/
    Shared/DesignSystem/      Theme (tokens), Tokens (type, radius, shadow, motion), kind and space colours
    Shared/Components/        buttons, pills, banners, settings rows, previews, toolbar
ThirdParty/phosphor/          Phosphor Icons' MIT licence (the icons the app draws in its own views)
Tests/CreativeVaultCoreTests/ swift-testing suites
  Fixtures/SampleLibrary/     tests only: a real library folder with 5 spaces, 13 saves, a subfolder, code, colours, fonts and a motion video
scripts/                      make-app.sh, install-host.sh, compile-icon.sh, icon-source-hash.sh, make-app-icons.py
```

The library folder follows `docs/spec.md` section 1: `library.json`, `spaces/<space>/space.json`, one folder per save named `<date>-<slug>-<id>` with `save.json` written last in a staging folder and moved into place in one step. Staging stays outside the library: the volume's temporary items folder first, then the system's temporary folder (for a synced library only when it is on the same volume, so the last step is one rename), so no sync service uploads a half written save. `.creativevault/tmp` is the last fallback, never used by a synced library while another place on the same volume exists, and `prepare()` removes staging folders there that are older than a day. Search records and caches live on each Mac in `~/Library/Application Support/CreativeVault/Libraries/<hash>/`, never in the library; records an earlier build left in `.creativevault/derived` are copied there once. A folder inside a space that has no `save.json` is a folder of that space (`spaces/inspiration/heroes/`), unless its name is a save folder name or it holds `.save.json.icloud`: then it is a save still arriving, shown as a Downloading card while the app asks for it. So is a save whose `save.json` iCloud Drive, Dropbox or another provider has not downloaded yet (`CloudFileProbe`): it is never read until it is on this Mac. Symbolic links to folders are ignored, and a file path in `save.json` that leads outside its save folder, directly or through a link, is treated as missing. Imports copy the file (up to 500 MB) and keep only its name (`file:<name>`, domain "This Mac"). Deleting moves to the macOS Trash. The app rereads the folder when FSEvents reports a change, so Finder, the host and iCloud changes appear live; the code of a save is read again for search only when its files changed, and never while they are not downloaded. Every write into the library goes through `NSFileCoordinator`, so iCloud Drive and Dropbox see each change whole. In a synced library (iCloud Drive, Dropbox or another provider, `LibraryLocation`) cards, rows and the detail ask only for the files on screen (`CloudDownloads`) and show a quiet downloading placeholder until each arrives; Copy for AI and exports wait for the files they read. After a reload the app settles conflict copies from two Macs, at most every 10 seconds (`SyncRepair`): the newest change wins and the older one goes to the Trash. Setup finds a library another Mac made, and in a synced folder that is still empty it asks whether this is the first Mac before it makes one. To check the downloading states on a temporary library, start a debug build with `CREATIVEVAULT_NOT_DOWNLOADED` set to parts of paths (`linear-hero-01M7A4EEC0M9S346Q3D25VT4F5/preview.png,…`): those files act as not downloaded. `--setup-ask first-mac` (or `waiting`) with `--library <folder>` shows setup's question. Release builds ignore both.

## Notes for Xcode

- The macOS 27 SDK turns `@State` into a macro whose plugin ships only with Xcode, so views use the `State` property wrapper through `typealias ViewState` (`Shared/DesignSystem/Tokens.swift`). Swap it back to `@State` once the app builds in Xcode.
- `Package.swift` adds the Command Line Tools path of Swift Testing's macro plugin (`plugins/testing`) only when no Xcode is the active developer folder. With Xcode it adds nothing.
- An Xcode project can wrap the three targets as they are. Signing, notarisation and shipping the host inside the app bundle come with it. The app icon is already in place: an Xcode target takes `Icon/AppIcon.icon` as its App Icon (named AppIcon).

## What works

- App icon: `scripts/package-app.sh` copies `Icon/Assets.car` (from `Icon/AppIcon.icon`, compiled by `scripts/compile-icon.sh` or the CI job Compile the app icon) and `Icon/AppIcon.icns` into the bundle; `swift run` shows the generic icon. See `Icon/README.md`.
- Chrome extension inside the app, until the Web Store listing exists: `scripts/package-app.sh` copies the built extension (`apps/extension/dist`, or `EXTENSION_DIST`) to `Contents/Resources/Chrome Extension`, refusing a manifest without its `key`, and warns when there is none. Setup step 2 is one Set up Chrome button: it copies the extension to `~/Library/Application Support/CreativeVault/Chrome Extension`, puts `chrome://extensions` on the clipboard, opens the browser and shows the folder in the Finder, with a three step guide (paste, Developer mode, drag the folder in). The app refreshes that folder in place after an update (`BundledExtension`). The step moves on only after a ping newer than the moment it opened, so an old `extension.json` never skips it.
- Links: the app registers `creativevault://` (`CFBundleURLTypes` in `scripts/package-app.sh`). `creativevault://open` shows the library, `creativevault://save/<id>` opens that save (or opens it as soon as it is written, if the link came first) and `creativevault://settings` shows Settings; anything else is ignored (`AppLink`).
- Library toolbar (`LibraryToolbar` in CreativeVaultCore, drawn by `LibraryToolbarControls`): Sort with the current order as a word and List, Grid, Stack on the left; New note, New book and Open Chrome on the right, 24 pt apart, 8 pt inside a group, every control 36 pt tall. Sort never moves: in Stack it is disabled and says "Stack is grouped by website". A `ViewThatFits` folds the Sort word first, then the New note and New book words, when the window is narrow. `PanelToolbarLayout` lays the buttons out first (`LibraryToolbar.controlsRoom`), so the page title that shows after scrolling only takes what they leave (`titleRoom`, `titleFit`): whole, cut short, or left out, and the buttons never fold or move as you scroll. Reading, Content, Websites, Search results and the save page use the same height and gaps; the save page says Open website (or Show in Finder) in words. Debug builds take `--websites` (the Websites page) and `--scroll-to <id>` (scrolls to a save, for checking the toolbar title).
- Capture: the black toolbar button says what it does, Open Chrome with ⌃⇧C, and opens the default browser when it is Chromium based, else the first one installed (Chrome, Arc, Dia, Brave, Edge, Chromium). Settings show only what works: no motion frame rate, cookie banner, image format or destination rows (the extension does not read them), and AI connections is one line about 1.1.
- Live tab (sections and pages with HTML): the saved `code/index.html` and `code/styles.css` rendered in a WKWebView with JavaScript off, a non persistent data store and no network: the document carries a Content Security Policy with `default-src 'none'`, a content rule list blocks every load but `about:` and `data:` before the document loads, and navigations away are cancelled (`LiveDocument`, `LockedWebView`). Widths 375, 768, 1280, 1440 and as captured (`box.width`), a drag handle (arrow keys step 40 px), and Compare, a slider between the 2x screenshot and the render at the captured width. Remote images and fonts do not load, by design.
- Where it came from: every save shows its site, page title and save date under the preview, with Open website (Reveal in Finder for a file from this Mac). It is also on each card and list row, in the right click menu, in the detail toolbar and on ⇧⌘O. A section or animation opens scrolled to the saved part: the link carries a text fragment (`#:~:text=`) of the first visible words of its saved HTML, encoded, only for http and https (`SourceLink`); a browser that cannot find them opens the plain page. Links, posts, videos and pages show the page itself in a plain browser window, scrolling when tall. `box` is only the part's size, so the part cannot be outlined on a page picture yet.
- Gallery cards run edge to edge: a big picture fills the card on its own background colour (the average of its edge), a tall page shows its top and fades into that colour, and a small or see through one (an icon, a button) sits in the middle with even room so it keeps its shape. Cards, list rows and stacks decode downsampled copies with ImageIO (`Thumbnail`, `CGImageSourceCreateThumbnailAtIndex`), never the full size image; while one loads, the card shows the file's edge colour from an earlier decode, or the save's main colour. The page stays in the view tree while a save is open, so Back returns to the same scroll position and the card animates home.
- Previews sit in the middle of the card and the detail stage with the same room on every side (`PreviewFit`): small things grow to a readable size, at most twice their natural size so they stay sharp; wide and tall things fit whole; a much taller section scrolls in the detail. Cut out images (a logo on a clear background) sit on the canvas without a frame, on a backing of the opposite tone when they would vanish into it (`ImageTraits`).
- Websites, one per main site (`MainSite`, `docs/spec.md` section 4): every `*.substack.com` save is in the one `substack.com` website, `twitter.com` saves sit with `x.com`, `m.youtube.com` with `youtube.com`. The Websites cards, a website's page, Stack piles, Sort by Website, the search site filter and ⌘K use the main site; a writer's name still finds the website, and ⌘K says which host matched. save.json keeps the full host, so cards, the detail, Open on… and Copy for AI still say `designnotes.substack.com`. Worked out when reading, cached per host, nothing migrated.
- Setup in three screens (black and white, first save shown live), gallery cards with previews drawn from each save, library grid, list and stack, kinds filter, starred, recent, spaces tree with folders, content (written and video), websites, ⌘K search with matched letters in bold, drop files on the window or on a space, empty space, delete dialog, the save details (section with code, animation with player and recipe, fonts, colours with exports), all settings pages, licence, trial ended, folder missing, iCloud paused, light and dark, toasts.
- Copy for AI (`CopyForAI`, `CopyForAIClipboard` and `PasteCache` in CreativeVaultCore, `docs/spec.md` section 5) copies a save by what it is, the same from the card, the menus, the inspector, ⇧⌘C and the book page, as one clipboard item. Saves with code inside give their Markdown or JSON with the screenshot. An animation gives its video file and its link, nothing else: the file is a copy named after the save (an APFS clone) in `Clipboard/` in Application Support, never in the library, and only the 3 newest are kept. Links, posts, videos and images give their title and link as plain lines with their picture. The toast says what went.
- Keyboard: ⌘K search, ⌘1 to ⌘3 views, ⌘N new space, ⌘, settings, ⌘[ back, ⇧⌘C Copy for AI, ⇧⌘O open website, ⌘D star, ⌫ delete, Esc closes dialogs. Hover actions also appear on focus. Springs at 300/30, Reduce motion swaps travel for a 120 ms fade.

## Left to do

- Payments: the licence key dialog cannot activate a key yet (provider not chosen, `docs/decisions.md`). Counting and the Trial ended state work.
- AI connections: the MCP server is version 1.1, so Connect explains that and points to Copy for AI.
- Proposals from the logic review (envelope `space`, files as an array, no `space` in save.json, `updatedAt`, NSFileCoordinator, keeping unknown save.json fields) are not adopted: the contract above is the one agreed with the extension session.
- Type scale panel on the font detail (needs data that save.json does not have yet), status tags.
