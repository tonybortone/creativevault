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

`packages/tokens/tokens.json` is exported from the Figma variables (Theme collection, Light and Dark modes, accent colours) and text styles. Run `npm run tokens` to regenerate CSS and Swift. It refuses to write when a text colour breaks the contrast rules below.

## Contrast

Every text colour reaches at least 4.5 (WCAG AA) on every surface it can sit on, in light and in dark. `scripts/build-tokens.mjs` checks all 248 pairs, so `npm run tokens` and `npm run check` fail when one drops under 4.5.

| Text | Sits on |
| --- | --- |
| `text/primary`, `text/secondary` | `surface/page`, `raised`, `card`, `control`, `selected`, every accent `tint` and every accent `soft` |
| `text/tertiary` | The same neutral surfaces and every accent `tint`. Never on a `soft` |
| `accent/<colour>/text` | The same neutral surfaces, plus its own colour's `tint` and `soft` |
| `text/on-inverse` | `surface/inverse` |

- Tertiary text stays off the softs on purpose. Reaching 4.5 on every soft would make it as dark as secondary in light mode and lighter than secondary in dark mode.
- Accent `solid` is for fills and icons. Text in an accent colour uses its `text` token.
- Text on `surface/toast` has no token yet: `text/on-inverse` in light, `text/primary` in dark, because the toast stays dark in both modes.

### Changed on 14 November 2026

The Figma values were under 4.5 on some surfaces, mostly `surface/control` and the accent softs. Only text colours changed. Each moved in OKLCH lightness alone, darker in light mode and lighter in dark mode, just enough to reach 4.5. The hue stays within 1 degree. Chroma drops only where the colour would otherwise leave sRGB. Update these Figma variables to match:

| Token | Mode | Figma value | New value | Lowest contrast before | Lowest contrast now |
| --- | --- | --- | --- | --- | --- |
| `text/tertiary` | Light | `#6B6B6B` | `#666666` | 4.23 | 4.56 |
| `accent/blue/text` | Light | `#0060DF` | `#0055C6` | 3.76 | 4.51 |
| `accent/green/text` | Light | `#167E33` | `#05762C` | 4.03 | 4.51 |
| `accent/orange/text` | Light | `#C25400` | `#A94901` | 3.61 | 4.52 |
| `accent/pink/text` | Light | `#D6194E` | `#B5003E` | 3.33 | 4.50 |
| `accent/purple/text` | Light | `#8E3CC0` | `#8632B7` | 4.01 | 4.52 |
| `accent/red/text` | Light | `#D92D20` | `#B90501` | 3.20 | 4.51 |
| `accent/teal/text` | Light | `#0A7E92` | `#016D7F` | 3.61 | 4.56 |
| `accent/yellow/text` | Light | `#8F6A00` | `#846100` | 3.94 | 4.52 |
| `accent/indigo/text` | Light | `#4B49C8` | `#4947C6` | 4.38 | 4.51 |
| `text/secondary` | Dark | `#C8C8C8` | `#CCCCCC` | 4.33 | 4.51 |
| `accent/blue/text` | Dark | `#0A84FF` | `#519EFF` | 3.37 | 4.50 |
| `accent/green/text` | Dark | `#30D158` | `#31D259` | 4.48 | 4.52 |
| `accent/orange/text` | Dark | `#FF9F0A` | `#FFA11A` | 4.44 | 4.51 |
| `accent/pink/text` | Dark | `#FF375F` | `#FF6C7C` | 3.49 | 4.50 |
| `accent/purple/text` | Dark | `#BF5AF2` | `#D078FF` | 3.44 | 4.51 |
| `accent/red/text` | Dark | `#FF453A` | `#FF7364` | 3.54 | 4.52 |
| `accent/indigo/text` | Dark | `#7D7BEB` | `#8786F7` | 3.93 | 4.51 |

Unchanged and already at 4.5 or more: `text/primary`, light `text/secondary`, dark `text/tertiary`, dark `accent/teal/text`, dark `accent/yellow/text`, `text/on-inverse`. In dark mode the accent text colours no longer equal their `solid`, as indigo already did.

## Rules from the design

- Greys for structure, Apple system colours in small doses (folders, kinds, states).
- Springs at stiffness 300, damping 30. Reduced motion swaps travel for a 120 ms fade.
- Selected rows use `surface/selected`, toasts use `surface/toast`.
- The setup flow is black and white only.
