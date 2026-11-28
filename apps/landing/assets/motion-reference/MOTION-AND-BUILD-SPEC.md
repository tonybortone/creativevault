# CreativeVault landing: motion and build spec

Dark landing page, version 2. Everything here matches the Figma file **Project own library**, page Screens, section Landing page.

## Where things are

| What | Where |
| --- | --- |
| Desktop page | Figma `72:6926` Landing / Desktop v2 (1440 wide) |
| Mobile page | Figma `76:8025` Landing / Mobile v2 (390 wide) |
| Hero intro clip | Figma `88:9946` Motion / Hero intro (1440 x 1080, 8 s) |
| Your AI clip | Figma `112:12117` Motion / Your AI (18 s, three steps) |
| Videos | Rendered from the two clips above in Figma (30 fps). They are not kept in this repository. |
| Landing kit | Figma `71:6802` (CTA, Section header, Feature, Save tile, Step, Check, FAQ item, Inline chip `95:10979`, Your AI `111:12620`, Video controls, Loop control, Hero word) |
| Mobile menu | Figma `115:12167` Landing / Mobile menu (overlay) |
| Notes | Figma `5:1098` Landing page, notes |

## 1. Colour tokens

The page uses the Theme collection in Dark mode plus a small Landing collection.

```css
:root {
  /* Landing collection */
  --landing-canvas: #121212;
  --landing-card: #1a1a1a;
  --landing-elevated: #232323;
  --landing-line: #2a2a2a;
  --landing-line-strong: #3a3a3a;

  /* Theme collection, Dark mode */
  --text-primary: #ffffff;
  --text-secondary: #d4d4d4;
  --text-tertiary: #a3a3a3;
  --surface-control: #262626;
  --surface-inverse: #ffffff;   /* primary button */
  --text-on-inverse: #000000;

  /* Kind colours, Dark mode (text on tint) */
  --kind-animation: #bf5af2;  --kind-animation-tint: #2a1435;
  --kind-section:   #0a84ff;  --kind-section-tint:   #021d38;
  --kind-font:      #5e5ce6;  --kind-font-tint:      #151433;
  --kind-colour:    #ff375f;  --kind-colour-tint:    #380c15;
  --kind-icon:      #ff9f0a;  --kind-icon-tint:      #382302;
}
```

Contrast on the canvas: primary 18.7:1, secondary 12.6:1, tertiary 7.4:1. All body text passes WCAG AA.

## 2. Motion tokens

```ts
// motion.ts (Motion for React)
export const spring = { type: "spring", stiffness: 300, damping: 30, mass: 1 } as const;
export const fade = { duration: 0.24, ease: [0, 0, 0.58, 1] } as const;   // ease out
export const stagger = 0.06;           // 60 ms between siblings
export const reveal = { y: 24, amount: 0.2, once: true };
export const reducedFade = { duration: 0.15 };
```

Rules:
* One spring for every move. Text never bounces.
* Animate only `transform`, `opacity` and `filter`.
* Every reveal plays once.
* In Figma Motion the same spring is a custom spring with bounce 0.13.

## 3. Hero

### The sentence
"Save [sections], [animations] and [colours] from any website, ready for [your AI]"

* SF Pro Display Semibold 56 px, line height 118 percent, letter spacing minus 2 percent (30 px on mobile). Centered, 900 px wide, words wrap naturally.
* Each word in brackets is an inline chip: a #232323 pill with a small real preview (section, animation, colour palette) or the names of the AI apps (Claude, ChatGPT, Gemini, Cursor) on a small tag. The page shows no third party logos. The preview is tilted a few degrees, with a 2 px white edge and a soft shadow, like a sticker.
* Chips straighten and the pill brightens to #3A3A3A on hover, on the spring.
* Build it as real text: each chip is an inline `span` with `display: inline-flex`, so the sentence stays one heading for screen readers. The pictures are `aria-hidden`.

### Background
Plain #121212 behind the hero. No gradients, glows, lines or custom cursor.

### Intro timeline (on load, seconds)

| Time | Element | Change |
| --- | --- | --- |
| 0.00 to 0.45 | Chip "For Mac, with a helper for Chrome" | opacity 0 to 1, y 10 to 0 |
| 0.10 onward | Each word and chip of the sentence, 45 ms apart | opacity 0 to 1, y 24 to 0 on the spring; words lose a 10 px blur, chips scale 0.7 to 1 and turn from minus 6 to 0 degrees |
| 0.75 to 1.25 | Lead line | opacity 0 to 1, y 16 to 0, blur 10 to 0 |
| 0.95 to 1.45 | Buttons and the note under them | opacity 0 to 1, y 16 to 0 |
| 1.10 to 2.10 | Film player and chapters | opacity 0 to 1, y 100 to 0, scale 0.95 to 1 on the spring |
| 1.80 onward | Chapters, 60 ms apart | opacity 0 to 1, y 12 to 0 |
| 2.50 to 3.10 | Toast "Saved to Motion" in the player | drops 28 px on the spring, leaves at 6.2 s |

