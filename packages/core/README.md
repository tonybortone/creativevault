# Core

Shared rules for every part of CreativeVault, in TypeScript. The extension uses it today and the MCP server will; the Mac app follows the same rules in Swift.

- What a save is: `schema/save.schema.json` at the repository root, mirrored by `src/types.ts` and checked by `validateSave` in `src/save.ts`.
- How the library folder is laid out: `docs/spec.md`, section 1, and `src/folders.ts` (folder names, `textPath`, `locateText`).
- The native messaging contract: `docs/messaging.md`, and `src/messages.ts`.
- Copy for AI Markdown: `src/markdown.ts`.
- Prompt saves: `src/prompt.ts` (the tool table, variables, front matter, titles). Code saves: `src/code.ts` (the language table, reading a language, titles). Secret masking: `src/privacy.ts`.

The rules shared with the Mac app have their cases in `schema/fixtures/*.json`. `test/kinds.test.ts` runs every case that has a TypeScript function here, and the Mac app's `SharedFixtureTests` run the same cases in Swift, so the two cannot drift. Writing `highlights.md` and filling a prompt's variables happen in the Mac app only, so only Swift runs those cases.

The package has no build and no `node_modules` of its own: `npm test` in `apps/extension` runs these tests.
