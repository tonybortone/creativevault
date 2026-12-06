# Mac app

SwiftUI app for macOS 14 or later: setup flow, library, spaces, content, websites, search, save details and settings. Plus two helpers that ship inside it: `creativevault-host`, the Chrome native messaging host that writes saves into the library folder, and `creativevault-mcp`, the MCP server AI apps start to read the library.

Design: the private Figma file ([`docs/design.md`](../../docs/design.md)), pages Screens › CreativeVault · Setup, App v2 (frames 01 to 25) and App v2 · Dark. Colours come only from `packages/tokens/dist/Theme.swift` (linked into `Sources/CreativeVault/Shared/DesignSystem/Theme.swift`).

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

The app opens exactly as it does for someone using it the first time: a three screen setup, then the library. It ships no sample saves, previews or counts. Every count starts at 0, and the only space is "Inspiration", made in setup (rename it in the sidebar).

Setup, black and white: (1) welcome with "Where should your library live?" and two equal cards, nothing preselected: iCloud Drive ("Synced by Apple to your other Macs", greyed out when iCloud Drive is off) and Only on this Mac (`~/CreativeVault`, a folder iCloud never syncs), plus a small Choose another folder; Get started makes the library and the Inspiration space and opens it. (2) Add the Chrome extension, which moves on by itself when the extension pings, or Skip for now. (3) Try your first save: the save arrives live with its real preview, then the library opens.

Library, space, Recent, Starred, Content, Websites and Search all have honest empty states ("Nothing saved here yet" with Capture from a website and Import files). Cards work like a gallery: a soft panel with the save's own preview as an artboard (aspect kept, never cropped), the kind chip and the source inside, the title under it. Every preview comes from the save itself: an image save's original `image.<ext>` (SVG drawn as an image, never opened as a page), else `preview.webp` (the element alone, cropped by the extension) or `screenshot.png`, the colours as swatches, the fonts as an "Aa" specimen in the saved font file, a link's favicon and domain, an animation's video (first frame, playing on hover). "Preview missing" with the kind icon only for an unknown kind or a missing file. The Figma preview drawings are design stand ins and are not in the app.

The sample library in `Tests/CreativeVaultCoreTests/Fixtures` is only for the tests. The app never bundles or loads it.

Options for development: `--library <path>` preselects a folder in step 1 of setup (handy to keep test runs out of iCloud Drive), `--reset-setup` shows the setup flow again, `--window-size 1040x680` opens the library window at that size (1040 by 680 is the smallest), and `--reduce-motion` applies the reduced motion path (120 ms fades, no shimmer, no card growth) as if macOS asked for it. In a debug build, `--no-focus` opens the window without taking the keyboard: use it for every screenshot run, so a key typed in another app never lands in the test window. For books, `--new-book <query>` opens New Book with the query typed, `--import-highlights <file>` opens the import of a Kindle or Readwise file and `--import-confirm` imports it at once, and `CREATIVEVAULT_BOOKS_FIXTURE=<folder>` answers book searches from `search.json` and `covers/<id>.jpg` in that folder instead of Open Library (a query with "offline" in it answers as if there were no connection). Release builds ignore all four.

Motion all comes from `Motion` in `Shared/DesignSystem/Tokens.swift`: one spring (stiffness 300, damping 30) and a 120 ms fade for reduced motion. New saves spring into the grid while the others make room, a card grows into its detail view and back (Escape closes), cards lift and scale their artboard a little on hover or keyboard focus, the sidebar selection and the List, Grid, Stack highlight slide, toasts slide in and out, a downloading save has a quiet shimmer, and setup moves with a short push and lands the first save with a small settle. Spacing and padding are on the 4 px grid, and no text is under 12 pt.

Per Mac files live in `~/Library/Application Support/CreativeVault` (`config.json`, `extension.json`, `save.lock`, and `AI app backups` once the app has changed an AI app's settings file). In debug builds, `CREATIVEVAULT_SUPPORT_DIR=<folder>` uses another folder, for example while testing, and `CREATIVEVAULT_HOME=<folder>` puts the Chrome host manifest and the AI app settings the app reads and writes under that folder instead of your real setup (`CREATIVEVAULT_LIBRARY` does the same for the host's library). Release builds ignore all three. The MCP helper is the one exception: it reads `CREATIVEVAULT_LIBRARY` in every build, as one of its options.

