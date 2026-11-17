# CreativeVault, working rules

Project instructions for Claude Code sessions in this repository.

## Language and writing

- English only, in code, comments, docs and commit messages.
- Never use dashes in prose (no em dashes, en dashes or hyphens as connectors). Rewrite the sentence instead. Code identifiers, file paths, flags and URLs are fine.
- Short and clear. One idea per sentence.

## Product rules

- The library is a plain folder the user owns. Never lock data in a database only. A cache or index is allowed, the folder stays the truth.
- No AI inside the app. AI connects from outside: Copy for AI and the MCP server.
- Nothing leaves the Mac. No account, no analytics without consent, no cloud.
- Design comes from Figma (`docs/design.md`). Use the tokens in `packages/tokens`, never raw colours in UI code.
- Accessibility: text contrast at least WCAG AA, no text under 12 px, every action reachable by keyboard, hover actions also on focus.

## Structure

The full map is in `docs/structure.md`. In short:

- `apps/extension`: Chrome extension, TypeScript, Manifest V3.
- `apps/mac`: SwiftUI app, built with Swift Package Manager for now, Xcode later for signing.
- `apps/landing`: the landing page.
- `packages/core`: shared types and folder rules. `schema/save.schema.json` is the contract between all parts.
- `packages/mcp`: MCP server over stdio. Read only by default.
- `packages/tokens`: `tokens.json` is the source, `scripts/build-tokens.mjs` generates CSS and Swift.

Contracts change first, then every part that uses them, in one pull request: `schema/save.schema.json`, `docs/messaging.md` (extension to Mac app), `docs/spec.md` (folder layout, Copy for AI).

## Checks

- Run `npm run check` before you push. CI runs the same script, one workflow per part in `.github/workflows`.
- `npm run hooks` once per clone turns on a pre-push hook (`scripts/pre-push.mjs`). It runs the parts CI would run for the files the push changes, except `mac-release` and `audit`, and stops the push when one fails. `git push --no-verify` skips it.
- Node parts use npm, with `build` and `test` scripts and a committed `package-lock.json`. `test` must exit, not watch.
- The Mac app keeps `Package.swift` in `apps/mac`, with a test target.

## Git

- Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `style:`, `refactor:`, `test:`).
- One branch per part. Merge into `main` through a pull request when checks are green.
- Commit and push after significant work.
