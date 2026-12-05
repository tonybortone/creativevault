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

Change when: `packages/core` needs npm dependencies, or a second part imports it. Then those parts join the npm workspaces in the root `package.json` and one root lockfile replaces theirs.

## MCP server: a Swift helper inside the app

The MCP server is `creativevault-mcp`, a Swift executable in `CreativeVault.app/Contents/MacOS`, built on CreativeVaultCore like the Chrome host. AI apps start it through their MCP settings, which Settings › AI apps writes with one click. It replaced a TypeScript server (`packages/mcp`) before that one shipped. Why:

- People install nothing else. The TypeScript server needed Node, npm and a Terminal to build it and to set each AI app up by hand.
- One click setup. The helper is always at the same place inside the app, so the app can point each AI app's settings at it, check that they still do, and take them out again.
- One implementation. The helper reads the library with the app's own code (`LibraryStore`, `LibrarySnapshot`) and gives each save the app's own Copy for AI text, so what an AI app reads cannot drift from what the app copies. Saves in folders, saves still downloading and files not on this Mac behave as they do in the app.
- Small. It needs tools only, over standard input and output, so a short JSON RPC loop replaces the SDK. It is read only, and like the Chrome host it makes no network call.

Change if: AI apps need more of MCP than tools (resources, prompts, a server over HTTP), so that an SDK pays for itself, or AI apps must reach the library without the Mac app.

## Price: free and open source

CreativeVault is free, with no save limit, and its code is public under the GNU GPL, version 3 or later. It is a showcase of the work and of building with AI, so anyone can download it, read it and build it. Payments were never set up, so nothing had to be migrated: the earlier trial and licence code is gone, and the app reads nothing it left behind (`docs/spec.md`, section 7).

Change if: never planned.

## Distribution: GitHub Releases, signed ad hoc

The app and the extension are downloaded from GitHub Releases, built by `.github/workflows/release.yml` from a `vX.Y.Z` tag. The app is signed ad hoc and not notarized, because there is no paid Apple Developer account, so people allow it once in System Settings (the README shows how). The extension is loaded unpacked, from the app's setup or from its own zip. The public key in its manifest keeps its id the same in every copy, so the Chrome host always recognises it.

Change if: an Apple Developer ID arrives (sign and notarize in the workflow), or the extension goes to the Chrome Web Store.

## Who can change the code: pull requests into main

The repository is public. Only the maintainer, @tonybortone, can push and merge. Everyone else forks and opens a pull request into `main`, which needs the code owner's review and green checks (`CONTRIBUTING.md`). Contributions come in under the same licence, GPL-3.0-or-later, with no contributor licence agreement.

Change if: more maintainers join. Add them to `.github/CODEOWNERS`.

## Brand marks for sources: Simple Icons 16.37.0

Where a save came from is shown with that site's own favicon, written by the extension. Social and portfolio sites (X, Instagram, YouTube, TikTok, Threads, Substack, Pinterest, Dribbble, Behance, Reddit, Facebook, Vimeo, Medium, Bluesky, Mastodon) have poor favicons, so the Mac app draws their real mark instead: a small app icon tile in the brand colour with a white glyph, Instagram with its own gradient. The glyphs and colours come from Simple Icons (https://simpleicons.org), npm package `simple-icons`, pinned at version 16.37.0, licence CC0 1.0. Only the SVG paths and colours are copied into the app (`apps/mac/Sources/CreativeVaultCore/Brands/BrandGlyphs.swift`, made by `apps/mac/ThirdParty/simple-icons/generate.py`); the licence and the Simple Icons disclaimer are in `apps/mac/ThirdParty/simple-icons`. The brands are trademarks of their owners and are shown only to name the source. LinkedIn is not in Simple Icons, so it shows its own favicon.

Change if: a brand owner asks us to stop, or a newer Simple Icons version changes or removes a mark. Then update the pinned version with the generator and record it here.
