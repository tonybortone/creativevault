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

- `apps/extension`: Chrome extension, TypeScript, Manifest V3.
- `apps/mac`: SwiftUI app, built with Swift Package Manager for now, Xcode later for signing.
- `packages/core`: shared types and folder rules. `schema/save.schema.json` is the contract between all parts.
- `packages/mcp`: MCP server over stdio. Read only by default.
- `packages/tokens`: `tokens.json` is the source, `scripts/build-tokens.mjs` generates CSS and Swift.

## Git

- Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `style:`, `refactor:`, `test:`).
- Commit and push after significant work.
