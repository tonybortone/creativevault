# CreativeVault landing page

The marketing page for CreativeVault. The 15 November 2026 redesign follows `specs/landing-bento.md` (private design notes, not in this repository; the `specs/` mentions in comments point there): a marked.dev style bento with real content only. marked.dev gives structure, rhythm and motion; the brand stays CreativeVault's own (SF Pro, the tokens, the buttons and cards).

Next.js 16 with a static export, Tailwind CSS 4, Motion 14 and Lucide icons. The page is plain HTML, CSS and JavaScript in `out/`, so any static host can serve it.

## Commands

Run them in `apps/landing`.

| Command | What it does |
| --- | --- |
| `npm ci` | Installs the exact versions from `package-lock.json` |
| `npm run dev` | Development server on port 4310; content still waiting for the capture shows as dashed placeholders |
| `npm run build` | The launch guard (`test/launch.test.mjs`), then the static export into `out/`, with the inline script hashes added to `out/_headers` |
| `npm run build:vercel` | `npm run build`, then the Vercel Build Output in `.vercel/output` (`scripts/vercel-output.mjs`); Vercel runs this |
| `npm start` | Serves `out/` on port 4311 with the headers from `out/_headers`, so the preview runs under the real CSP (plain Node, no dependencies) |
| `npm test` | Copy, content and structure checks; after a build it also checks the exported pages |
| `npm run lint` | ESLint |
| `npm run typecheck` | TypeScript |

The site's address feeds the canonical link, the sitemap and the Open Graph URLs. `scripts/site-url.mjs` finds it: `NEXT_PUBLIC_SITE_URL` when it is set, otherwise on Vercel the address Vercel gives the deployment, otherwise none, and `lib/site.ts` uses its own fallback. `next.config.ts` hands the result to the page.

A build is a production build when it has an address or runs on a static host (`VERCEL`, `CF_PAGES` or `NETLIFY` set). `test/launch.test.mjs` then requires the real links and the capture, and it fails a host build that has no address. A plain CI build, as on GitHub, is not a production build.

## The page

Five sections, in this order (`app/page.tsx`):

| Section | id | What it shows |
| --- | --- | --- |
| Hero | `top` | The moving sentence, the buttons and the real still of the library. The kind pill steps through the six kinds, each with its icon in its accent colour and its word; the AI pill steps through the marks of Claude, Gemini and Cursor in their colours (`lib/ai-marks.ts`). Each kind with a card in the still rings it with the app's arrival ring |
| How it works (the bento) | `how-it-works` | Two wide moving cards (find by colour, font or words; save from any page) over three calm small ones (Copy for AI; yours to keep; keyboard first), each holding one centred panel (`STAGE_PANEL`) |
| What you can save | `what-you-can-save` | The kinds browser: one tab per kind, one real preview each; Sections and Animations are short real videos of the extension at work. No Posts tab: its only example was someone else's work |
| Open source | `open-source` | Free and open source under the GNU GPL, and the closing call |
| Questions | `questions` | The FAQ, built from the feature list |

## Where things are

| Path | Contents |
| --- | --- |
| `app/page.tsx` | Page order, skip link and structured data (product and questions) |
| `app/layout.tsx` | Metadata, viewport, the no JavaScript fallback (reveals shown, FAQ answers and kinds rows listed, controls that need scripts hidden) |
| `app/privacy`, `app/terms`, `components/legal`, `lib/legal.ts` | The Privacy and Terms pages: one reading page, its text in `lib/legal.ts` |
| `app/not-found.tsx` | The 404 page, served for every address the site does not have |
| `app/globals.css` | Tailwind theme mapped to the tokens, type styles, the springs as CSS easings, the hero intro, the bento caret and mask |
| `components/hero` | The sentence, its state and clock, and the still (`hero-shot.tsx`) |
| `components/bento` | The bento cards, their loops (`loops.ts`) and the copies of real screens (the search field, reason chip, receipt) |
| `components/kinds` | The kinds browser |
| `components/sections` | One file per section, in page order |
| `components/motion` | Motion provider, scroll reveal, the loop engine (`use-loop.ts`) and its page wide Pause |
| `components/ui` | Buttons, section header, kind chips, Coming tag, the capture placeholder, picture and video |
| `lib/features.ts` | What ships in which version: the one list the tags, the FAQ and the description read |
| `lib/captured.json`, `lib/captured.ts` | What the real capture recorded; the stub `{ "capturedAt": null }` until it runs |
| `lib/kinds.ts`, `lib/faq.ts`, `lib/site.ts` | The kinds browser rows, the questions, site settings and links |
| `public/images` | Real captures in `real/`, from the capture. No third party logos, except the AI apps' marks in the hero (`lib/ai-marks.ts`, from Simple Icons, in their Simple Icons colours) |
| `public/_headers` | The security headers (see Hosting) |
| `scripts` | The site's address (`site-url.mjs`), the CSP hashes (`csp-hashes.mjs`), the Vercel output (`vercel-output.mjs`) and the local preview (`preview.mjs`) |

## Rules this page keeps

