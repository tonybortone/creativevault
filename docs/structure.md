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
    mcp/              MCP server: lets AI apps search and read the library (planned)
    tokens/           Design tokens from Figma, with generated CSS and Swift
  schema/
    save.schema.json  What a save.json contains. The contract between all parts
  docs/               Scope, spec, decisions, design, this map, the messaging contract, the Chrome Web Store guide
  scripts/            Repository scripts: token build and npm run check
  .github/workflows/  One CI workflow per part
```

## Who owns what

The maintainer is [@tonybortone](https://github.com/tonybortone), the code owner of every folder (`.github/CODEOWNERS`). Copyright belongs to DesignCheer.

| Folder | What it is | Stack |
| --- | --- | --- |
| `apps/extension` | Captures parts of a page and sends them to the Mac app | TypeScript, Manifest V3 |
| `apps/mac` | The app people use every day, plus the native messaging host | Swift, SwiftUI, Swift Package Manager |
| `apps/landing` | The public website | TypeScript, Next.js |
| `packages/core` | Shared rules used by the extension and the MCP server | TypeScript |
| `packages/mcp` | MCP server over stdio, read only by default (planned) | TypeScript, MCP SDK |
| `packages/tokens` | Colours, type, radius and shadows | JSON source, generated CSS and Swift |
| `schema`, `docs`, `scripts`, `.github`, root files | Contracts, docs, checks, CI | Markdown, Node, GitHub Actions |

## How a change gets in

Nobody pushes to `main` directly. Every change is a pull request into `main`.

1. Fork the repository, or make a branch if you are the maintainer.
2. Make a branch for one change, named after it: `fix/receipt-wording`, `feat/extension-board`.
3. Run `npm run check` until it is green. `npm run hooks` once per clone runs the same checks before every push.
4. Open a pull request into `main`. The code owner reviews it, the checks must pass, and only the maintainer merges.

GitHub lets no one approve their own pull request. So the `main` ruleset lets the repository admin merge the maintainer's own pull requests without a review, still only with green checks.

The full guide is in [`CONTRIBUTING.md`](../CONTRIBUTING.md).

Tip: to work on two things at once, give each branch its own [git worktree](https://git-scm.com/docs/git-worktree) next to your clone, so one checkout never switches branches under the other. `.gitignore` ignores `.claude/worktrees/` for worktrees made inside the clone.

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
5. AI gets a save in two ways: Copy for AI puts Markdown on the clipboard, or one PDF for a whole space, and the MCP server lets AI apps search and read the folder.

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
| `root` | Always | Every npm workspace listed in the root `package.json` has a `package.json`, and the app, the extension manifest and `apps/extension/package.json` carry the same version (`scripts/release-version.mjs`) |
| `tokens` | Always | `packages/tokens/dist` matches `tokens.json`, and every text colour is at least 4.5 on the surfaces it sits on ([`docs/design.md`](design.md#contrast)) |
| `schema` | Always | `schema/save.schema.json` is valid JSON with the required fields |
| `docs` | Always | Links in Markdown files resolve, no em or en dashes in prose |
| `core`, `extension`, `mcp`, `landing` | The folder has a `package.json` with scripts | Its `lint`, `typecheck`, `build` and `test` scripts, the ones it has. `packages/core` has none: the extension typechecks and tests it |
| `mac` | `apps/mac/Package.swift` exists, on macOS | `swift build`, and `swift test` when there is a test target |
| `mac-release` | Only when named. `apps/mac/Package.swift` exists, on macOS | Builds the extension, then `scripts/make-app.sh release` (release, universal, the host and the extension inside, signed ad hoc), then `scripts/check-distribution.sh` on `build/CreativeVault.app` with `REQUIRE_EXTENSION=1`. Fails when the app or the host does not answer with its version, on a binary that is not universal, on a broken signature or a host signed under another identifier, when the licence, the notices or the extension with its fixed id are missing, or when either script is missing |
| `e2e` | Only when named. `apps/extension` has a `test:e2e` script | Builds the extension, installs Chrome for Testing, runs the Playwright suite with the mock native host |
| `audit` | Only when named. A folder has a `package-lock.json` | `npm audit --omit=dev --audit-level=high` in each such folder, from the lockfile alone. Fails on a high or critical advisory in what ships |

What each part needs so the check finds it:

- Node parts: a `package.json` with `build` and `test` scripts, and a committed `package-lock.json` next to it. npm only, no pnpm or yarn. `test` must exit when done, not watch.
- The Mac app: `Package.swift` directly in `apps/mac`, with a `.testTarget`. CI builds on macOS 26 with its default Xcode (26.6), so keep `swift-tools-version` at or below what that Xcode ships. With only the Command Line Tools installed, Swift Testing needs its macro plugin path, which `apps/mac/Package.swift` adds when the Command Line Tools are active.

Each part keeps its own `package-lock.json` for now. A part joins the npm workspaces in the root `package.json` when another part needs to import it (for example `packages/core`). From then on the root lockfile replaces its own.

## CI

One GitHub Actions workflow per part, in `.github/workflows`. Each one runs on pushes to `main` and on pull requests into `main`, only when its folder (or something it depends on) changes, and calls the same `scripts/check.mjs` as your Mac does. A newer push to a pull request cancels its older run. A part with no code yet passes with a skip notice.

| Workflow | Part | Runner |
| --- | --- | --- |
| `tokens.yml` | Root, tokens, schema, docs | Ubuntu |
| `core.yml` | `packages/core` | Ubuntu |
| `extension.yml` | Two jobs side by side: `packages/core` and `apps/extension` (typecheck, build, unit tests), and the end to end tests (`e2e`) | Ubuntu for the unit tests, macOS 26 for `e2e` |
| `mcp.yml` | `packages/core`, then `packages/mcp` | Ubuntu |
| `landing.yml` | `apps/landing` | Ubuntu |
| `mac.yml` | `apps/mac` (`mac`), then the distribution build and its guard (`mac-release`) once the tests pass | macOS 26 |
| `audit.yml` | The dependency audit (`audit`), when a `package.json` or lockfile changes and every Monday | Ubuntu |
| `release.yml` | Not a check: on a pushed tag `vX.Y.Z`, builds the app and the extension and publishes them as a GitHub release (see Releases below) | macOS 26, then Ubuntu |
| `chrome-web-store.yml` | Not a check: called by `release.yml` to send the extension to the Chrome Web Store, or run by hand to see the item's status | Ubuntu |

Rules for every workflow:

- `permissions: contents: read` at the top. No check writes to the repository. Only the publish job of `release.yml` gets `contents: write`, and only the Chrome Web Store job gets `id-token: write` (to sign in to Google without a stored secret). Neither runs code from the repository.
- `push` runs only on `main`, so a tag push starts only `release.yml`. Pull requests use `pull_request`, never `pull_request_target`: a pull request from a fork gets a read only token and no secrets.
- Actions pinned to a full commit SHA, with the version in a comment (`actions/checkout@<sha> # v7.0.1`). A moved tag cannot change what runs.
- `persist-credentials: false` on every checkout, so the token is not left in `.git/config` for later steps.
- `.github/dependabot.yml` opens update pull requests every Monday: npm in `apps/extension` and `apps/landing` (minor and patch grouped), and the pinned actions (SHA and comment together).