CreativeVault is free and open source under the GNU GPL, version 3 or later: saving has no limit, and there is no licence key, account or licence check. The host takes `save.lock` around "already saved? else write", so two copies of the host that Chrome starts at once never write the same save twice. Older builds left a Keychain item (`com.designcheer.creativevault.licence`) and `licence.json`, `licence.lock` or `licence-test.json` in that folder; nothing reads them any more, and the app never deletes them. Keychain Access can remove the item. Settings › About shows the version, the licence, the copyright and a link to the source.

To get the distribution `build/CreativeVault.app`: release, universal (arm64 and x86_64, since macOS 14 includes Intel Macs), with the Chrome host, the MCP helper and the built extension inside (run `npm run build` in `apps/extension` first), signed ad hoc. There is no Apple Developer ID, so it is not notarized, and the root README explains how people open it the first time:

```bash
scripts/make-app.sh
```

It ends with `scripts/check-distribution.sh`, which fails when the MCP helper is missing or not executable, when the app, the host or the MCP helper does not answer with the version in its Info.plist (`CreativeVault --build-info` prints "CreativeVault 0.1.0", `creativevault-host --version` prints "creativevault-host, protocol 1, version 0.1.0", `creativevault-mcp --version` prints "creativevault-mcp, version 0.1.0"), when one of them is not universal, when the signature is broken, the host is not signed as `com.designcheer.creativevault.host` or the MCP helper not as `com.designcheer.creativevault.mcp`, or when the app icon, the licence (`Resources/LICENSE.txt`), the third party notices or Phosphor's notice is missing. `scripts/check-distribution.sh --self-test` checks its own version and architecture rules. With `REQUIRE_EXTENSION=1` it also fails unless the extension is inside with the key that gives its fixed id. CI runs the same steps, and `.github/workflows/release.yml` publishes the result on every release tag. For a quick local build of one architecture: `ARCHS=arm64 scripts/make-app.sh debug`.

### Your own copy in Applications

```bash
scripts/install-owner.sh
```

Builds release for this Mac in its own build folder (`.build/owner`), packages `CreativeVault.app` with the Chrome host and the MCP helper inside, checks that both answer `--version`, signs it ad hoc, replaces `/Applications/CreativeVault.app` and opens it once, so it writes the Chrome host manifest. It is the same app as the distribution build. Settings › General › Open at login starts it when you log in (off by default).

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
| `{"type":"ping","shortcut":"⌃⇧C"}` | `{"ok":true,"version":"1","kinds":[…]}`, and records the extension in `extension.json` (Settings › Capture shows Connected). `shortcut` is optional: the picker shortcut set in Chrome, kept in `extension.json` and shown wherever the app names the shortcut; a ping without it keeps the last one, an empty one clears it, and one over 32 characters is ignored. Works before setup |
| `{"type":"listSpaces"}` | `{"ok":true,"spaces":[{"name","folder","colour","count"}]}` |
| `{"type":"createSpace","name":"Moodboard"}` | `{"ok":true,"created":true,"space":{"name","folder","colour","count"}}`. The name is trimmed and takes the app's rules (1 to 100 characters, no control characters, else `bad_request`); a space with the same name ignoring case comes back with `created` false; the colour is the next one the app picks; no library is `library_missing` |
| `{"type":"open","url":"creativevault://save/<ULID>"}` | `{"ok":true}` after the app opens one of its own links (`creativevault://open`, `settings` or `save/<ULID>`, exactly as written). Anything else is `bad_request`; a valid link macOS does not take is `write_failed`. Either way the extension opens it through Chrome |
| `{"type":"save","save":{…},"files":{"screenshot","preview","html","css"}}` | `{"ok":true,"id","path":"spaces/<space>/<folder>"}` |

