# CreativeVault, working rules

Project instructions for Claude Code sessions in this repository.

## Language and writing

- English only, in code, comments, docs and commit messages.
- Never use dashes in prose (no em dashes, en dashes or hyphens as connectors). Rewrite the sentence instead. Code identifiers, file paths, flags and URLs are fine.
- Short and clear. One idea per sentence.

## Product rules

- The library is a plain folder the user owns. Never lock data in a database only. A cache or index is allowed, the folder stays the truth.
- No AI inside the app. AI connects from outside: Copy for AI, and the MCP helper inside the app that AI apps start (Settings › AI apps). It only reads.
- Nothing leaves the Mac unless the person asks for it, as with a book search on Open Library. No account, no analytics without consent, no cloud.
- Design tokens come from Figma and live in `packages/tokens`. Use them, never raw colours in UI code (`docs/design.md`).
- Accessibility: text contrast at least WCAG AA, no text under 12 px, every action reachable by keyboard, hover actions also on focus.

## Structure

The full map is in `docs/structure.md`. In short:

- `apps/extension`: Chrome extension, TypeScript, Manifest V3.
- `apps/mac`: SwiftUI app, built with Swift Package Manager, with two helpers inside: `creativevault-host` (Chrome native messaging) and `creativevault-mcp` (the MCP server over stdio, read only). `scripts/make-app.sh` makes the release app, signed ad hoc.
- `apps/landing`: the landing page.
- `packages/core`: shared types and folder rules. `schema/save.schema.json` is the contract between all parts.
- `packages/tokens`: `tokens.json` is the source, `scripts/build-tokens.mjs` generates CSS and Swift.

Contracts change first, then every part that uses them, in one pull request: `schema/save.schema.json`, `docs/messaging.md` (extension to Mac app), `docs/spec.md` (folder layout, Copy for AI).

## Checks

- Run `npm run check` before you push. CI runs the same script, one workflow per part in `.github/workflows`.
- `npm run hooks` once per clone turns on a pre-push hook (`scripts/pre-push.mjs`). It runs the parts CI would run for the files the push changes, except `mac-release` and `audit`, and stops the push when one fails. `git push --no-verify` skips it.
- Node parts use npm, with `build` and `test` scripts and a committed `package-lock.json`. `test` must exit, not watch.
- The Mac app keeps `Package.swift` in `apps/mac`, with a test target.

## Licence

- The project is GPL-3.0-or-later (`LICENSE`), copyright DesignCheer. Add no code, icons, fonts or media that cannot ship under it.
- Record every third party notice in `THIRD_PARTY_NOTICES.md`. Never add font files (SF Pro may not be passed on) or copies of real websites: their copy, code, screenshots or pictures.
- One exception: the landing's real examples (`apps/landing/capture`, `public/images/real`, `public/media`) are saves of designcheer.com, which DesignCheer owns, photographs included (the founder confirmed this on 30 Nov 2026). No other site appears there.
- No logos of other companies. The exceptions are the Simple Icons brand marks listed in `THIRD_PARTY_NOTICES.md`: the ones the app draws to show where a save came from, and the Claude, Gemini and Cursor marks the landing's hero shows to say which AI apps CreativeVault works with (`apps/landing/lib/ai-marks.ts`, in their Simple Icons colours; the founder asked for them on 30 Nov and 2 Dec 2026).
- Fixtures and examples use invented people, handles and words (Northwind, `example.com`). A real site's name and address, or a book's title and author, may appear where a test needs one, but never their text.

## Git

- Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `style:`, `refactor:`, `test:`).
- `main` is protected. Every change is a branch and a pull request into `main`. Nothing merges without green checks. The code owner, @tonybortone, reviews and merges pull requests from others.
- GitHub lets no one approve their own pull request. So the `main` ruleset lets the repository admin merge the maintainer's own pull requests without that review, still with green checks.
- Outside contributors fork and open a pull request from their fork (`CONTRIBUTING.md`).
- One subject per branch and per pull request. Commit and push the branch after significant work.
- Releases are tags `vX.Y.Z` on `main`, made by the maintainer. The Release workflow builds and publishes them (`docs/structure.md`, Releases).