## Releases

Anyone can download the app and the extension from [GitHub Releases](https://github.com/tonybortone/creativevault/releases). `.github/workflows/release.yml` builds them on macOS: the extension (`npm run build`), then the app with `scripts/make-app.sh release` and `REQUIRE_EXTENSION=1`. It attaches three files: `CreativeVault-<version>-mac.zip` (the app, zipped with `ditto`), `CreativeVault-<version>-chrome-extension.zip` (the unpacked extension) and `SHA256SUMS.txt`. The app is signed ad hoc and not notarized, so the README explains the first open.

The same run zips the built extension for the Chrome Web Store (`apps/extension/scripts/store-zip.mjs`: no `key` in the manifest, so the Store copy has an id of its own) and, once the GitHub release is out, `chrome-web-store.yml` uploads it to the Store item and submits it for review. It runs only when the repository variable `CWS_ITEM_ID` is set, and sends only a release whose app lets in that id (`STORE_EXTENSION_ID`, passed on by the build job). The one time setup and the listing text are in [`chrome-web-store.md`](chrome-web-store.md).

To release, the maintainer:

1. Bumps the version in one pull request: `CFBundleShortVersionString` and `CFBundleVersion` in `apps/mac/scripts/package-app.sh`, `version` in `apps/extension/public/manifest.json` and in `apps/extension/package.json`. `node scripts/release-version.mjs` prints the version, and fails while they differ. When the release ships a feature the landing lists as coming, the same pull request moves `CURRENT_RELEASE` and that feature in `apps/landing/lib/features.ts` to the new version.
2. Merges it into `main` with green checks. Wait for the Mac app workflow too: it builds with the runner's Xcode (26.6), which can be older than the Swift on your Mac. Before the first release, a manual run of this workflow with no tag tries the whole build.
3. Tags that commit and pushes the tag: `git tag v0.1.0 && git push origin v0.1.0`. The workflow refuses a tag that does not match the version.

A manual run of the workflow builds the same files as a workflow artifact, to try them before tagging. Given an existing tag, it publishes that tag, or replaces the files of its release.