`screenshot` and `preview` are data URLs (`favicon` and `video` are accepted too), read strictly per slot: `preview` and `screenshot` take WebP, PNG or JPEG (up to 20 MB and 40 MB), `favicon` PNG, WebP, JPEG, GIF or ICO (up to 512 KB, no SVG), `video` WebM, MP4 or QuickTime (up to 50 MB), `image` (the original image of an image save, written as `image.<ext>`) PNG, JPEG, GIF, WebP, AVIF, SVG or ICO (up to 20 MB), and the bytes must start like the declared type. `fonts` is a list of at most 10 `{ name, data }`, each a WOFF2, WOFF, TTF or OTF of the type its name ends in (up to 5 MB), written to `fonts/<name>`; a name must be a plain file name (at most 100 characters, no `/` or `\`, not hidden, unique ignoring case), else `bad_request`. `html` and `css` must be text, up to 10 MB each. Anything else is `bad_request` (`too_big` when over a slot's size), and nothing is written. File paths in the save itself (`files`, `source.favicon`, `motion.video`) are ignored: the host sets them from the files it writes. The save `id` is an idempotency key: when a save with that id is already in the space (top level or one folder down), the host replies `ok` with its path and writes nothing. Errors: `{"ok":false,"error":{"code","message"}}` with `library_missing` (no library chosen, or its folder is missing), `no_space` (the space folder does not exist), `too_big` (files over 50 MB in total, one over its own limit, more than 10 fonts, or a message over Chrome's 64 MiB), `write_failed` (the write failed, or the library's disk does not have the save's size plus 100 MB free; the message says what is free), and `bad_request` for a message that is not JSON, has an unknown type or does not match `schema/save.schema.json`. Saving has no limit.

## The MCP helper

`creativevault-mcp` lets AI apps read the library: Claude, Claude Code, Cursor, VS Code, Windsurf, Gemini CLI and any other app that works with MCP (the Model Context Protocol). It is a Swift executable like the host, built from `Sources/CreativeVaultMCP` on CreativeVaultCore alone (`Sources/CreativeVaultCore/MCP`), so it needs no Node and links no WebKit. It sits next to the app's own executable in `CreativeVault.app/Contents/MacOS`. The AI app starts it and they speak JSON RPC 2.0, one message per line on standard input and output. It prints nothing else on standard output, writes to standard error only when something fails, and nothing listens on a port.

It only reads. It loads the library the way the app does (`LibraryStore.load()` and `LibrarySnapshot`) and never calls `prepare()`, a writer, `SaveLock`, `SyncRepair` or anything else that writes, so it creates no file anywhere, Application Support included. A file that iCloud Drive or Dropbox has not downloaded yet is asked for and left out of that answer, never waited on. The tools, their texts and their limits are in [`docs/spec.md`](../../docs/spec.md), section 6. Each save reads as the app's Copy for AI makes it, with every option on.

It finds the library again for every tool call, so a library changed in the app is picked up without restarting the AI app:

1. `--library <folder>`.
2. `CREATIVEVAULT_LIBRARY`, in every build.
3. The library chosen in setup (`libraryPath` in `config.json`).
4. iCloud Drive › CreativeVault.

```bash
swift build --product creativevault-mcp
.build/debug/creativevault-mcp --version
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"terminal","version":"1"}}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_spaces","arguments":{}}}' \
  | .build/debug/creativevault-mcp --library Tests/CreativeVaultCoreTests/Fixtures/SampleLibrary
