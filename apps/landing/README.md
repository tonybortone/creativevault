# CreativeVault landing page

The marketing page for CreativeVault, built from Figma (`Landing / Desktop v2` 72:6926 and `Landing / Mobile v2` 76:8025, file `PRIVATE_FIGMA_FILE`) and the motion spec in `assets/motion-reference/MOTION-AND-BUILD-SPEC.md`.

Next.js 16 with a static export, Tailwind CSS 4, Motion 14 and Lucide icons. The page is plain HTML, CSS and JavaScript in `out/`, so any static host can serve it.

## Commands

Run them in `apps/landing`.

| Command | What it does |
| --- | --- |
| `npm ci` | Installs the exact versions from `package-lock.json` |
| `npm run dev` | Development server on port 4310 |
| `npm run build` | Static export into `out/` |
| `npm start` | Serves `out/` on port 4311 |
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
| `components/hero` | Hero sentence with picture chips, film player with preview loop and chapters |
| `components/nav` | Sticky frosted nav and the mobile menu |
| `components/sections` | One file per section, in page order |
| `components/ui` | Buttons, section header, feature card, kind tag, picture and favicon |
| `components/motion` | Motion provider (features load on demand) and the scroll reveal |
| `lib` | Site settings and links, motion tokens, film data, questions |
| `public/images` | Product shots as AVIF with a WebP fallback, favicons in `fav/` |
| `public/media` | Stand in film, its preview loop, captions and chapters |
| `scripts/make-film.sh` | Builds the stand in film from the product shots |
| `assets/motion-reference` | The motion spec and the two Figma motion clips it was checked against |

## Design rules followed

* Colours come from `packages/tokens/dist/tokens.css` (Theme, Dark mode) plus the five Landing colours from Figma, declared once in `globals.css`. Raw colours appear only in brand art (the app icon gradient) and sample content (the palettes shown in pictures). `npm test` checks this.
* System font stack, no self hosted SF Pro.
* One spring for everything (stiffness 300, damping 30). CSS transitions use the same spring through `--ease-spring`, a `linear()` curve sampled from it. The hero intro is pure CSS so it starts with the first paint.
* Reduced motion: no marquee, no preview loop, no travel or blur, everything fades in over 150 ms, the Your AI tabs stop advancing and work on click.
* Keyboard: skip link, focus ring on every control, menu traps focus and closes on Escape, tabs move with the arrow keys, Home and End, the marquee pauses on focus.
* Tap targets are 44 px or more on mobile. No text under 12 px.

## Checked on 14 November 2026

* `npm run build`, `npm test`, `npm run lint` and `npm run typecheck` pass.
* Compared with both Figma frames at 1440 and 390 px: same sections, order, copy and layout. The hero sentence wraps on the same words as Figma at both sizes. No horizontal scroll at 390 px.
* Lighthouse, mobile and desktop: Accessibility 100, Best Practices 100, SEO 100, no failed audits.
* Performance trace on a phone profile (4x slower CPU, Slow 4G, local server without compression): largest contentful paint 2.2 s, layout shift 0.
* JavaScript on first load is 206 kB gzipped. React and the Next.js runtime are about 165 kB of that; the page code with Motion is about 32 kB, and the Motion animation features (19 kB) load after the page is interactive.

## Before launch

* **The film.** `public/media/film.mp4` is a stand in made from the product shots (40 s, the same five chapters). Replace it and `film-preview.mp4` with the real screen recording; the chapter times and captions in `lib/film.ts` and `public/media/*.vtt` stay valid if the chapters keep their times. Rewrite the captions to match the real voice over.
* **Muted loops.** Figma shows short loops with a Pause control on the Motion card and on the How it works shot. They are still images until real recordings exist.
* **Links.** `lib/site.ts`: Download for Mac and Add to Chrome point to the pricing section; Privacy and Terms point to anchors that do not exist yet. The contact address `hello@designcheer.com` and the default domain `creativevault.app` are guesses and need to be confirmed.
* **Questions.** Only the first answer is from Figma. The other six are drafted from `docs/scope.md` and `docs/spec.md` and need a final read.
* **Shortcut.** How it works shows ⌥ C as in Figma. The logic review proposes ⌃⇧C, because Option C types a cedilla on many keyboard layouts. Update both together.
* **Hosting.** Serve `out/` with compression and long cache headers for `/_next/static` and `/images`. The page is not deployed.
