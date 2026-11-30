# Technical test notes

Step 0 of `docs/scope.md`: prove the risky part before building the rest. Can the extension save one section of a page with its HTML, the CSS that applies to it and a screenshot, and can it read the timing of an animation?

Short answer: yes for sections and for CSS and Web Animations motion. JavaScript driven motion needs video recording, which the extension now has. The main risks left are web fonts and layout when a site blocks its CSS, and the size of PNG screenshots.

## How to run it

```bash
npm run build
npm run techtest
npm run techtest -- --site https://example.com "body" --site https://www.apple.com "section"
```

The script (`scripts/tech-test.mjs`) starts Chrome for Testing with the built extension, injects the content script and asks it for a capture without any UI (the `cv:extract` message). For each target it writes `index.html`, `styles.css`, `screenshot.png` and `capture.json`. Then it opens the saved `index.html` from disk at the same window width, takes a screenshot of the same element and counts the pixels that differ clearly from the original. That number is the "render difference" below: 0 % means the saved code looks exactly like the page.

Results go to a temp folder that the script prints. Window 1280 × 800 at 2x, as on a Retina Mac.

## Results, 14 November 2026

Chrome for Testing 159, headless. Five fixture parts from `test/fixtures` and the first section of five public sites. Sites change often, so treat the site rows as a snapshot.

| Target | CSS | Rules used | HTML | CSS size | Screenshot (PNG, WebP) | Render difference | Capture time |
| --- | --- | --- | --- | --- | --- | --- | --- |
| fixture hero | rules | 10 of 29 | 1 KB | 2 KB | 278 KB, 6 KB | 0.2 % | 16 ms |
| fixture feature grid | rules | 7 of 29 | 1 KB | 1 KB | 80 KB, 3 KB | 0.7 % | 2 ms |
| fixture pricing with form | rules | 5 of 29 | 1 KB | 1 KB | 46 KB, 2 KB | 0.9 % | 2 ms |
| fixture tall section (2600 px) | rules | 3 of 29 | 1 KB | 1 KB | 1.7 MB, 7 KB | 2.3 % | 1 ms |
| fixture, CSS on another origin | computed | 5 elements | 1 KB | 4 KB | 276 KB, 5 KB | 0 % | 23 ms |
| example.com | rules | 2 of 4 | 2 KB | 1 KB | 221 KB, 48 KB | 11 % | 3 ms |
| stripe.com | computed (5 sheets blocked) | 412 elements | 241 KB | 187 KB | 1.7 MB, 20 KB | 33.4 % | 2151 ms |
| vercel.com | rules | 210 of 11842 | 474 KB | 35 KB | 256 KB, 8 KB | 9.3 % | 268 ms |
| tailwindcss.com | rules | 74 of 5862 | 131 KB | 26 KB | 300 KB, 24 KB | 9.1 % | 250 ms |
| www.apple.com | rules | 119 of 5067 | 19 KB | 43 KB | 2.9 MB, 39 KB | 13.1 % | 71 ms |

Capture time is the content script work (read sheets, clean HTML, CSS, fonts, colours, motion). The screenshot comes on top: about 0.2 s for a part that fits the window. A taller part is one capture through Chrome's debugger, about 0.5 s more for attaching and the debugging bar; only when Chrome refuses the debugger is it stitched, at 0.5 s for every extra screen, because Chrome allows two `captureVisibleTab` calls a second.

| Motion | Read as a recipe | Duration | Easing | Trigger | Style changes in 0.8 s |
| --- | --- | --- | --- | --- | --- |
| CSS transition | yes | 300 ms, delay 50 ms | cubic-bezier(0.34, 1.56, 0.64, 1) | hover | 0 |
| CSS keyframes | yes | 1200 ms | ease-in-out | loop | 0 |
| Web Animations API | yes | 900 ms | ease-out | script | 0 |
| requestAnimationFrame | no | | | | 49 |

## What we learned

### 1. Clean code: the rules mode works on most sites

When the page CSS can be read (four of the five sites and all fixtures), the extension keeps only the author rules that match the part, its children and the ancestors it inherits from, with their `@media`, `@supports` and `@layer` wrappers, variables, `@keyframes`, `@font-face` and `@property` rules. That is 210 of 11842 rules on Vercel and 119 of 5067 on Apple. The CSS is readable, keeps hover and focus states and stays responsive. 26 to 43 KB on real sites, 1 to 2 KB on the fixtures.