```

`--help` lists the options. Without `printf`, the helper waits for messages until its standard input closes, as it does under an AI app. The suites in `Tests/CreativeVaultCoreTests/MCP*.swift` run whole sessions on a copy of the sample library, check that the library is unchanged afterwards, and run the built helper over real pipes when `.build/debug/creativevault-mcp` exists.

### Settings › AI apps

`AIConnections` in CreativeVaultCore (no UI) does the work. Settings › AI apps shows one row per AI app found on this Mac, with Connect, Connect again (when it is set up for another copy of CreativeVault), Remove, Show file (when its settings file cannot be edited safely) or, for Claude Code without a `claude` command that starts from the app, Copy command. The page checks every app again each time CreativeVault comes to the front. Connecting adds one entry named `creativevault` whose command is this copy's helper, with no arguments:

| App | Settings file, in the home folder | Key |
| --- | --- | --- |
| Claude | `Library/Application Support/Claude/claude_desktop_config.json` | `mcpServers` |
| Cursor | `.cursor/mcp.json` | `mcpServers` |
| VS Code | `Library/Application Support/Code/User/mcp.json` | `servers` |
| Windsurf | `.codeium/windsurf/mcp_config.json` | `mcpServers` |
| Gemini CLI | `.gemini/settings.json` | `mcpServers` |
| Claude Code | `.claude.json`, only read: connecting runs `claude mcp remove --scope user creativevault`, then `claude mcp add --scope user creativevault -- <helper>` | `mcpServers` |

- A settings file that is not JSON it can safely edit is never written: the row says so, and Show file reveals it. A key written twice counts too, since apps differ on which of the two they use.
- Every other key and server stays, though the file comes out indented with its keys sorted. Only the `creativevault` entry is added, replaced or removed, and nothing is written when nothing would change.
- Before each change to a file, it keeps the file as it was in `AI app backups/<app>.json` in Application Support, in place of the copy from the change before. An empty or missing file has no copy.
- It writes the real file behind a symbolic link, in one step, and keeps the file's permissions.
- It refuses to connect while the app runs from a disk image or a translocated copy, as the Chrome host does, and when the helper is missing.
- On launch, entries that run a `creativevault-mcp` from another place (the app moved) are pointed at this copy. Entries that run anything else, such as the earlier Node setup, are left alone.
- Copy settings puts the JSON for any other MCP app on the clipboard. Copy command shows in place of Connect or Connect again when the `claude` command is not found, or was found but could not start (an npm, pnpm or Bun install whose `node` only Terminal finds), and puts a line for Terminal there: `claude mcp remove --scope user creativevault 2>/dev/null; claude mcp add --scope user creativevault -- '<helper>'`. It works whether or not an entry is there already, and replaces one for another copy. Both buttons first check that this copy can connect (not from a disk image or a translocated copy, and with its helper), and copy nothing when it cannot.
- The app looks for `claude` in `~/.local/bin`, `~/.claude/local`, `~/.npm-global/bin`, `/opt/homebrew/bin` and `/usr/local/bin`, then where nvm, fnm, Volta, Bun, pnpm, mise and asdf install it (the newest Node first), then on the PATH of a login shell (`zsh -lc`, never an interactive one). It runs `claude` with its own folder, Homebrew's and the system's on PATH, and the version managers' folders that hold a `node`, so a `claude` installed with npm finds Node. Removing Claude Code without a `claude` command that starts says which line to run in Terminal. `~/.claude.json` is never written, so two keys there that differ only in how an accented letter is written (composed or not) do not stop it; the same key written twice still does.
- In debug builds `CREATIVEVAULT_HOME` puts every one of these files under another folder, and Claude Code is looked for and run with `HOME` set to it, so tests and debug runs never touch your real settings.

## Structure

Five targets in `Package.swift`: CreativeVaultCore, CreativeVaultRender, CreativeVault (the app), CreativeVaultHost (`creativevault-host`) and CreativeVaultMCP (`creativevault-mcp`), plus the test targets CreativeVaultCoreTests and CreativeVaultRenderTests.

```
Package.swift
Sources/
  CreativeVaultCore/          no UI, shared by the app, the two helpers and the tests
    Models/                   Save (save.json), Space (space.json), LibrarySettings (library.json), AppConfig, LibraryToolbar
    Services/                 LibraryStore, FolderWatcher (FSEvents), SearchIndex, CopyForAI,
                              Exporters (CSS, Tailwind, JSON tokens, Figma, .ase, fonts CSS), SaveLock, FolderNames, ULID
      Books/                  books and highlights: Open Library, Kindle and Readwise import, the daily review
      DesignExport/           Copy for Figma and Copy for Webflow: layered SVG, Webflow data, SVG sanitizer
      Notes/                  notes: note.md and the editor's text
      Sync/                   LibraryLocation, CloudFileProbe, NSFileCoordinator writes, SyncRepair
      Visual/                 what search learns from a save: fonts and colours from its CSS, colours and text in its pictures, motion posters, near duplicates
    NativeMessaging/          MessageFraming, NativeHost, HostManifest
    MCP/                      the MCP server: protocol, read only library access, the five tools, pictures
    AIConnections/            Settings › AI apps without the UI: finds AI apps, adds and removes the entry
    Icons/                    AppIcon: the app's icons, Phosphor path data (scripts/make-app-icons.py)
    Brands/                   BrandGlyphs: Simple Icons marks of the sites saves come from
  CreativeVaultRender/        WebKit renders of saved code: the Live tab's locked web view, the walk behind Copy for Figma
  CreativeVault/              the SwiftUI app, one folder per feature
    App/  Library/  Spaces/  SaveDetail/  Search/  Content/  Websites/  Settings/  Setup/
    Shared/DesignSystem/      Theme (tokens), Tokens (type, radius, shadow, motion), kind and space colours
    Shared/Components/        buttons, pills, banners, settings rows, previews, toolbar
  CreativeVaultHost/          main.swift of creativevault-host
  CreativeVaultMCP/           main.swift of creativevault-mcp
