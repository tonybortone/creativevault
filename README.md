# CreativeVault

Save any part of any website, with its code and its motion, into a library that lives in a plain folder on your Mac. Give any save to your AI with Copy for AI: it pastes the section with its code, fonts, colours and screenshot into any chat.

CreativeVault is a Mac app and a Chrome extension. It is free and open source under the GNU GPL, version 3 or later. Made by DesignCheer, built by [@tonybortone](https://github.com/tonybortone).

**On this page:** [What it does](#what-it-does) · [How it works](#how-it-works) · [Your data](#your-data) · [Install](#install-with-one-command) · [Connect an AI app](#connect-an-ai-app) · [Update](#update-to-a-new-version) · [Uninstall](#uninstall) · [Troubleshooting](#troubleshooting) · [Build from source](#build-from-source) · [Release a new version](#release-a-new-version) · [Status](#status-and-roadmap)

## What it does

### Save from any website

Press Control Shift C on a page, or click CreativeVault in the Chrome toolbar and choose Start capturing. A capture bar opens at the bottom of the page. Choose what to save:

| Save | What it keeps |
| --- | --- |
| Section | Any part of the page, with its cleaned HTML, the CSS that styles it, its fonts and colours, and a screenshot |
| Area | A rectangle you drag, saved like a section |
| Motion | The timing of CSS transitions, keyframes and Web Animations (duration, easing, delay and trigger), or a video recording of an area, up to 30 seconds, with no sound |
| Image | The original picture file. An SVG, or a picture of 160 pixels or less, is saved as an icon instead: an SVG keeps its code |
| Fonts and colours | Every font on the page with its weights, and up to 12 colours |
| Whole page | The page as one tall screenshot, up to 12000 pixels, with its HTML, CSS, fonts and colours |
| Link | The address, the title and the sharing picture. Posts (Instagram, X, Threads, Pinterest, Dribbble, Behance, LinkedIn) and videos (YouTube, Vimeo, TikTok) are saved as ideas with their link, never as video files |

Animations driven by JavaScript have no timing to read: record them instead. To save text, select it and press the same shortcut, or right click and choose Save selection to CreativeVault: it becomes a Prompt or a Code save.

### Find it again in the Mac app

- Saves sort into **spaces**. A space is a folder: give it a colour, pin it, and add folders inside it.
- Browse as a list, a grid, or a stack grouped by website (⌘1, ⌘2, ⌘3). Filter by kind, or open Recent, Starred, Websites, Content (posts and videos) and Reading (books).
- Search with ⌘K by words, by colour (a hex code, or a word like indigo or dark), by font, and by the words inside pictures. Find Similar shows saves that look alike. Text recognition and similarity run on your Mac, with Apple Vision.
- Sections and pages have a Live tab: it renders the saved HTML and CSS with JavaScript off, at 375, 768, 1280 or 1440 pixels wide or the width you captured, and compares it with the screenshot.
- The app also makes boards from several saves, notes, and books with their Kindle or Readwise highlights.

### Use it anywhere

- **Copy for AI** puts a save on the clipboard for any AI chat. A section comes as Markdown (or JSON) with its source, fonts, colours, HTML, CSS and screenshot. An animation comes with its link, and its video file when you recorded one. A link, post or image comes as its title, link and picture. Choose what it includes in Settings. Secret keys in prompts and code are masked.
- **Copy for Figma** (⌃⌘C) pastes editable layers into Figma, and **Copy for Webflow** pastes into Webflow.
- **Colours** export as CSS variables, a Tailwind theme, JSON design tokens, Adobe swatches (`.ase`) or Figma variables. **Fonts** export as their files plus a `fonts.css`.
- Drag a save into any app, or export a space or the whole library as a zip.

## How it works

```mermaid
flowchart LR
  page[Web page] --> ext[Chrome extension]
  ext -- "native messaging" --> host[Chrome helper]
  host -- "writes one folder per save" --> lib[(Your library folder)]
  lib -- "watches" --> app[Mac app]
  app -- "Copy for AI" --> ai[Any AI chat]
  lib -- "reads" --> mcp[AI apps helper]
  mcp -- "MCP" --> aiapps[Claude, Cursor and other AI apps]
```

The Mac app carries two small helpers next to it, in `CreativeVault.app/Contents/MacOS`: `creativevault-host` for Chrome and `creativevault-mcp` for AI apps.

1. The extension reads only the page in front of you, and only after you press the shortcut, click its button or use its menu. It asks for no host permissions and runs nothing on the pages you visit until then. It does hold Chrome's debugger permission, used only while you capture, to take a full size screenshot of the part you chose.
2. It hands the save to the Chrome helper inside the Mac app through Chrome native messaging. Nothing listens on a network port.
3. The helper writes the save as a folder in your library. Chrome starts the helper by itself, so saves land even while the app is closed.
4. The app watches the folder, so saves from Chrome, from the Finder or from another Mac appear at once.
5. An AI app you connect (see [Connect an AI app](#connect-an-ai-app)) starts the second helper by itself and asks it for your spaces and saves, with the Model Context Protocol (MCP) over the helper's standard input and output. That helper only reads the folder, and nothing listens on a network port.

Your library is a folder you can open in the Finder:

```
CreativeVault/
  library.json
  spaces/
    inspiration/
      space.json
      2026-11-13-linear-hero-01JD8ZQ4X8ABCDEFGHJKMNPQRS/
        save.json           what the save is, see schema/save.schema.json
        preview.webp
        screenshot.png
        code/index.html
        code/styles.css
        fonts/
```

Every save is one folder, and `save.json` follows [`schema/save.schema.json`](schema/save.schema.json). The text of a prompt, a code save or a note sits next to it as a plain file, so any editor or AI agent can read it. The folder is the truth: there is no database to lose.

## Your data

- **It stays where you choose.** At setup you pick the library folder: iCloud Drive, only this Mac (`~/CreativeVault`), Dropbox, or any other folder. iCloud Drive and Dropbox sync it between your Macs, and Time Machine backs it up like any folder.
- **No account, no analytics, no update check.** The Mac app makes one kind of network request: it asks Open Library when you look up a book.
- **Saves go only to your Mac.** To save something, the extension downloads only what the page itself points to (stylesheets, fonts, images, its icon and its sharing picture), without your cookies, plus the thumbnail of a YouTube link. It sends the save only to the Mac app.
- **AI apps read only when you connect them.** An AI app you connect in Settings › AI apps can read your whole library, never change it. What it reads goes to that app and its AI service, as when you paste. Click Remove there to stop it.
- **Secrets are left out.** Saved links lose tokens, keys and session parameters. In prompts, code and notes, Copy for AI masks well known key formats (OpenAI, Anthropic, GitHub, AWS, Slack and Google keys, private keys and JWTs) and long quoted values set to a key, secret, token or password. It cannot spot every password, so look before you paste. The files on disk keep what you saved.
- **Nothing is deleted for good.** Deleting a save, a folder or a space moves it to the macOS Trash, so you can put it back.
- **Caches stay on each Mac.** Search data and caches live in `~/Library/Application Support/CreativeVault/Libraries`, never in the library, and are safe to delete. The folder above it also keeps your settings and the copy of the extension Chrome loads, so keep that folder while you use CreativeVault.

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

Safari opens zips on its own: with "Open safe files after downloading" on (the default), it unzips both files and moves the zips to the Trash. Your Downloads folder then holds CreativeVault and the CreativeVault Chrome Extension folder, and the checksums cannot be checked. To keep the zips, turn that option off in Safari Settings, General, or download with another browser.

## Install

### Open the app the first time

1. Open `CreativeVault-<version>-mac.zip` (Safari may have opened it already) and move CreativeVault to your Applications folder. Open it from there: a copy that runs from Downloads cannot connect to Chrome.
2. The app is signed ad hoc, not with an Apple Developer ID, and Apple has not notarized it (that needs a paid Apple Developer account). So the first time, macOS blocks it:
   - **macOS 15 and later.** Double click CreativeVault. macOS says it could not verify the app: click Done. Open System Settings, then Privacy & Security. Scroll to Security. Next to "CreativeVault was blocked to protect your Mac", click Open Anyway. Confirm with your password or Touch ID, then click Open Anyway once more.
   - **macOS 14.** Control click CreativeVault in Applications, choose Open, then click Open in the dialog. The System Settings steps above work too.
3. You do this once for each download. After that, that copy opens like any other app. Each new version is a new download, so macOS asks again after an update.

If you prefer Terminal, this removes the download flag instead: `xattr -dr com.apple.quarantine /Applications/CreativeVault.app`.

Then follow setup: choose where your library lives (iCloud Drive, only this Mac, another folder, or Dropbox when you have it), add the extension to Chrome, and try a first save.

### Add the extension to Chrome

The extension is not in the Chrome Web Store yet, so Chrome loads it from a folder, with Developer mode on.

The easy way is setup's Chrome step. Click Set up Chrome: it copies the extension to a folder, opens Chrome and puts the address `chrome://extensions` on your clipboard. Then:

1. Paste the address in Chrome and press Return.
2. Turn on Developer mode, top right.
3. Drag the Chrome Extension folder from the Finder onto that page.

To load it by hand from the release instead:

1. Unzip `CreativeVault-<version>-chrome-extension.zip` into a folder you keep. Chrome loads the extension from there every time.
2. Open `chrome://extensions` and turn on Developer mode.
3. Click Load unpacked and choose the CreativeVault Chrome Extension folder.

Either way the extension has the same id, so the app recognises it. Open CreativeVault once after you install it: each time the app opens, it tells Chrome where its helper is, and that helper is how the extension reaches your library.

Other Chromium browsers work too: Arc, Brave, Edge, Dia and Chromium. Load the extension on that browser's extensions page the same way. Safari and Firefox are not supported.

If the extension says App not answering although the app is in Applications and set up, macOS may still be holding back that helper, because it came from a download. Quit CreativeVault, run `xattr -dr com.apple.quarantine /Applications/CreativeVault.app` in Terminal, then open the app again.

### Save something

Press Control Shift C on any web page, or click CreativeVault in the Chrome toolbar and choose Start capturing. The capture bar opens at the bottom of the page:

- Choose Section, Area or Image (keys 1, 2 and 4), then click a part or drag a rectangle. Up and Down move to the parent or the child part, Left and Right to its neighbours, Return or a click saves, Esc stops, and ? shows every shortcut.
- Choose Motion (key 3), then click a part or drag an area. A Motion bar opens: R or Return records a video, T saves only the timing of a part, and Esc goes back. While it records, Esc stops and saves.
- Fonts and colours (key 5) opens a panel of every font and colour on the page: untick what you do not want, then click Save. Whole page and Link (keys 6 and 7) save at once.
- With several spaces, a Save to list asks where the save goes. Hold Shift as you click or press Return on a section, an area or an image to see it with one space too.
- A note then shows what was kept, with Open in the app (O) and Copy for AI (C). The note copies text only: for the screenshot or a video, use Copy for AI in the app.

The save lands in your library at once. To change the shortcut, open `chrome://extensions/shortcuts`.

## Connect an AI app

Let an AI app read your library, then ask it to use a whole space as references. It sees every save's picture and its exact HTML, CSS, colours, fonts and motion timings. It only reads: it never changes, moves or deletes a save.

1. Open CreativeVault, then Settings › AI apps. It lists the AI apps it finds on this Mac: Claude, Claude Code, Cursor, VS Code, Windsurf and Gemini CLI.
2. Click Connect next to your app.
3. Quit and reopen that app. For Claude Code or Gemini CLI, start a new session.
4. Ask in plain words and name a space, for example: "Use my Inspiration space in CreativeVault as references for this landing page."

The AI app lists your spaces, then reads the one you named, a few saves at a time. New saves show up the next time you ask: there is nothing to export, and nothing else to install.

- **Other apps.** Any app that works with MCP can connect too. Click Copy settings under Other apps, then paste them into that app's MCP settings. When the app cannot find Claude Code's `claude` command, Copy command gives the line to paste in Terminal instead.
- **Another library folder.** The helper reads the library you chose in setup, so it follows the app when you change it. To read another folder, give the helper `--library` and the folder in that app's settings: `"args": ["--library", "/path/to/your/library"]`.
- **Library in iCloud Drive.** The first time, macOS may ask whether that AI app may read iCloud Drive: allow it.
- **Run it from Applications.** A copy that runs from Downloads or a disk image cannot connect. If you move the app later, it points the apps it connected at its new place the next time it opens.
- **Remove it** with Remove next to the app, in the same place.

## Update to a new version

Run the install command again. It quits CreativeVault, puts the latest release in its place and opens it. Your library is a separate folder, so it stays as it is.

Then bring Chrome up to date. When the new app opens, it refreshes the extension folder that setup made. If you loaded the extension by hand from a release zip, unzip the new `CreativeVault-<version>-chrome-extension.zip` into that same folder first. Chrome reads the new files only when the extension reloads: open `chrome://extensions` and click the reload arrow on the CreativeVault card, or quit and reopen Chrome. If the popup says Update needed, do the same. A tab that was open during the update may ask you to refresh it.

Downloaded the new zip instead? Replace the app in Applications, then follow [Open the app the first time](#open-the-app-the-first-time) again: macOS asks once for each download.

## Uninstall

1. If Open at login is on, turn it off in Settings, General.
2. If you connected AI apps, click Remove next to each one in Settings › AI apps.
3. Remove the extension in `chrome://extensions`.
4. Quit CreativeVault and move it from Applications to the Trash.
5. To remove what it left on your Mac, delete these too:
   - `~/Library/Application Support/CreativeVault`: settings, search data, caches, the copy of the extension and the backups of AI app settings it changed.
   - `com.designcheer.creativevault.json` in `~/Library/Application Support/Google/Chrome/NativeMessagingHosts`, and in the NativeMessagingHosts folder of every other Chromium browser on this Mac (Chrome Beta, Dev and Canary, Chromium, Brave, Edge, Arc and Dia): the app writes it for each one it finds.
   - `~/Library/LaunchAgents/com.designcheer.creativevault.login.plist`, if it is there.
   - The small files macOS and WebKit keep under the app's id, `com.designcheer.creativevault`, in `~/Library/Preferences`, `~/Library/WebKit` and `~/Library/Saved Application State`, if they are there.

Your library folder stays until you delete it yourself.

## Troubleshooting

| The popup says | What to do |
| --- | --- |
| App not found | Open CreativeVault once, from Applications: opening it connects Chrome to your library. Not installed yet? Run the install command |
| App not connected | Open CreativeVault once: it lets Chrome in again. If the notice says this copy isn't the one CreativeVault knows, that copy was built without CreativeVault's key: remove it in `chrome://extensions` and add the one from the app (Settings, Capture and Copy for AI, then the Set up button under Chrome extension) |
| App not answering | Open CreativeVault, then try again. If it keeps happening, quit the app, run `xattr -dr com.apple.quarantine /Applications/CreativeVault.app` and open it again |
| Setup not finished | Open the app and choose where your library lives |
| Update needed | Update the app with the install command, or reload the extension as in [Update to a new version](#update-to-a-new-version) |
| Can't capture here | Chrome's own pages, the Chrome Web Store and PDFs cannot be saved. For files on your Mac, turn on Allow access to file URLs in the extension's details |

CreativeVault must run from Applications: a copy opened from Downloads or from a disk image cannot connect to Chrome.

## Build from source

You need a Mac with macOS 14 or later, Node 24 (the version CI uses) or Node 22.13 or later in the 22 line, and Swift 6, from Xcode or the Command Line Tools (either one builds the app and runs its tests). The Node test tools do not run on Node 23 or 25.

```bash
git clone https://github.com/tonybortone/creativevault.git
cd creativevault
npm run check
```

`npm run check` runs every check CI runs except three slow ones you name to run: the release build (`mac-release`), the end to end tests (`e2e`) and the dependency audit (`audit`). It installs what each part needs the first time. Green means you can start.

To build what a release ships:

```bash
cd apps/extension && npm run build && cd ../mac
scripts/make-app.sh
```

That gives `apps/mac/build/CreativeVault.app`: release, universal, with the Chrome host, the MCP helper and the extension inside, signed ad hoc. For day to day work, `swift run CreativeVault` in `apps/mac` is quicker.

| Command | What it does |
| --- | --- |
| `npm run check` | Every check CI runs, except `mac-release`, `e2e` and `audit` |
| `npm run check -- extension` | One part. `npm run check -- --list` shows them all |
| `npm run check -- e2e` | The end to end tests of the extension, in Chrome for Testing |
| `npm run check -- mac-release` | The release build of the app and its guard |
| `npm run hooks` | Runs the checks for your changes before every push, once per clone |
| `npm run tokens` | Rebuild the CSS and Swift tokens after a Figma change |

## Release a new version

For the maintainer. A release comes from a version tag on `main`:

1. In one pull request, set the new version in `apps/mac/scripts/package-app.sh` (`CFBundleShortVersionString`, and raise the build number `CFBundleVersion` by one), in `apps/extension/public/manifest.json` and in `apps/extension/package.json`. Then run `npm install` in `apps/extension`, so its `package-lock.json` follows. If the release ships a feature the landing page marks as coming, update `apps/landing/lib/features.ts` in the same pull request.
2. Merge it into `main` with green checks.
3. Tag that commit and push the tag, with the new version in place of `X.Y.Z`:

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
```

The Release workflow checks that the tag and every version agree, builds the app and the extension on macOS, and publishes the release with its three files and generated notes. If GitHub finds no macOS runner in time, the job is cancelled: run it again from the Actions tab.

## What is in this repository

| Folder | What it is |
| --- | --- |
| [`apps/extension`](apps/extension) | Chrome extension that captures parts of a page |
| [`apps/mac`](apps/mac) | The Mac app: library, spaces, search, settings, the Chrome host, and the MCP helper AI apps connect to |
| [`apps/landing`](apps/landing) | The landing page |
| [`packages/core`](packages/core) | Shared rules: what a save is, how the library folder is laid out |
| [`packages/tokens`](packages/tokens) | Colours, type and shadows exported from Figma |
| [`schema`](schema) | `save.schema.json`, the contract between all parts |
| [`docs`](docs) | Scope, spec, decisions, design and the messaging contract |

Read these in order to find your way:

1. [`docs/structure.md`](docs/structure.md): which folder does what, how the parts talk, where to start for each change.
2. [`docs/scope.md`](docs/scope.md): what version 1 includes.
3. [`docs/spec.md`](docs/spec.md): how it works.
4. [`docs/messaging.md`](docs/messaging.md): the messages between the extension and the Mac app.
5. [`docs/design.md`](docs/design.md): the design and its tokens.

## Status and roadmap

Everything under [What it does](#what-it-does) is in the current release. What is not:

- **New:** connect Claude, Claude Code, Cursor and other AI apps to your library from Settings › AI apps, and give your AI a whole space of references at once ([Connect an AI app](#connect-an-ai-app)).
- **Not in the Chrome Web Store yet:** the extension ships inside the app and with each release, and Chrome loads it in Developer mode.
- **Not notarized:** the app is signed ad hoc, so macOS asks once for each download made in a browser.
- **Mac and Chromium only:** there is no Windows app, and no Safari or Firefox extension.
- **Not planned:** accounts, a cloud of its own, and AI features inside the app.

The full plan is in [`docs/scope.md`](docs/scope.md).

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
