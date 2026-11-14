# CreativeVault landing page

The marketing page for CreativeVault, built from Figma (`Landing / Desktop v2` 72:6926 and `Landing / Mobile v2` 76:8025, file `PRIVATE_FIGMA_FILE`) and the motion spec in `assets/motion-reference/MOTION-AND-BUILD-SPEC.md`.

Next.js 16 with a static export, Tailwind CSS 4, Motion 14 and Lucide icons. The page is plain HTML, CSS and JavaScript in `out/`, so any static host can serve it.

## Commands

Run them in `apps/landing`.

| Command | What it does |
| --- | --- |
| `npm ci` | Installs the exact versions from `package-lock.json` |
| `npm run dev` | Development server on port 4310 |
| `npm run build` | Static export into `out/`, with the inline script hashes added to `out/_headers` |
| `npm start` | Serves `out/` on port 4311 with the headers from `out/_headers`, so the preview runs under the real CSP (plain Node, no dependencies) |
| `npm test` | Copy and asset checks; after a build it also checks the exported page |
| `npm run lint` | ESLint |
| `npm run typecheck` | TypeScript |

Set `NEXT_PUBLIC_SITE_URL` at build time once the domain is known. It feeds the canonical link, the sitemap and the Open Graph URLs.

## Where things are

| Path | Contents |
| --- | --- |
| `app/page.tsx` | Page order, skip link and structured data (product and questions) |
| `app/layout.tsx` | Metadata, viewport, the no JavaScript fallback for reveals |
| `app/globals.css` | Tailwind theme mapped to the tokens, type styles, the spring as a CSS easing, CSS animations |
| `app/opengraph-image.png`, `app/apple-icon.png`, `app/icon.svg` | Social card and icons |
| `components/hero` | Hero sentence (one kind and one AI app at a time), the app window with its 3D tilt |
| `components/nav` | Sticky frosted nav and the mobile menu |
| `components/sections` | One file per section, in page order |
| `components/ui` | Buttons, section header, feature card, kind tag, picture and favicon |
| `components/motion` | Motion provider (features load on demand), the scroll reveal and the swap animation |
| `lib` | Site settings and links, motion tokens, questions, the rotation hook |
| `public/images` | Product shots as AVIF with a WebP fallback, favicons in `fav/` |
| `assets/motion-reference` | The motion spec and the two Figma motion clips it was checked against |

## Design rules followed

* Colours come from `packages/tokens/dist/tokens.css` (Theme, Dark mode) plus the five Landing colours from Figma, declared once in `globals.css`. Raw colours appear only in brand art (the app icon gradient) and sample content (the palettes shown in pictures). `npm test` checks this.
* System font stack, no self hosted SF Pro.
* Motion system in `lib/motion.ts`: named springs (smooth is the brand 300 / 30, plus snappy, pop, gentle and float), easings, durations and stagger rules. CSS uses the same springs through `--ease-*` `linear()` curves; `npm test` keeps both in sync. The hero intro is pure CSS so it starts with the first paint.
* Hero pills: the kind and the AI app scroll up like small vertical strips in a seamless loop, one item every `HERO_STEP_SECONDS` (2.5 s, in `components/hero/hero-state.tsx`), the AI app 180 ms after the kind. They never pause for hover or focus; they stop only off screen or in a hidden tab. The Your AI apps change every 1.5 s and pause on mouse hover and keyboard focus. Screen readers get the full list once, never the changes.
* Reduced motion: no marquee, no loop (the full still sentence and the full app grid show instead), no tilt or picker, the save cards show the final frame of their loop, no travel or blur, everything fades in over 120 ms, the Your AI tabs and the card loops start paused and play on Play.
* Pausing (WCAG 2.2.2): the hero pills, the Your AI tabs, the sources marquee and the save card loops each have a Pause and Play control. The hero and marquee controls stay invisible until hovered or focused, and stay visible while paused. The card control sits under the bento and pauses all seven cards on their final frame.
* Save cards: each preview loops one short idea (about 5 s): a readable start, the action, a rest on the final frame, then a soft reset. Only one or two things move at once, with soft easing and no overshoot. A card plays only while 60 percent of it is on screen and the tab is visible, cards start 0.7 s apart, and hovering a card during its rest replays it. Each artboard fits its story in 300 x 224 px, so nothing is cut off on phones. Loops in `components/motion/save-loops.ts`, engine in `components/motion/use-loop.ts`.
* Keyboard: skip link, focus ring on every control, menu traps focus and closes on Escape, tabs move with the arrow keys, Home and End, every hover effect on a control also shows on keyboard focus.
* Tap targets are 44 px or more on mobile. No text under 12 px.

## Checked on 14 November 2026

* `npm run build`, `npm test`, `npm run lint` and `npm run typecheck` pass.
* Compared with both Figma frames at 1440 and 390 px: same sections, order, copy and layout. The hero sentence wraps on the same words as Figma at both sizes. No horizontal scroll at 390 px.
* Lighthouse, mobile and desktop: Accessibility 100, Best Practices 100, SEO 100, no failed audits.
* Performance trace on a phone profile (4x slower CPU, Slow 4G, local server without compression): largest contentful paint 2.2 s, layout shift 0.
* JavaScript on first load is 206 kB gzipped. React and the Next.js runtime are about 165 kB of that; the page code with Motion is about 32 kB, and the Motion animation features (19 kB) load after the page is interactive.

## Before launch

* **Hero picture.** The hero shows the dark library window (Figma `02 Library / Grid · Dark`, 118:13143) from `public/images/hero-library` at 1792 x 1120. A true 2x export (2560 x 1600) would be a little sharper on large retina screens.
* **The film.** The film player and its stand in film were removed in favour of the picture. They are in the git history (commit e82c016 and earlier) if the real film is made later.
* **Muted loops.** Figma shows short loops with a Pause control on the Motion card and on the How it works shot. They are still images until real recordings exist.
* **Links.** `lib/site.ts`: Download for Mac and Add to Chrome point to the pricing section; Privacy and Terms point to anchors that do not exist yet. The contact address `hello@designcheer.com` and the default domain `creativevault.app` are guesses and need to be confirmed.
* **Questions.** Only the first answer is from Figma. The other six are drafted from `docs/scope.md` and `docs/spec.md` and need a final read.
* **Shortcut.** How it works shows ⌃ ⇧ C (Control Shift C), the extension shortcut since its commit 73dd080: Option C typed a cedilla on many keyboard layouts. Figma still shows ⌥ C.
* **Hosting.** Serve `out/` with compression and long cache headers for `/_next/static` and `/images`. The page is not deployed.
* **Security headers.** `public/_headers` (Cloudflare Pages and Netlify) sets a strict Content Security Policy, no framing, `nosniff`, a referrer policy and a permissions policy. `npm run build` adds the hashes of Next's inline scripts to it (`scripts/csp-hashes.mjs`), so deploy what `npm run build` makes, not a bare `next build`. Keep host script injection off (Cloudflare Rocket Loader, automatic Web Analytics). On another host, copy these headers into its config.
* **Feature status.** `lib/features.ts` is the one list of what ships in which version. The FAQ and the "Coming in" tags read from it, and a test fails if copy writes a version number by hand. Connecting AI apps (version 1.1) is tagged on the Your AI step.