### The film in the hero
* The player sits under the buttons. Poster: the library window on a plain #1A1A1A card.
* A muted 8 s preview loops in the player once it is in view. "Watch the film" or a click on the player plays the full 40 s film from the start, muted with captions on.
* Chapters under the player jump the film. On mobile they scroll sideways.

## 4. Your AI

Keep it minimal: three tabs with a title only, then one big picture and one sentence. Nothing else on the stage.

| Step | Tab | Picture | Sentence |
| --- | --- | --- | --- |
| 1 | Copy for AI | A white "Copy for AI" button above a chat box. The box holds the Card lift save (thumbnail, name, "framer.com · HTML, CSS and timing"), the message "Make my pricing cards lift like this." and a send button | Click Copy for AI on any save. Paste it into any chat, code included. |
| 2 | Connect your AI | Claude, ChatGPT, Gemini and Cursor as four large app tiles, each with a green check | Or connect Claude, ChatGPT, Gemini or Cursor once. They open your library by themselves. |
| 3 | Build in your style | A small pill "Made with your Arc palette and Card lift" above a browser window with a pricing section in that palette | Ask for a page, and your AI builds it with the things you saved. |

Behaviour:
* Each step plays for 6 s. A 2 px bar on top of the active tab fills from 0 to 100 percent, linear, white on #3A3A3A. The active number turns white, the other tabs stay grey.
* Then the next picture fades in and rises 10 px on the spring. After step 3 it loops to step 1.
* Inside a step only the picture moves: it scales from 0.96 to 1 as it arrives. The sentence fades with it.
* Click or keyboard on a tab jumps to it and restarts its bar. Hover on the stage pauses the timer and the bar.
* Only runs while the section is in view. Reduced motion: no auto advance, no bar, the tabs work on click.
* On mobile the app tiles sit in a 2 by 2 grid and the tab row slides so the active tab is in view.
* Use `role="tablist"`, `role="tab"` with `aria-selected`, and `role="tabpanel"`.

```tsx
const STEP_MS = 6000;
const [step, setStep] = useState(0);
const [paused, setPaused] = useState(false);
useEffect(() => {
  if (paused || reducedMotion || !inView) return;
  const id = setTimeout(() => setStep(s => (s + 1) % 3), STEP_MS);
  return () => clearTimeout(id);
}, [step, paused, inView]);
// bar: <motion.div key={step} initial={{ scaleX: 0 }} animate={{ scaleX: paused ? undefined : 1 }}
//        transition={{ duration: 6, ease: "linear" }} style={{ originX: 0 }} />
// picture: <AnimatePresence mode="wait"><motion.div key={step} initial={{ opacity: 0, y: 10, scale: 0.96 }}
//        animate={{ opacity: 1, y: 0, scale: 1 }} exit={{ opacity: 0, y: -10 }} transition={spring} /></AnimatePresence>
```

### Navigation
* Sticky nav: `position: sticky; top: 0`, background canvas at 82 percent with `backdrop-filter: blur(24px)`, 1 px hairline at the bottom. 76 px tall on desktop, 60 px on mobile.
* Desktop links scroll smoothly to their sections (What you can save, How it works, Your AI, Open source, Questions). Offset the scroll by the nav height (`scroll-margin-top: 76px`).
* Mobile: a 44 px menu button opens a sheet from the top with the five links (each 52 px tall) and both buttons full width. It closes on the close button, on a tap outside, on Escape, and after a link is chosen. Trap focus while it is open and return focus to the menu button.
* "Watch the film" scrolls to the player and starts the film.

### Questions
* Accordion. The first question is open, the others closed. A tap opens or closes one on the spring, the chevron turns 180 degrees.
* Each question is a `button` with `aria-expanded` and `aria-controls`. Open answers stay in the page for search.

## 5. Sources marquee

* Two copies of the site pills in one track. Move the track by half its width in 24 s, linear, then loop.
* Pause on hover and on focus inside. Edges fade into the canvas with a 200 px mask (56 px on mobile).
* Label above: "Save from any site you visit, like these". These are sources, never customers.

```css
.marquee-track { animation: marquee 24s linear infinite; }
.marquee:hover .marquee-track, .marquee:focus-within .marquee-track { animation-play-state: paused; }
@keyframes marquee { to { transform: translateX(-50%); } }
```

## 6. Video

