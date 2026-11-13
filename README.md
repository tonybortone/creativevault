# CreativeVault

Save any part of any website, with its code and its motion, into a library that lives in a folder on your Mac. Give any save to your AI with Copy for AI, or let Claude, ChatGPT and other apps read the library through MCP.

Made by DesignCheer. Pay once (49 €), free for the first 20 saves.

## What is in this repository

| Folder | What it is | Stack |
| --- | --- | --- |
| `apps/extension` | Chrome extension that captures parts of a page | TypeScript, Manifest V3 |
| `apps/mac` | The Mac app: library, spaces, search, settings | Swift, SwiftUI |
| `packages/core` | Shared rules: what a save is and how the library folder is laid out | TypeScript types plus the JSON schema |
| `packages/mcp` | MCP server so AI apps can search and read saves | TypeScript, Model Context Protocol SDK |
| `packages/tokens` | Colours, type and shadows exported from Figma | JSON source, generated CSS and Swift |
| `schema` | JSON schema for `save.json` | JSON Schema |
| `docs` | Scope, build spec, decisions, design links | Markdown |

## Start here

1. Read `docs/scope.md` (what version 1 includes) and `docs/spec.md` (how it works).
2. Design lives in Figma, see `docs/design.md`.
3. Rebuild the design tokens after a Figma change:

```bash
node scripts/build-tokens.mjs
```

## Status

Repository set up. No feature code yet. Next step: a one week technical test of the riskiest part (see `docs/scope.md`).
