# CreativeVault landing page

The marketing page for CreativeVault. The 15 November 2026 redesign follows `specs/landing-bento.md` (in the shared notes folder): a marked.dev style bento with real content only. marked.dev gives structure, rhythm and motion; the brand stays CreativeVault's own (SF Pro, the tokens, the buttons and cards).

Next.js 16 with a static export, Tailwind CSS 4, Motion 14 and Lucide icons. The page is plain HTML, CSS and JavaScript in `out/`, so any static host can serve it.

## Commands

Run them in `apps/landing`.

| Command | What it does |
| --- | --- |
| `npm ci` | Installs the exact versions from `package-lock.json` |
| `npm run dev` | Development server on port 4310; content still waiting for the capture shows as dashed placeholders |
| `npm run build` | Static export into `out/`, with the inline script hashes added to `out/_headers` |
| `npm start` | Serves `out/` on port 4311 with the headers from `out/_headers`, so the preview runs under the real CSP (plain Node, no dependencies) |
| `npm test` | Copy, content and structure checks; after a build it also checks the exported page |
| `npm run lint` | ESLint |
| `npm run typecheck` | TypeScript |

Set `NEXT_PUBLIC_SITE_URL` at build time once the domain is known. It feeds the canonical link, the sitemap and the Open Graph URLs, and it marks a production build: `test/launch.test.mjs` then requires the real links, the capture and every cleared slot.

## The page

Five sections, in this order (`app/page.tsx`):

| Section | id | What it shows |
| --- | --- | --- |
| Hero | `top` | The moving sentence, the buttons and the real still of the library; each new kind in the sentence rings its card with the app's arrival ring |
| How it works (the bento) | `how-it-works` | Two wide moving cards (find by colour, font or words; save from any page) over three calm small ones (Copy for AI; yours, on up to 3 Macs; keyboard first) |
| What you can save | `what-you-can-save` | The kinds browser: one tab per kind, one real preview each; Sections is a short real video |
| Pricing | `pricing` | 49 € once, and the closing call |
| Questions | `questions` | The FAQ, built from the feature list |

## Where things are

| Path | Contents |
| --- | --- |
| `app/page.tsx` | Page order, skip link and structured data (product and questions) |
| `app/layout.tsx` | Metadata, viewport, the no JavaScript fallback for reveals |
| `app/globals.css` | Tailwind theme mapped to the tokens, type styles, the springs as CSS easings, the hero intro, the bento caret and mask |
| `components/hero` | The sentence, its state and clock, and the still (`hero-shot.tsx`) |
| `components/bento` | The bento cards, their loops (`loops.ts`) and the copies of real screens (the search field, reason chip, receipt) |
| `components/kinds` | The kinds browser |
| `components/sections` | One file per section, in page order |
| `components/motion` | Motion provider, scroll reveal, the loop engine (`use-loop.ts`) and its page wide Pause |
| `components/ui` | Buttons, section header, kind chips, Coming tag, content slot, picture, video and favicon |
| `lib/features.ts` | What ships in which version: the one list the tags, the FAQ and the description read |
| `lib/content.ts` | Who may appear on the page: the clearance slots |
| `lib/captured.json`, `lib/captured.ts` | What the real capture recorded; the stub `{ "capturedAt": null }` until it runs |
| `lib/kinds.ts`, `lib/faq.ts`, `lib/site.ts` | The kinds browser rows, the questions, site settings and links |
| `public/images` | Real captures in `real/` (from the capture) and the favicons the page may show in `fav/` |

## Rules this page keeps