### The film
* 40 s, 16:9, recorded at 2560 x 1440, shipped at 1920 x 1080 and 1280 x 720.
* Five chapters: 0:00 Hover a part, 0:08 Record its motion, 0:16 Saved with its parts, 0:24 Find it in your library, 0:32 Copy it for your AI. Use WebVTT chapters and captions.
* Lives in the hero. A muted 8 s preview (the first chapter) loops in the player while it is in view; it has a Pause control. The full film plays on click, muted with captions on; the person can turn sound on.
* Poster: the Select and save screen, as AVIF and JPG.

### Muted loops (motion card, How it works)
* 4 to 8 s, no audio track, 1280 x 800 at most, under 1.5 MB each.
* Play only while in view (IntersectionObserver), pause when out of view.
* Every loop has the Pause control (WCAG 2.2.2, moving content longer than 5 s).

```html
<video class="loop" muted playsinline loop preload="none" poster="motion-card.avif">
  <source src="motion-card.av1.webm" type="video/webm; codecs=av01.0.05M.08">
  <source src="motion-card.mp4" type="video/mp4">
</video>
```

### Encoding
```bash
ffmpeg -i film-master.mov -vf scale=1920:-2 -c:v libsvtav1 -crf 34 -preset 6 -c:a libopus -b:a 96k film-1080.av1.webm
ffmpeg -i film-master.mov -vf scale=1920:-2 -c:v libx264 -crf 23 -preset slow -movflags +faststart -c:a aac -b:a 128k film-1080.mp4
ffmpeg -i loop-master.mov -an -vf scale=1280:-2 -c:v libsvtav1 -crf 38 -preset 6 motion-card.av1.webm
ffmpeg -i loop-master.mov -an -vf scale=1280:-2 -c:v libx264 -crf 26 -movflags +faststart motion-card.mp4
```

## 7. Scroll reveals

```tsx
<motion.div initial={{ opacity: 0, y: 24 }} whileInView={{ opacity: 1, y: 0 }}
  viewport={{ once: true, amount: 0.2 }} transition={{ ...spring, delay: index * stagger }} />
```

| Section | What reveals |
| --- | --- |
| The problem | Header, then the four cards 60 ms apart, then the closing line |
| What you can save | Header, big cards, tiles 60 ms apart, posts card. Swatches in the colours shot fill one by one (40 ms) |
| How it works | Header, extension shot lifts 96 to 100 percent while scrolling into view, steps 60 ms apart |
| Your AI | Header, then the tabs, then the stage. The flow timer starts once the stage is 40 percent in view (section 4) |
| Private by design | Text, then folders slide in 40 ms apart, the sync dot pulses once |
| Open source | Card rises on the spring, checks tick 60 ms apart |
| Get started | App icon settles with a soft bounce (spring 300, 20) |

## 8. Hover and press

| Element | Hover | Press |
| --- | --- | --- |
| Cards and tiles | background card to elevated, border to line strong, lift 4 px, soft shadow | none |
| Primary button | 86 percent opacity | scale 0.97 |
| Secondary button | background to line strong | scale 0.97 |
| Chapters | border to text secondary | jump the film to the chapter |
| Nav | after the hero: blur 20 and canvas at 72 percent, hairline at the bottom | none |

All hover changes use the spring. Focus rings: 2 px white with a 2 px canvas gap, always visible on keyboard focus.

## 9. Reduced motion and access

* `prefers-reduced-motion: reduce`: no marquee (static row), no loops (posters only), no lifts, no blur. Everything fades in over 150 ms. The hero word stays on "animation".
* Videos: captions, keyboard controls, a visible Pause on every loop.
* Hit targets at least 44 x 44 px on mobile: menu button, Watch the film, Pause, the Your AI tabs and every question row. Main buttons are full width on mobile.
* No text under 12 px. Body text on the canvas uses text secondary or brighter.

## 10. Performance budget

* Largest contentful paint under 2.5 s on a mid range phone, layout shift under 0.1, interaction to next paint under 200 ms.
* The hero window is an AVIF image with width and height set. Videos load with `preload="none"` until the section is 600 px away.
* Total JavaScript for motion under 50 kB gzipped (Motion plus Lenis).

## 11. Build checklist

* [ ] Export Landing and Theme variables to CSS.
* [ ] System font stack: `font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif`. Do not self host SF Pro.
* [ ] Hero sentence with inline chips and the intro timeline, on a plain background.
* [ ] Film player in the hero with preview loop, chapters and captions, plus muted loops with Pause.
* [ ] Sources marquee with pause on hover.
* [ ] Your AI: three title only tabs, 6 s progress bars, one picture and one sentence per step, pause on hover.
* [ ] Scroll reveals and hover states from sections 7 and 8.
* [ ] Reduced motion pass and keyboard pass.
* [ ] Lighthouse and WebPageTest against the budget.
* [ ] Real screen recordings replace the Figma shots before launch.
