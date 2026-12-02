# CreativeVault

Save any part of any website, with its code and its motion, into a library that lives in a plain folder on your Mac. Give any save to your AI with Copy for AI: it pastes the section with its code, fonts, colours and screenshot into any chat.

CreativeVault is a Mac app and a Chrome extension. It is free and open source under the GNU GPL, version 3 or later. Made by DesignCheer, built by [@tonybortone](https://github.com/tonybortone).

## Install with one command

Paste this in Terminal, or ask your AI to run it (Claude Code, Codex, Cursor or any assistant that can use your Terminal):

```bash
curl -fsSL https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh | sh
```

It downloads the latest release from GitHub, checks it against the release's checksums and the app's signature, puts CreativeVault in Applications (replacing an older copy), and opens it so its setup starts. It never uses sudo. Read [`scripts/install.sh`](scripts/install.sh) first if you like: it is short.

Installed this way, CreativeVault opens with no macOS warning: macOS stops the first open only of apps a browser downloaded, and the steps under [Open the app the first time](#open-the-app-the-first-time) are not needed. The Chrome extension still needs one step in Chrome, below: setup walks you through it.

A prompt for your AI: "Install CreativeVault on this Mac by running `curl -fsSL https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh | sh` in Terminal, then tell me when its setup window opens."

## Download

Or get the [latest release](https://github.com/tonybortone/creativevault/releases/latest). Each release has three files:

| File | What it is |
| --- | --- |
| `CreativeVault-<version>-mac.zip` | The Mac app, for macOS 14 or later, on Apple silicon and Intel. The Chrome extension is inside it too |
| `CreativeVault-<version>-chrome-extension.zip` | The same Chrome extension on its own, to load by hand |
| `SHA256SUMS.txt` | Checksums of both zips |

To check the downloads, put the three files in one folder and run `shasum -a 256 -c SHA256SUMS.txt` there. Both lines should end in OK.

Safari opens zips on its own: with "Open safe files after downloading" on (the default), it unzips both files and moves the zips to the Bin. Your Downloads folder then holds CreativeVault and the CreativeVault Chrome Extension folder, and the checksums cannot be checked. To keep the zips, turn that option off in Safari Settings, General, or download with another browser.

## Install

### Open the app the first time

1. Open `CreativeVault-<version>-mac.zip` (Safari may have opened it already) and move CreativeVault to your Applications folder. Open it from there: a copy that runs from Downloads cannot connect to Chrome.
2. The app is signed ad hoc, not with an Apple Developer ID, and Apple has not notarized it (that needs a paid Apple Developer account). So the first time, macOS blocks it:
   - **macOS 15 and later.** Double click CreativeVault. macOS says it could not verify the app: click Done. Open System Settings, then Privacy & Security. Scroll to Security. Next to "CreativeVault was blocked to protect your Mac", click Open Anyway. Confirm with your password or Touch ID, then click Open Anyway once more.
   - **macOS 14.** Control click CreativeVault in Applications, choose Open, then click Open in the dialog. The System Settings steps above work too.
3. You do this once for each download. After that, that copy opens like any other app. Each new version is a new download, so macOS asks again after an update.

If you prefer Terminal, this removes the download flag instead: `xattr -dr com.apple.quarantine /Applications/CreativeVault.app`.

Then follow setup: choose where your library lives, in iCloud Drive or only on this Mac.

### Add the extension to Chrome

The easy way is setup's Chrome step. Click Set up Chrome: it copies the extension to a folder, opens Chrome and puts the address `chrome://extensions` on your clipboard. Then:

1. Paste the address in Chrome and press Return.
2. Turn on Developer mode, top right.
3. Drag the Chrome Extension folder from the Finder onto that page.

To load it by hand from the release instead:

1. Unzip `CreativeVault-<version>-chrome-extension.zip` into a folder you keep. Chrome loads the extension from there every time.
2. Open `chrome://extensions` and turn on Developer mode.
3. Click Load unpacked and choose the CreativeVault Chrome Extension folder.

Either way the extension has the same id, so the app recognises it. Open CreativeVault once after you install it: each time the app opens, it tells Chrome where its helper is, and that helper is how the extension reaches your library.

If the extension says App not answering although the app is in Applications and set up, macOS may still be holding back that helper, because it came from a download. Quit CreativeVault, run `xattr -dr com.apple.quarantine /Applications/CreativeVault.app` in Terminal, then open the app again.

### Save something

Press Control Shift C on any web page, or click CreativeVault in the Chrome toolbar. Pick a section or an image, or save the fonts, the colours or the link of the page. It lands in your library at once. To change the shortcut, open `chrome://extensions/shortcuts`.

## Build from source

You need a Mac with macOS 14 or later, Node 24 (the version CI uses) or Node 22.13 or later in the 22 line, and Swift 6 (Xcode, or the Command Line Tools to build without tests). The test tools do not run on Node 23 or 25.

```bash
git clone https://github.com/tonybortone/creativevault.git
cd creativevault
npm run check
```

`npm run check` runs every check in the repository, the same ones CI runs, and installs what each part needs the first time. Green means you can start.

To build what a release ships:

```bash
cd apps/extension && npm run build && cd ../mac
scripts/make-app.sh
```

That gives `apps/mac/build/CreativeVault.app`: release, universal, with the Chrome host and the extension inside, signed ad hoc. For day to day work, `swift run CreativeVault` in `apps/mac` is quicker.

| Command | What it does |
| --- | --- |
| `npm run check` | Every check, the same ones CI runs |
| `npm run check -- extension` | One part. `npm run check -- --list` shows them all |
| `npm run check -- e2e` | The end to end tests of the extension, in Chrome for Testing |
| `npm run check -- mac-release` | The release build of the app and its guard |
| `npm run tokens` | Rebuild the CSS and Swift tokens after a Figma change |

## What is in this repository

| Folder | What it is |
| --- | --- |
| [`apps/extension`](apps/extension) | Chrome extension that captures parts of a page |
| [`apps/mac`](apps/mac) | The Mac app: library, spaces, search, settings, and the Chrome host |
| [`apps/landing`](apps/landing) | The landing page |
| [`packages/core`](packages/core) | Shared rules: what a save is, how the library folder is laid out |
| [`packages/mcp`](packages/mcp) | The planned MCP server, so AI apps can search and read saves |
| [`packages/tokens`](packages/tokens) | Colours, type and shadows exported from Figma |
| [`schema`](schema) | `save.schema.json`, the contract between all parts |
| [`docs`](docs) | Scope, spec, decisions, design and the messaging contract |

Read these in order to find your way:

1. [`docs/structure.md`](docs/structure.md): which folder does what, how the parts talk, where to start for each change.
2. [`docs/scope.md`](docs/scope.md): what version 1 includes.
3. [`docs/spec.md`](docs/spec.md): how it works.
4. [`docs/messaging.md`](docs/messaging.md): the messages between the extension and the Mac app.
5. [`docs/design.md`](docs/design.md): the design and its tokens.

## How it was built

CreativeVault is a monorepo built with [Claude Code](https://claude.com/claude-code), Anthropic's coding agent, working to the rules in [`CLAUDE.md`](CLAUDE.md): how to write, what the product must never do, where things live, which checks to run and how to commit. The contracts between the parts are written down first, in `schema` and `docs`, and every part has its own tests. The same checks run on every push and pull request in GitHub Actions.

The repository is public as a showcase of the author's work, and of building real software with AI.

## Contributing

Contributions are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) to fork, branch and open a pull request into `main`. Every pull request needs the code owner's review and green checks. Everyone follows the [code of conduct](CODE_OF_CONDUCT.md).

## Security

Please report security problems privately, never in a public issue. See [`SECURITY.md`](SECURITY.md).

## Licence

CreativeVault is free software: you can redistribute it and change it under the terms of the GNU General Public License, version 3 or later, as published by the Free Software Foundation. It comes with no warranty. See [`LICENSE`](LICENSE).

Copyright © 2026 DesignCheer. Built by [@tonybortone](https://github.com/tonybortone). Third party notices are in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
