# Decisions

Each entry: what we chose, why, and what would make us change it.

## Mac app: SwiftUI

Native look and feel matches the Apple style of the design, small app size, direct access to iCloud Drive folders and the system share and file pickers. Swift 6 is installed. The app builds with Swift Package Manager. Releases are signed ad hoc and not notarized, on purpose (see Distribution below).

Change if: we need Windows soon. Then Tauri with a web UI is the fallback.

## Chrome extension: TypeScript, Manifest V3

Required by Chrome. Uses `activeTab` and `scripting` to read the selected element, `tabs.captureVisibleTab` for screenshots, `tabCapture` and `offscreen` to record an area in Motion (cropped to the area, never the debugger's screencast, which would show the debugging bar for the whole recording), and `debugger` for one full size capture of a part taller than the window (`Page.captureScreenshot` beyond the window, attached for that capture only, stitching when DevTools or another client is on the tab or Chrome refuses).

## Extension to app: Chrome native messaging

The Mac app installs a native messaging host. The extension sends each save to it and the app writes it to the library folder. No local web server, nothing listens on a port.

Change if: native messaging proves unreliable. Fallback: the extension writes to Downloads and the app imports from there.

## Library: a plain folder

One folder per space, one folder per save with a `save.json` and its files (see `docs/spec.md`). The user can open it in Finder, sync it with iCloud, back it up with Time Machine. The app may keep a search index next to it, but the folder is always the truth.

## Node parts: npm, one lockfile per part for now

The Node parts with dependencies (the extension and the landing) use npm and commit their own `package-lock.json`. The parts are built on separate branches, so separate lockfiles merge without conflicts. `npm run check` installs and checks each part on its own.

`packages/core` is source only, with no dependencies. The extension imports it through a path alias (`tsconfig.json` paths and the Vite alias) and runs its tests, so it needs no install of its own.

Change when: `packages/core` needs npm dependencies, or a second part (the MCP server) imports it. Then those parts join the npm workspaces in the root `package.json` and one root lockfile replaces theirs.

## MCP server: TypeScript

The Model Context Protocol SDK is most mature in TypeScript. The server reads the library folder and is read only by default. It ships inside the Mac app and is started by AI apps through their MCP settings.

## Price: free and open source

CreativeVault is free, with no save limit, and its code is public under the GNU GPL, version 3 or later. It is a showcase of the work and of building with AI, so anyone can download it, read it and build it. Payments were never set up, so nothing had to be migrated: the earlier trial and licence code is gone, and the app reads nothing it left behind (`docs/spec.md`, section 7).

Change if: never planned.

## Distribution: GitHub Releases, signed ad hoc

The app and the extension are downloaded from GitHub Releases, built by `.github/workflows/release.yml` from a `vX.Y.Z` tag. The app is signed ad hoc and not notarized, because there is no paid Apple Developer account, so people allow it once in System Settings (the README shows how). The extension is loaded unpacked, from the app's setup or from its own zip. The public key in its manifest keeps its id the same in every copy, so the Chrome host always recognises it.

Change if: an Apple Developer ID arrives (sign and notarize in the workflow).

## Chrome Web Store: a second id, sent by each release

The extension also goes to the Chrome Web Store, so people can install it without Developer mode and get updates on their own. Nobody holds the private key behind the unpacked id, and the Store refuses a new item with a `key`, so the Store copy has an id of its own. The app lets in both ids, each written once in TypeScript and once in Swift and checked against the other by `npm run check -- root`. The unpacked copy keeps its id, so development, the tests and the app's own setup do not change.

Each release uploads its Store zip and submits it for review, after the GitHub release is out, so the app that knows the Store id always ships first (`.github/workflows/chrome-web-store.yml`). The workflow signs in through Workload Identity Federation, with no stored secret, or an OAuth refresh token kept in a protected environment. The steps are in [`chrome-web-store.md`](chrome-web-store.md).

Change if: the Store refuses the item, or the app's setup moves to the Store copy (then the unpacked copy stays for development only).

## Consent before the first capture

The Chrome Web Store asks for a prominent disclosure inside the extension and an affirmative choice before any user data is read, also when it stays on the device. So the extension shows a consent screen in its popup and reads no page until the person chooses Agree. The gate is in the background, where every capture starts, not in the content script, which would already be on the page. The content script only checks that the background is from its own build: after the app refreshes the extension's folder while Chrome is open, an older background, which may not ask, would start the new content script. It then reads nothing and says to finish the update in the popup (`src/shared/build.ts`). The stored value is the version of the screen agreed to, so a change to what the extension keeps can ask again (`CONSENT_VERSION`).

The screen says pictures, fonts and styles are fetched without cookies, so the page itself never fetches anything again for a capture: copies of a part are built in a document with no window (`quietDocument`), and thumbnails, font samples and SVG pictures are drawn from what the page already loaded. What the page may not draw, the background fetches without cookies.

Change if: the Store's rules change, or a later version reads something the screen does not name.

## Who can change the code: pull requests into main

The repository is public. Only the maintainer, @tonybortone, can push and merge. Everyone else forks and opens a pull request into `main`, which needs the code owner's review and green checks (`CONTRIBUTING.md`). Contributions come in under the same licence, GPL-3.0-or-later, with no contributor licence agreement.

Change if: more maintainers join. Add them to `.github/CODEOWNERS`.

## Brand marks for sources: Simple Icons 16.37.0

Where a save came from is shown with that site's own favicon, written by the extension. Social and portfolio sites (X, Instagram, YouTube, TikTok, Threads, Substack, Pinterest, Dribbble, Behance, Reddit, Facebook, Vimeo, Medium, Bluesky, Mastodon) have poor favicons, so the Mac app draws their real mark instead: a small app icon tile in the brand colour with a white glyph, Instagram with its own gradient. The glyphs and colours come from Simple Icons (https://simpleicons.org), npm package `simple-icons`, pinned at version 16.37.0, licence CC0 1.0. Only the SVG paths and colours are copied into the app (`apps/mac/Sources/CreativeVaultCore/Brands/BrandGlyphs.swift`, made by `apps/mac/ThirdParty/simple-icons/generate.py`); the licence and the Simple Icons disclaimer are in `apps/mac/ThirdParty/simple-icons`. The brands are trademarks of their owners and are shown only to name the source. LinkedIn is not in Simple Icons, so it shows its own favicon.

Change if: a brand owner asks us to stop, or a newer Simple Icons version changes or removes a mark. Then update the pinned version with the generator and record it here.

## Mac app look: after marked.dev

In December 2026 the Mac app's look was refreshed after marked.dev, a calm, picture first bookmarking app, and a motion reference video saved in the library. We took its principles, not its brand: the picture is the card, rings instead of borders, surfaces one luminance step apart, controls told apart by fill, a wide soft shadow only on what floats, quiet two tone type at 13 points, tight even gutters, and dialogs over a blurred veil. `docs/design.md`, "The look", lists them with the tokens that carry them.

New tokens are only added, never changed, because the extension and the landing read the same CSS: `radius.tile` (16) and the `ring`, `lift` and `dialog` shadows in `packages/tokens/tokens.json`, and in Swift `Radius.tile`, `View.ring`, `liftShadow`, `Theme.lineRing` and the control fills in `Tokens.swift`. Every text colour still reaches 4.5 on every fill it sits on.

Change if: the cards stop being mostly pictures (a text heavy library would want the panel back), or the tokens move to Figma variables that cover rings and fills.

## A whole space for an AI: one PDF

Copy for AI on a space or a folder makes one PDF and puts that single file on the clipboard. Reasons, from the limits each chat publishes in December 2026:

- A browser chat takes the first item of a paste, and Claude takes 20 files a message, so loose pictures would leave most of a space behind. A zip is not looked into.
- Claude looks at every page of a PDF of up to 100 pages, pictures and words; past that it reads the words only (https://support.claude.com/en/articles/8241126 and https://platform.claude.com/docs/en/build-with-claude/pdf-support). Each page costs at most 1,568 tokens to look at, whatever is on it, so a page is drawn at about the size Claude sees and the words are real text.
- No chat plays an animation's video from a PDF, so it goes as frames with their times.

The file stops at 100 pages and about 130,000 tokens, because a chat commonly holds 200,000 and needs room for the conversation. ChatGPT reads the words of a PDF on every plan and its pictures only on some, so there the details and the code still help and the pictures may not.

An AI connected through the MCP server does not need this: it reads the space by itself.

Change if: a chat takes many files in one paste, or Claude's limits change. Then change the constants in `SpaceForAI`.
