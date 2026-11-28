# Repository structure

A map of this repository: what each folder does, who works on it, how the parts talk, and where to start for each kind of change.

## The map

```
creativevault/
  apps/
    extension/        Chrome extension: pick and capture parts of a page
    mac/              Mac app: library, spaces, search, settings, native messaging host
    landing/          Landing page
  packages/
    core/             Shared TypeScript: save types, folder rules, Copy for AI Markdown
    mcp/              MCP server: lets AI apps search and read the library (1.1)
    tokens/           Design tokens from Figma, with generated CSS and Swift
  schema/
    save.schema.json  What a save.json contains. The contract between all parts
  docs/               Scope, spec, decisions, design, this map, the messaging contract
  scripts/            Repository scripts: token build and npm run check
  .github/workflows/  One CI workflow per part
```

## Who owns what

One branch per part while version 1 is built. A part changes only on its own branch, then merges into `main` through a pull request once `npm run check` is green.

| Folder | What it is | Stack | Branch now |
| --- | --- | --- | --- |
| `apps/extension` | Captures parts of a page and sends them to the Mac app | TypeScript, Manifest V3 | `feat/extension` |
| `apps/mac` | The app people use every day, plus the native messaging host | Swift, SwiftUI, Swift Package Manager | `feat/mac-app` |
| `apps/landing` | The public website | TypeScript | `feat/landing` |
| `packages/core` | Shared rules used by the extension and the MCP server | TypeScript | Changed together with its users |
| `packages/mcp` | MCP server over stdio, read only by default | TypeScript, MCP SDK | Version 1.1 |
| `packages/tokens` | Colours, type, radius and shadows | JSON source, generated CSS and Swift | Root |
| `schema`, `docs`, `scripts`, `.github`, root files | Contracts, docs, checks, CI | Markdown, Node, GitHub Actions | `structure-ci` |
| Whole repository, read only | Review of structure and logic | | `review/logic` |

The person behind every part is DesignCheer. The branches say where work happens now. Branch names change between rounds of work; `git worktree list` shows the current ones.

## Worktrees

Several people or Claude sessions work at the same time, each on their own branch. They share one clone, so each one works in its own git worktree, never in the main checkout.

```
Designcheer/
  creativevault/                 main checkout: stays on main, nobody edits or commits here
  creativevault-worktrees/
    structure-ci/                one folder per branch
    landing/
    logic-review/
    ...
```

Start work on a part, from the `Designcheer` folder:

```bash
git -C creativevault worktree add ../creativevault-worktrees/<name> -b <branch> main
cd creativevault-worktrees/<name>
npm run check
```

Rules

- Never switch branches, stash or commit in `creativevault/`. Other sessions read it.
- Edit, commit and push only inside your worktree, on your branch.
- If git reports an `index.lock` error, another session is running git. Wait a few seconds and try again.
- When a branch is merged, remove its worktree: `git -C creativevault worktree remove ../creativevault-worktrees/<name>`.
- The worktree folders sit next to the repository, outside it, so nothing in them is committed by accident. `.gitignore` also ignores `.claude/worktrees/` for the app's own worktrees.
- `~/Desktop` syncs with iCloud. When the disk is nearly full, macOS moves files to iCloud and git fails with `mmap failed`. Free disk space, or read the files once to bring them back.

## How the parts talk

```mermaid
flowchart LR
  page[Web page] --> ext[Chrome extension]
  ext -- "native messaging<br/>docs/messaging.md" --> host[Mac app<br/>native host]
  host -- "writes save.json and files<br/>docs/spec.md, section 1" --> lib[(Library folder<br/>on the Mac or iCloud Drive)]
  lib -- "watches" --> app[Mac app<br/>library window]
  app -- "Copy for AI<br/>Markdown on the clipboard" --> ai[AI app]
  lib -- "reads" --> mcp[MCP server]
  mcp -- "stdio" --> ai
```

1. The extension captures a part of a page: HTML, CSS, screenshot, fonts, colours.
2. It sends the save to the Mac app through Chrome native messaging. Nothing listens on a port. The messages are defined in [`docs/messaging.md`](messaging.md).
3. The Mac app writes one folder per save into the library folder. The layout is in [`docs/spec.md`](spec.md), section 1. Every `save.json` follows [`schema/save.schema.json`](../schema/save.schema.json).
4. The Mac app watches the folder, so saves from the extension, from Finder or from another Mac appear live.
5. AI gets a save in two ways: Copy for AI puts Markdown on the clipboard, and the MCP server lets AI apps search and read the folder.

The library folder is the truth. Caches and the search index live on each Mac in `~/Library/Application Support/CreativeVault/Libraries/`, never in the library, and are safe to delete.

## Contracts

Change a contract first, then every part that uses it, in one pull request.

| Contract | File | Used by |
| --- | --- | --- |
| What a save is | `schema/save.schema.json` | Extension, Mac app, core, MCP server |
| Library folder layout | `docs/spec.md`, section 1 | Mac app, core, MCP server |
| Extension to Mac app messages | `docs/messaging.md` | Extension, Mac app |
| Copy for AI format | `docs/spec.md`, section 5 | Mac app, core, MCP server |
| Design tokens | `packages/tokens/tokens.json` | Mac app, extension, landing |

## Where to start