Icon/                         the app icon: AppIcon.icon, Assets.car, AppIcon.icns (Icon/README.md)
ThirdParty/
  phosphor/                   Phosphor Icons' MIT licence (the icons the app draws in its own views)
  simple-icons/               Simple Icons' licence, disclaimer and generate.py (the brand marks)
Tests/
  CreativeVaultCoreTests/     Swift Testing suites of CreativeVaultCore
    Fixtures/SampleLibrary/   tests only: a real library folder with 5 spaces, 13 saves, a subfolder, code, colours, fonts and a motion video
    Fixtures/KindsLibrary/    a library with prompts, a skill, code and boards, apart so the sample counts stay
    Fixtures/DesignExport/    layouts from real WebKit renders, expected SVG and Webflow data, and saves to export
    Fixtures/Books/           Kindle clippings, a Readwise export and Open Library answers
    Fixtures/Visual/          pictures for the colour, text and similarity tests (scripts/make-visual-fixtures.swift)
  CreativeVaultRenderTests/   real WebKit renders, without a window
    Fixtures/                 one folder per page to render: index.html and styles.css
scripts/
  make-app.sh                 the distribution app: release, universal, signed ad hoc, then checked
  package-app.sh              wraps a build in CreativeVault.app with the helpers, icon, extension and notices
  check-distribution.sh       fails unless the packaged app is fit to distribute
  install-owner.sh            your own copy in /Applications
  install-host.sh             the Chrome host without the app
  compile-icon.sh             Icon/AppIcon.icon into Icon/Assets.car
  icon-source-hash.sh         the hash that ties Icon/Assets.car to its AppIcon.icon
  make-app-icons.py           Phosphor SVG files into Icons/AppIcons.swift
  make-visual-fixtures.swift  draws Tests/CreativeVaultCoreTests/Fixtures/Visual
