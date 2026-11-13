# Design

All design is in one Figma file: [Project own library](https://www.figma.com/design/PRIVATE_FIGMA_FILE/Project-own-library).

## Where things are

| What | Page | Section or frame |
| --- | --- | --- |
| App, light (32 pages, grouped and numbered) | Screens | CreativeVault · App v2 |
| App, dark (same 32 pages) | Screens | CreativeVault · App v2 · Dark |
| Setup flow (7 steps, playable as the "Setup" flow) | Screens | CreativeVault · Setup |
| Landing page, desktop and mobile | Screens | Landing page (Landing / Desktop v2, Landing / Mobile v2) |
| Components, light | Components | Interaction kit, Library kit |
| Components, dark | Components | Components · Dark |
| Motion references | Inspirations | Motion references |

Motion notes and the original reference videos: `../creativevault-motion-refs` and `../2026-11-12-MOTION-REFERENCES.md` in the DesignCheer folder.

## Tokens

`packages/tokens/tokens.json` is exported from the Figma variables (Theme collection, Light and Dark modes, accent colours) and text styles. Run `node scripts/build-tokens.mjs` to regenerate CSS and Swift.

## Rules from the design

- Greys for structure, Apple system colours in small doses (folders, kinds, states).
- Springs at stiffness 300, damping 30. Reduced motion swaps travel for a 120 ms fade.
- Selected rows use `surface/selected`, toasts use `surface/toast`.
- The setup flow is black and white only.