| I want to change | Start in | Then |
| --- | --- | --- |
| What gets captured on a page | `apps/extension` | If the save gains a field, the schema first |
| A field in `save.json` | `schema/save.schema.json` | `packages/core`, the Mac app, the MCP server |
| A message between extension and app | `docs/messaging.md` | Both `apps/extension` and `apps/mac` |
| The library window, search, settings | `apps/mac` | Check `docs/design.md` for the Figma frame |
| How saves are written to the folder | `apps/mac` | `docs/spec.md`, section 1 |
| Copy for AI Markdown | `packages/core` and `apps/mac` | `docs/spec.md`, section 5 |
| A colour, font size or shadow | Figma, then `packages/tokens/tokens.json` | `npm run tokens`, commit the generated files |
| The landing page | `apps/landing` | `docs/design.md` for the Figma frames |
| What AI apps can ask the library | `packages/mcp` | `docs/spec.md`, section 6 |
| A check or a CI workflow | `scripts/check.mjs` and `.github/workflows` | This file |
| A product decision | `docs/decisions.md` | `docs/scope.md` if it moves a feature |

## Checks

`npm run check` runs every check that exists and skips parts that have no code yet. Run one part with `npm run check -- extension`. See all parts with `npm run check -- --list`. Three parts run only when named: the Mac app distribution build (`npm run check -- mac-release`), the slow end to end tests (`npm run check -- e2e`) and the dependency audit (`npm run check -- audit`).

| Part | Runs when | What it runs |
| --- | --- | --- |
| `root` | Always | Every npm workspace listed in the root `package.json` has a `package.json` |
| `tokens` | Always | `packages/tokens/dist` matches `tokens.json`, and every text colour is at least 4.5 on the surfaces it sits on ([`docs/design.md`](design.md#contrast)) |
| `schema` | Always | `schema/save.schema.json` is valid JSON with the required fields |
| `docs` | Always | Links in Markdown files resolve, no em or en dashes in prose |
| `core`, `extension`, `mcp`, `landing` | The folder has a `package.json` with scripts | Its `lint`, `typecheck`, `build` and `test` scripts, the ones it has. `packages/core` has none: the extension typechecks and tests it |
| `mac` | `apps/mac/Package.swift` exists, on macOS | `swift build`, and `swift test` when there is a test target |
| `mac-release` | Only when named. `apps/mac/Package.swift` exists, on macOS | `scripts/make-app.sh release` (release, universal, the host inside), then `scripts/check-distribution.sh` on `build/CreativeVault.app`. Fails when the app or the host does not answer with its version, on a binary that is not universal, or when either script is missing |
| `e2e` | Only when named. `apps/extension` has a `test:e2e` script | Builds the extension, installs Chrome for Testing, runs the Playwright suite with the mock native host |
| `audit` | Only when named. A folder has a `package-lock.json` | `npm audit --omit=dev --audit-level=high` in each such folder, from the lockfile alone. Fails on a high or critical advisory in what ships |

What each part needs so the check finds it:

- Node parts: a `package.json` with `build` and `test` scripts, and a committed `package-lock.json` next to it. npm only, no pnpm or yarn. `test` must exit when done, not watch.
- The Mac app: `Package.swift` directly in `apps/mac`, with a `.testTarget`. CI builds on macOS 26 with its default Xcode (26.6), so keep `swift-tools-version` at or below what that Xcode ships. With only the Command Line Tools installed, Swift Testing needs its macro plugin path, which `apps/mac/Package.swift` adds when the Command Line Tools are active.

Each part keeps its own `package-lock.json` for now. A part joins the npm workspaces in the root `package.json` when another part needs to import it (for example `packages/core`). From then on the root lockfile replaces its own.

## CI

One GitHub Actions workflow per part, in `.github/workflows`. Each one runs only when its folder (or something it depends on) changes, and calls the same `scripts/check.mjs` as your Mac does. A part with no code yet passes with a skip notice. The Mac app workflow does not start a macOS runner until `apps/mac/Package.swift` exists.

| Workflow | Part | Runner |
| --- | --- | --- |
| `tokens.yml` | Root, tokens, schema, docs | Ubuntu |
| `core.yml` | `packages/core` | Ubuntu |
| `extension.yml` | Two jobs side by side: `packages/core` and `apps/extension` (typecheck, build, unit tests), and the end to end tests (`e2e`) | Ubuntu |
| `mcp.yml` | `packages/core`, then `packages/mcp` | Ubuntu |
| `landing.yml` | `apps/landing` | Ubuntu |
| `mac.yml` | `apps/mac` (`mac`), then the distribution build and its guard (`mac-release`) once the tests pass | macOS 26 |
| `audit.yml` | The dependency audit (`audit`), when a `package.json` or lockfile changes and every Monday | Ubuntu |

Rules for every workflow:

- `permissions: contents: read` at the top. No workflow writes to the repository.
- Actions pinned to a full commit SHA, with the version in a comment (`actions/checkout@<sha> # v7.0.1`). A moved tag cannot change what runs.
- `persist-credentials: false` on every checkout, so the token is not left in `.git/config` for later steps.
- `.github/dependabot.yml` opens update pull requests every Monday: npm in `apps/extension` and `apps/landing` (minor and patch grouped), and the pinned actions (SHA and comment together).