* **Brand.** System font only (SF Pro on Apple devices; SF Mono for the kind chips and tags). Colours come from `packages/tokens/dist/tokens.css` plus the five Landing surfaces, declared once in `globals.css`. Raw colours appear only in the favicon (`app/icon.svg`, and `app/favicon.ico` drawn from it at 16 and 32 px) and in `lib/captured.json` (the colours of real saves). The app icon is the Kept card, drawn from the shapes of `packages/tokens/assets/icon/icon-compact.svg` with token colours; `npm test` checks both.
* **Real things only.** Every example is a real save of a real website, exactly as the app and the extension write it: its screenshot, its files and its data. Nothing redrawn, mocked or invented. CreativeVault's own UI (the search field, the reason chip, the receipt, the key caps) is drawn in HTML only as a value for value copy of a real screen, named in a comment next to it, with every deviation written there too. No drawn wireframes, invented sites or invented people.
* **Never sell what is not built.** Every unbuilt thing reads its label from `lib/features.ts`. Search by colour, font and the words in pictures has shipped: it wears no tag, and the FAQ and the description name it. Connecting AI apps is named only in the FAQ, as coming in its version; the page never says MCP. Sync between Macs is not claimed. A test fails if copy writes a version number by hand.
* **Copy.** English, no dashes in prose, never "we", "our" or "us". `npm test` checks the words of every string in `app`, `components` and `lib`, including words joined by a hyphen in prose.
* **Motion.** Named springs in `lib/motion.ts`, the same curves in CSS (`npm test` keeps them in sync). The two wide cards loop on the Web Animations API: transform and opacity only, at most 14 s, nothing overshoots, they play only while 60 percent visible and start 0.7 s apart, a mouse over a card holds it, and one Pause stops both (WCAG 2.2.2). The small cards stay still apart from their reveal; Copy for AI presses once. The hero pills step every 2.5 s with their own Pause. The FAQ room opens and closes without a tween; only the answer fades and moves. Engines without CSS linear() get cubic bezier stand ins (lib/motion.ts and globals.css), and every Web Animations call is guarded, so motion can never stop the page. The Sections and Animations videos pause and play with a click, and have their own Pause. Every Pause is out of sight and out of the pointer's way until it has keyboard focus (`lib/keyboard-only.ts`, the founder's choice on 2 Dec 2026: no buttons in sight), so WCAG 2.2.2 keeps its mechanism for keyboard and screen reader users.
* **Reduced motion.** The still sentence, no clock and no ring; the bento loops start paused on their rest frame and Play runs opacity only versions; the caret is hidden; the video does not start by itself; everything else fades in 120 ms.
* **Buttons.** Download for Mac and Get the Chrome extension (Chrome extension in the nav) say what happens. The hero's note under them says the app needs macOS 14 or later and offers both ways in: Install with one command, which jumps to the install box (`#install`, `components/ui/install-command.tsx`) under the open source card's buttons, and the README's steps to allow the download (founder, 30 Nov 2026). The box shows the one line installer from `INSTALL` in `lib/site.ts` with a Copy button, and its caption claims only what `scripts/install.sh` does; the FAQ says the Chrome extension still needs one step in your browser.
* **Type.** The h1 is bold, 32 px on phones and 56 px from 768 px, so it is never smaller or lighter than a section title (Figma has it semibold, 30, 44 and 56 px). The first two hero lines join from 1100 px.
* **Keyboard.** Skip link, focus ring on every control, the menu traps focus and closes on Escape, the kinds tabs take both arrow pairs with Home and End, the selected tab carries a bar, and the kinds panel is a tab stop. Bento cards have no tab stops. Tap targets are 44 px or more on phones. No text under 12 px, except the 11 px esc key cap in card A's search field, which copies the app's ⌘K field at 0.85 scale.

## Real content

`lib/captured.json` is written by the capture (`capture/`) from the real app, extension and search, never by hand. Every example is a save of designcheer.com, which DesignCheer owns, photographs included; no other site appears (the repository's licence rules in `CLAUDE.md`). Every example is the save exactly as the app wrote it. Until it runs, cards A and B, the hero still, the kinds previews, and card D's space picture keep their size and show nothing in a build (a dashed placeholder under `npm run dev`). A production build fails until the capture exists (`test/launch.test.mjs`).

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

* 30 November 2026: the export served by `npm start` was checked in Chromium on desktop and phone sizes, with reduced motion and with Lighthouse, before the capture. Lighthouse and the budget above are measured again after the capture.
* 15 November 2026, the redesign: lint, typecheck, build and `npm test` pass on CI.
* 14 November 2026, the page before the redesign: Lighthouse Accessibility, Best Practices and SEO 100; largest contentful paint 2.2 s on the phone profile; layout shift 0; 206 kB of JavaScript on first load.

## Hosting

The site is hosted on Vercel, on the founder's personal account, as a project whose Root Directory is `apps/landing`. `vercel.json` sets the install command (`npm ci`) and the build command, `npm run build:vercel`: the launch guard, the static export, the CSP hashes, then `scripts/vercel-output.mjs`, which turns `out/` into Vercel's Build Output. That output serves the headers of `out/_headers` on every response, a year of caching for the hashed files in `/_next/static`, each page without `.html` (`/privacy`) and `404.html` for every other address.

No environment variable is needed until a domain is bought: on Vercel the site's address is the one Vercel gives the deployment (the project's production address for production, the deployment's own address for a preview). Once there is a domain, set `NEXT_PUBLIC_SITE_URL` in the Vercel project to its origin, exactly as the site answers on it (with or without `www`), and the canonical link, the sitemap and the Open Graph URLs follow.

Every Vercel build is a production build, previews included, so it fails until the capture exists.

**Security headers.** `public/_headers` sets a strict Content Security Policy, no framing, `nosniff`, a referrer policy, a permissions policy, HSTS and a cross origin opener policy. `npm run build` adds the hashes of Next's inline scripts to `out/_headers` (`scripts/csp-hashes.mjs`). Vercel serves these headers through `scripts/vercel-output.mjs` and the local preview through `scripts/preview.mjs`, so deploy what `npm run build:vercel` makes, never a bare `next build`: without the hashes the policy blocks the page's own scripts. Keep host features that inject scripts turned off (on Vercel, the Toolbar on preview deployments): the policy blocks them.
