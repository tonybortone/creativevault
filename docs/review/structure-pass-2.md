# Structure check, pass 2

14 November 2026. The three build branches at their pinned commits, each merged with `structure-ci`, and all three merged together.

## Verdict

All three branches are ready to merge. Nothing blocks a merge.

| Branch | Commit | `npm run check` | Tests | Merges into `main` |
| --- | --- | --- | --- | --- |
| `feat/extension` | `63c7e12` | Passes: typecheck, build, test | 101 unit tests (extension and `packages/core`) | Clean |
| `feat/mac-app` | `1142041` | Passes: `swift build`, `swift test` | 60 tests in 11 suites | Clean |
| `feat/landing` | `8d5af90` | Passes: lint, typecheck, build, test | 5 tests | Clean |

Merge order:

1. `structure-ci` first. It brings the CI workflows and `npm run check`, so every later pull request is checked.
2. Then the three branches, in any order. They change no file outside their own folders.
3. Afterwards, delete the temporary branches `check/pass-2` (this review) and `chore/structure` (replaced by `structure-ci`).

## How it was checked

- Each branch in its own detached worktree, merged with `structure-ci`, then `node scripts/check.mjs` (every part). This is exactly what CI runs.
- All three merged together on top of `structure-ci`, pushed to the temporary branch `check/pass-2`. All six workflows ran green on GitHub, including the Mac app on `macos-26` (Xcode 26.6, Swift 6.3.3). Locally the Mac app builds with the Command Line Tools (Swift 6.4.2, macOS 27.2 SDK), so CI also proves it builds with the older toolchain.
- After every build, `git status` showed no untracked files, so the `.gitignore` files cover all build output.

## Structure

| Check | Result |
| --- | --- |
| Folder layout matches `CLAUDE.md` | Yes: `apps/extension`, `apps/mac` (with `Package.swift` and a test target), `apps/landing`, `packages/core` |
| Files outside a branch's own folder | None. No branch changes root files, `schema/`, `packages/tokens`, `docs/`, `scripts/` or `.github/` |
| Root `package.json`, workspaces | Unchanged on every branch. Each Node part has its own `package-lock.json`, npm only |
| Generated tokens current | Yes on every branch. Nobody copies tokens: the extension and the landing import `packages/tokens/dist/tokens.css`, the Mac app links `Theme.swift` to `packages/tokens/dist/Theme.swift` (a symlink, which works in CI) |
| CI files | No branch adds or changes a workflow |

## Contracts

| Check | Result |
| --- | --- |
| `schema/save.schema.json` | Unchanged on every branch. The extension tests its TypeScript types against it and validates every e2e save with it. The Mac app's `Save.swift` mirrors it, and all 13 `save.json` fixtures in its tests validate against it (checked with Ajv, draft 2020) |
| Native host name `com.designcheer.creativevault` | Same everywhere: `packages/core/src/messages.ts`, the extension mock host, `NativeHost.swift`, the host executable, the install scripts |
| Extension id | The id derived from the `key` in `apps/extension/public/manifest.json` is `mlpepodlbdlfobmbcnfmamochhhnohgg`, the same id the Mac app's `install-host.sh` allows |
| File names in a save folder | Same on both sides: `screenshot.png`, `preview.webp`, `code/index.html`, `code/styles.css` |

## Findings

None of these block a merge. Each one names the side that owns the fix.

| # | Finding | Owner |
| --- | --- | --- |
| 1 | The extension reads an optional `freeSavesLeft` from the ping reply to show "N free saves left". The Mac app never sends it, so that hint never appears with the real app | Mac app |
| 2 | The Mac app replies `bad_request` for a request it cannot read. The extension does not list that code and shows its generic error. The header comment in `packages/core/src/messages.ts` still lists four codes | Extension |
| 3 | The Mac app offers a `grey` space colour. There is no grey accent token, and the extension shows unknown colours as blue | Decide in `docs/messaging.md` |
| 4 | The 19 Playwright end to end tests of the extension do not run in CI. They need Chrome for Testing and the mock host installed. Unit tests and the build do run | Extension and CI, later |
| 5 | `npm ci` in the landing warns that `eslint@9.39.5` is no longer supported | Landing, later |

## Fixed on `structure-ci` in this pass

- `scripts/check.mjs`: a Node part with no scripts (like `packages/core`, which the extension typechecks and tests) is skipped with a note instead of failing. `swift test` now runs with only the Command Line Tools, because the Mac app's `Package.swift` adds the Swift Testing plugin path.
- `docs/messaging.md`: settles what both apps already do. `bad_request`, the optional `freeSavesLeft`, space colours as accent names, the optional `favicon` and `video` files, the 50 MB limit, and where each side implements the contract.
- `docs/structure.md` and `docs/decisions.md`: `packages/core` is source only, imported through a path alias and checked through the extension. It joins npm workspaces once it needs dependencies or the MCP server imports it.
