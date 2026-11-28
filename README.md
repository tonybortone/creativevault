# CreativeVault

Save any part of any website, with its code and its motion, into a library that lives in a folder on your Mac. Give any save to your AI with Copy for AI, or let Claude, ChatGPT and other apps read the library through MCP.

Made by DesignCheer. Free and open source under the GNU GPL, version 3 or later.

## Start here

You need a Mac, Node 20 or newer, and Swift 6 (Xcode, or the Command Line Tools to build without tests).

```bash
git clone https://github.com/Designcheer/creativevault.git
cd creativevault
npm run check
```

`npm run check` runs every check in the repository, installs what each part needs on the first run, and skips parts that have no code yet. Green means you can start.

Then read, in this order:

1. [`docs/structure.md`](docs/structure.md): which folder does what, how the parts talk, where to start for each change.
2. [`docs/scope.md`](docs/scope.md): what version 1 includes.
3. [`docs/spec.md`](docs/spec.md): how it works.
4. [`docs/messaging.md`](docs/messaging.md): the messages between the extension and the Mac app.
5. [`docs/design.md`](docs/design.md): where the design lives in Figma.

## The parts

| Folder | What it is |
| --- | --- |
| [`apps/extension`](apps/extension) | Chrome extension that captures parts of a page |
| [`apps/mac`](apps/mac) | The Mac app: library, spaces, search, settings |
| `apps/landing` | The landing page |
| [`packages/core`](packages/core) | Shared rules: what a save is, how the library folder is laid out |
| [`packages/mcp`](packages/mcp) | MCP server so AI apps can search and read saves |
| [`packages/tokens`](packages/tokens) | Colours, type and shadows exported from Figma |
| [`schema`](schema) | `save.schema.json`, the contract between all parts |

## Everyday commands

| Command | What it does |
| --- | --- |
| `npm run check` | Every check, the same ones CI runs |
| `npm run check -- extension` | One part. `npm run check -- --list` shows them all |
| `npm run tokens` | Rebuild the CSS and Swift tokens after a Figma change |

## Working here

- One branch per part, merged into `main` through a pull request when `npm run check` and CI are green.
- Work in your own git worktree under `creativevault-worktrees/`, never in the main checkout. How: [`docs/structure.md`](docs/structure.md#worktrees).
- Conventional Commits: `feat:`, `fix:`, `docs:`, `chore:`.
- Writing and product rules are in [`CLAUDE.md`](CLAUDE.md).

## Status

Version 1 in progress. The extension, the Mac app and the landing page are built on their own branches.