```

The library folder follows `docs/spec.md` section 1: `library.json`, `spaces/<space>/space.json`, one folder per save named `<date>-<slug>-<id>` with `save.json` written last in a staging folder and moved into place in one step. Staging stays outside the library: the volume's temporary items folder first, then the system's temporary folder (for a synced library only when it is on the same volume, so the last step is one rename), so no sync service uploads a half written save. `.creativevault/tmp` is the last fallback, never used by a synced library while another place on the same volume exists, and `prepare()` removes staging folders there that are older than a day. Search records and caches live on each Mac in `~/Library/Application Support/CreativeVault/Libraries/<hash>/`, never in the library; records an earlier build left in `.creativevault/derived` are copied there once. A folder inside a space that has no `save.json` is a folder of that space (`spaces/inspiration/heroes/`), unless its name is a save folder name or it holds `.save.json.icloud`: then it is a save still arriving, shown as a Downloading card while the app asks for it. So is a save whose `save.json` iCloud Drive, Dropbox or another provider has not downloaded yet (`CloudFileProbe`): it is never read until it is on this Mac. Symbolic links to folders are ignored, and a file path in `save.json` that leads outside its save folder, directly or through a link, is treated as missing. Imports copy the file (up to 500 MB) and keep only its name (`file:<name>`, domain "This Mac"). Deleting moves to the macOS Trash. The app rereads the folder when FSEvents reports a change, so Finder, the host and iCloud changes appear live; the code of a save is read again for search only when its files changed, and never while they are not downloaded. Every write into the library goes through `NSFileCoordinator`, so iCloud Drive and Dropbox see each change whole. In a synced library (iCloud Drive, Dropbox or another provider, `LibraryLocation`) cards, rows and the detail ask only for the files on screen (`CloudDownloads`) and show a quiet downloading placeholder until each arrives; Copy for AI and exports wait for the files they read. After a reload the app settles conflict copies from two Macs, at most every 10 seconds (`SyncRepair`): the newest change wins and the older one goes to the Trash. Setup finds a library another Mac made, and in a synced folder that is still empty it asks whether this is the first Mac before it makes one. To check the downloading states on a temporary library, start a debug build with `CREATIVEVAULT_NOT_DOWNLOADED` set to parts of paths (`linear-hero-01M7A4EEC0M9S346Q3D25VT4F5/preview.png,…`): those files act as not downloaded. `--setup-ask first-mac` (or `waiting`) with `--library <folder>` shows setup's question. Release builds ignore both.

## Notes for Xcode

- The macOS 27 SDK turns `@State` into a macro whose plugin ships only with Xcode, so views use the `State` property wrapper through `typealias ViewState` (`Shared/DesignSystem/Tokens.swift`). Swap it back to `@State` once the app builds in Xcode.
- `Package.swift` adds the Command Line Tools path of Swift Testing's macro plugin (`plugins/testing`) only when no Xcode is the active developer folder. With Xcode it adds nothing.
- An Xcode project can wrap the five targets as they are. The two helpers are already inside the app bundle and signed ad hoc (`scripts/package-app.sh`, `scripts/make-app.sh`), so only Developer ID signing and notarisation would come with it. The app icon is already in place: an Xcode target takes `Icon/AppIcon.icon` as its App Icon (named AppIcon).

## What works

- App icon: `scripts/package-app.sh` copies `Icon/Assets.car` (from `Icon/AppIcon.icon`, compiled by `scripts/compile-icon.sh` or the CI job Compile the app icon) and `Icon/AppIcon.icns` into the bundle; `swift run` shows the generic icon. See `Icon/README.md`.
- Chrome extension inside the app, until the Web Store listing exists: `scripts/package-app.sh` copies the built extension (`apps/extension/dist`, or `EXTENSION_DIST`) to `Contents/Resources/Chrome Extension`, refusing a manifest without its `key`, and warns when there is none. Setup step 2 is one Set up Chrome button: it copies the extension to `~/Library/Application Support/CreativeVault/Chrome Extension`, puts `chrome://extensions` on the clipboard, opens the browser and shows the folder in the Finder, with a three step guide (paste, Developer mode, drag the folder in). The app refreshes that folder in place after an update (`BundledExtension`). The step moves on only after a ping newer than the moment it opened, so an old `extension.json` never skips it.
- Links: the app registers `creativevault://` (`CFBundleURLTypes` in `scripts/package-app.sh`). `creativevault://open` shows the library, `creativevault://save/<id>` opens that save (or opens it as soon as it is written, if the link came first) and `creativevault://settings` shows Settings; anything else is ignored (`AppLink`).
- Library toolbar (`LibraryToolbar` in CreativeVaultCore, drawn by `LibraryToolbarControls`): Sort with the current order as a word and List, Grid, Stack on the left; New note, New book and Open Chrome on the right, 24 pt apart, 8 pt inside a group, every control 36 pt tall. Sort never moves: in Stack it is disabled and says "Stack is grouped by website". A `ViewThatFits` folds the Sort word first, then the New note and New book words, when the window is narrow. `PanelToolbarLayout` lays the buttons out first (`LibraryToolbar.controlsRoom`), so the page title that shows after scrolling only takes what they leave (`titleRoom`, `titleFit`): whole, cut short, or left out, and the buttons never fold or move as you scroll. Reading, Content, Websites, Search results and the save page use the same height and gaps; the save page says Open website (or Show in Finder) in words. Debug builds take `--websites` (the Websites page) and `--scroll-to <id>` (scrolls to a save, for checking the toolbar title).
- Capture: the black toolbar button says what it does, Open Chrome with ⌃⇧C, and opens the default browser when it is Chromium based, else the first one installed (Chrome, Arc, Dia, Brave, Edge, Chromium). Settings show only what works: no motion frame rate, cookie banner, image format or destination rows (the extension does not read them).
- Live tab (sections and pages with HTML): the saved `code/index.html` and `code/styles.css` rendered in a WKWebView with JavaScript off, a non persistent data store and no network: the document carries a Content Security Policy with `default-src 'none'`, a content rule list blocks every load but `about:` and `data:` before the document loads, and navigations away are cancelled (`LiveDocument`, `LockedWebView`). Widths 375, 768, 1280, 1440 and as captured (`box.width`), a drag handle (arrow keys step 40 px), and Compare, a slider between the 2x screenshot and the render at the captured width. Remote images and fonts do not load, by design.
- Where it came from: every save shows its site, page title and save date under the preview, with Open website (Reveal in Finder for a file from this Mac). It is also on each card and list row, in the right click menu, in the detail toolbar and on ⇧⌘O. A section or animation opens scrolled to the saved part: the link carries a text fragment (`#:~:text=`) of the first visible words of its saved HTML, encoded, only for http and https (`SourceLink`); a browser that cannot find them opens the plain page. Links, posts, videos and pages show the page itself in a plain browser window, scrolling when tall. `box` is only the part's size, so the part cannot be outlined on a page picture yet.
- Gallery cards run edge to edge: a big picture fills the card on its own background colour (the average of its edge), a tall page shows its top and fades into that colour, and a small or see through one (an icon, a button) sits in the middle with even room so it keeps its shape. Cards, list rows and stacks decode downsampled copies with ImageIO (`Thumbnail`, `CGImageSourceCreateThumbnailAtIndex`), never the full size image; while one loads, the card shows the file's edge colour from an earlier decode, or the save's main colour. The page stays in the view tree while a save is open, so Back returns to the same scroll position and the card animates home.
- Previews sit in the middle of the card and the detail stage with the same room on every side (`PreviewFit`): small things grow to a readable size, at most twice their natural size so they stay sharp; wide and tall things fit whole; a much taller section scrolls in the detail. Cut out images (a logo on a clear background) sit on the canvas without a frame, on a backing of the opposite tone when they would vanish into it (`ImageTraits`).
- Websites, one per main site (`MainSite`, `docs/spec.md` section 4): every `*.substack.com` save is in the one `substack.com` website, `twitter.com` saves sit with `x.com`, `m.youtube.com` with `youtube.com`. The Websites cards, a website's page, Stack piles, Sort by Website, the search site filter and ⌘K use the main site; a writer's name still finds the website, and ⌘K says which host matched. save.json keeps the full host, so cards, the detail, Open on… and Copy for AI still say `designnotes.substack.com`. Worked out when reading, cached per host, nothing migrated.
- Setup in three screens (black and white, first save shown live), gallery cards with previews drawn from each save, library grid, list and stack, kinds filter, starred, recent, spaces tree with folders, content (written and video), websites, ⌘K search with matched letters in bold, drop files on the window or on a space, empty space, delete dialog, the save details (section with code, animation with player and recipe, fonts, colours with exports), all settings pages, folder missing, iCloud paused, light and dark, toasts.
- AI apps: Settings › AI apps connects Claude, Claude Code, Cursor, VS Code, Windsurf and Gemini CLI to the library with one button each, and removes them again. Copy settings covers any other MCP app (see The MCP helper above), and Settings › Copy for AI links to the page.
- Copy for AI (`CopyForAI`, `CopyForAIClipboard` and `PasteCache` in CreativeVaultCore, `docs/spec.md` section 5) copies a save by what it is, the same from the card, the menus, the inspector, ⇧⌘C and the book page, as one clipboard item. Saves with code inside give their Markdown or JSON with the screenshot. An animation gives its video file and its link, nothing else: the file is a copy named after the save (an APFS clone) in `Clipboard/` in Application Support, never in the library, and only the 3 newest are kept. Links, posts, videos and images give their title and link as plain lines with their picture. The toast says what went.
- Keyboard: ⌘K search, ⌘1 to ⌘3 views, ⌘N new space, ⌘, settings, ⌘[ back, ⇧⌘C Copy for AI, ⇧⌘O open website, ⌘D star, ⌫ delete, Esc closes dialogs. Hover actions also appear on focus. Springs at 300/30, Reduce motion swaps travel for a 120 ms fade.

## Left to do

- Proposals from the logic review (envelope `space`, files as an array, no `space` in save.json, `updatedAt`) are not adopted: the contract above is the one agreed with the extension session.
- Type scale panel on the font detail (needs data that save.json does not have yet), status tags.