* **Brand.** System font only (SF Pro on Apple devices; SF Mono for the kind chips and tags). Colours come from `packages/tokens/dist/tokens.css` plus the five Landing surfaces, declared once in `globals.css`. Raw colours appear only in the favicon (`app/icon.svg`) and in `lib/captured.json` (the colours of real saves). The app icon is the Kept card, drawn from the shapes of `packages/tokens/assets/icon/icon-compact.svg` with token colours; `npm test` keeps them equal. `npm test` checks this.
* **Real things only.** Every picture of a website, a save or the app is a real capture made with the real app and the real extension. CreativeVault's own UI (the search field, the reason chip, the receipt, the key caps) is drawn in HTML only as a value for value copy of a real screen, named in a comment next to it, with every deviation written there too. No drawn wireframes, invented sites or invented people.
* **Third party sites** appear only through a cleared slot in `lib/content.ts`: owned by DesignCheer, written permission, an anonymous crop, or (for the AI logos in the hero pill) a product's own mark kept by the founder's decision. Anything else renders nothing in a build. `npm test` fails on any other domain in the code.
* **Never sell what is not built.** Every unbuilt thing reads its label from `lib/features.ts`. Search by colour, font and the words in pictures wears Coming soon until the founder sets its release. Connecting AI apps is named only in the FAQ, as coming in its version; the page never says MCP. Sync between Macs is not claimed. A test fails if copy writes a version number by hand.
* **Copy.** English, no dashes in prose, never "we", "our" or "us". `npm test` checks the words of every string in `components` and `lib`.
* **Motion.** Named springs in `lib/motion.ts`, the same curves in CSS (`npm test` keeps them in sync). The two wide cards loop on the Web Animations API: transform and opacity only, at most 14 s, nothing overshoots, they play only while 60 percent visible and start 0.7 s apart, a mouse over a card holds it, and one Pause under the bento stops both (WCAG 2.2.2). The small cards stay still apart from their reveal; Copy for AI presses once. The hero pills step every 2.5 s with their own quiet Pause. The Sections video has its own always visible Pause.
* **Reduced motion.** The still sentence, no clock and no ring; the bento loops start paused on their rest frame and Play runs opacity only versions; the caret is hidden; the video does not start by itself; everything else fades in 120 ms.
* **Keyboard.** Skip link, focus ring on every control, the menu traps focus and closes on Escape, the kinds tabs take both arrow pairs with Home and End. Bento cards have no tab stops. Tap targets are 44 px or more on phones. No text under 12 px, except the 11 px esc key cap in card A's search field, which copies the app's ⌘K field at 0.85 scale.

## Real content

`lib/captured.json` is written by the capture (work item L3, `capture/`) from the real app, extension and search on DesignCheer's own site, never by hand. Until it runs, cards A and B, the hero still, the kinds previews, the folder pocket and the pill stickers keep their size and show nothing in a build (a dashed placeholder under `npm run dev`). A production build fails until the capture exists (`test/launch.test.mjs`).

## Budget

Measured on a production build served by `npm start`, Lighthouse mobile (4x CPU, Slow 4G) and desktop.

| Metric | Budget |
| --- | --- |
| Largest contentful paint, mobile | 2.0 s or less (the hero still, preloaded) |
| Layout shift | 0 |
| Interaction to next paint | 100 ms or less |
| JavaScript on first load, gzipped | 190 kB or less; page code without React and Next 28 kB or less |
| Images above the fold | 120 kB or less |
| Whole page without the video | 700 kB or less |
| Video | only near the kinds section; 1.2 MB MP4 or 0.9 MB WebM at most |
| Origins | self only (the CSP stays) |
| Running loops | 2 at most at once; all stop off screen and in hidden tabs |

`test/launch.test.mjs` checks the file sizes of every captured asset in a production build.

## Checked

* 15 November 2026, the redesign: lint, typecheck, build and `npm test` pass on CI. It has not been looked at in a browser yet (this Mac had no room for a local build); the visual check against marked.dev, Lighthouse and the budget above come once there is room, then again after the capture.
* 14 November 2026, the page before the redesign: Lighthouse Accessibility, Best Practices and SEO 100; largest contentful paint 2.2 s on the phone profile; layout shift 0; 206 kB of JavaScript on first load.

## Before launch

* **The capture** (L3): needs the founder's answers on the hero photograph and the recording setup (open questions 2 and 9 of the spec).
* **Search.** Set `FEATURES.search.release` once the founder decides whether search by colour, font and words ships in 1.0 (open question 6); the tag, the FAQ and the description follow.
* **Links.** `lib/site.ts`: Download for Mac and Add to Chrome point to the pricing section until the download, the Chrome Web Store listing and payments exist; Privacy and Terms point to anchors that do not exist yet. The contact address and the domain are to be confirmed.
* **Questions.** Only the first answer is from Figma; the others need a final read.
* **Hosting.** Serve `out/` with compression and long cache headers for `/_next/static`, `/images` and `/media`. The page is not deployed.
* **Security headers.** `public/_headers` (Cloudflare Pages and Netlify) sets a strict Content Security Policy, no framing, `nosniff`, a referrer policy and a permissions policy. `npm run build` adds the hashes of Next's inline scripts to it (`scripts/csp-hashes.mjs`), so deploy what `npm run build` makes, not a bare `next build`. Keep host script injection off (Cloudflare Rocket Loader, automatic Web Analytics). On another host, copy these headers into its config.