The saved copy renders 9 to 13 % different on real sites, against under 1 % on the fixtures. Looking at the pairs, the causes are:

- Web fonts load from the site origin, and some sites only serve fonts to their own pages, so the copy falls back to a system font. Text then wraps differently and everything below moves.
- Live content: counters, marquees and carousels are at another frame in the copy.
- Lazy images that had not loaded yet when the part was captured.
- Layout from outside the part: widths that come from an ancestor's inline style or a container query. Ancestors are kept as empty wrappers with their classes, not their inline styles (Vercel renders wider for this reason).

### 2. When a site blocks its CSS, the fallback looks right but is not good code

Stripe serves its stylesheets from another origin without CORS, so the extension cannot read them and falls back to computed values: each element gets a `cv-N` class with the values that differ from the browser defaults. The look is close but:

- 187 KB of CSS with used pixel values (`grid-template-rows: 412.836px`), so it is not responsive and has no hover states.
- `@font-face` rules live in the blocked sheets, so the web font is lost. This is most of the 33 % difference.
- A WebGL canvas (Stripe's gradient) cannot be read, so it is empty in the copy.

One real bug showed up here and is fixed: links got the browser underline back, because defaults were measured on an `<a>` without `href`. Defaults now use the same `href` and `type`, and an end to end test covers it.

### 3. HTML size follows the framework

474 KB for one Vercel section and 131 KB for Tailwind's, mostly inline SVG and long utility class lists. Fine for the library folder, heavy for Copy for AI. Scripts, event handlers, typed form values, hidden inputs, CSRF tokens and comments are always removed (checked by unit and end to end tests).

### 4. Motion: CSS and Web Animations yes, frame by frame JavaScript no

CSS transitions, CSS keyframes and the Web Animations API (which the Motion library uses for many animations) all give an exact recipe: duration, easing, delay, properties and trigger. Animations driven by `requestAnimationFrame` that write styles every frame leave no recipe, and that includes GSAP; the extension sees about 60 style changes a second and marks the save as `trigger: script`. Those need the video recording planned for 1.1 (offscreen document plus `tabCapture`), which this test did not build.

### 5. Files: the PNG screenshot is the heavy part

A part that fits the window is 50 to 300 KB as PNG at 2x. Tall parts grow fast: 1.7 MB for a 2600 px gradient, 2.9 MB for one Apple section. The WebP preview (600 px wide) stays between 2 and 48 KB. Everything travels to the app as base64 inside one native message, so a part cut at the 12000 px limit could reach about 20 MB (estimated from the Apple section). That is under Chrome's 64 MB limit, but slow. Suggestions:

- Keep PNG for small parts, switch to WebP (lossless, or quality 90) above about 1 MB.
- Or let the Mac app make the preview and send only the full screenshot, as the logic review proposes.

### 6. Chrome and macOS details we hit

- `captureVisibleTab` captures the real window. Viewport emulation in a test browser does not change it, so tests use a real window size at 2x.
- macOS does not let Chrome for Testing start a native host stored in `~/Desktop` or `~/Documents` without a privacy prompt; the host just "exits". This only affects tests (their profiles now live in the temp folder). The real host will live inside the app bundle.
- The Desktop folder of this Mac syncs with iCloud and the disk is almost full, so macOS evicted files from `node_modules` and even from `.git`, and reads hung. `node_modules` now lives in `node_modules.nosync`, which iCloud skips (see README).
- Text hidden by an entrance animation (opacity 0 until it scrolls in) is skipped by the fonts list. Tailwind's section came back with no fonts for this reason.

## Verdict

The risky part works. Sections save with clean, responsive CSS on sites that allow reading their CSS, which is most of them, and the fallback keeps the look on the rest. CSS and Web Animations motion read as a recipe. Go on with version 1.

## Follow ups this test suggests

1. Web fonts: when `@font-face` cannot be read, find the font files in `performance.getEntriesByType('resource')` and save them, or name the family and weights so the user can install them.
2. Keep the inline styles of ancestors that set layout (width, max width, CSS variables), not only their classes.
3. Wait for lazy images in the part before the screenshot (or set `loading=eager` and wait for `load`).
4. Screenshots: WebP above 1 MB, or a lower scale for very tall parts.
5. Count text hidden by entrance animations as used, so its fonts are listed.
6. Motion video recording (1.1) for JavaScript driven animation.
7. The protocol proposals in the logic review (protocol version, files as a list with roles, preview made on the Mac) are not applied yet; they need agreement first.
