import { cssSprings } from "@/lib/motion";
import { each, type DemoStep } from "./use-demo";

/*
 * Micro demos for the What you can save previews (components/sections/save-previews.tsx).
 * Each builder finds the preview's parts by their data-demo-part hook and returns the moves, in ms from the start.
 * The parts rest in their final design in the HTML; these moves bring them in. Transform and opacity only.
 * Played by useDemo: once on view, and rewound and played again on hover.
 */

const S = cssSprings;
const part = (root: Element, name: string) => root.querySelector(`[data-demo-part="${name}"]`);
const parts = (root: Element, name: string) => root.querySelectorAll(`[data-demo-part="${name}"]`);
const FADE_IN = "cubic-bezier(0.22, 1, 0.36, 1)";

/** Fade in while rising `y` px and growing from `scale`, on a spring. */
function arrive(el: Element | null, at: number, { y = 8, x = 0, scale = 1, easing = S.smooth.easing, duration }: { y?: number; x?: number; scale?: number; easing?: string; duration?: number } = {}): DemoStep {
  return {
    el,
    at,
    easing,
    duration,
    keyframes: [
      { opacity: 0, transform: `translate(${x}px, ${y}px) scale(${scale})` },
      { opacity: 1, transform: "none" },
    ],
  };
}

/** A small press: shrinks a little and springs back. */
function press(el: Element | null, at: number): DemoStep {
  return { el, at, easing: S.pop.easing, keyframes: [{ transform: "scale(0.92)" }, { transform: "none" }] };
}

/*
 * Motion: reading the timing. The object replays the saved animation exactly as the inspector shows it
 * (120 ms delay, 600 ms, cubic-bezier(0.16, 1, 0.3, 1)) along the dashed path. Each ghost appears as the object
 * passes it, the playhead sweeps the 720 ms timeline in real time, and the status turns from Reading timing to Saved.
 */
/** The path M 12 72 C 40 72, 56 24, 86 24 sampled at 17 even steps, relative to the end point, in percent of the canvas. */
const MOTION_PATH_STEPS = [
  [-74, 48], [-68.88, 47.46], [-64.01, 45.94], [-59.34, 43.57], [-54.84, 40.5], [-50.47, 36.87], [-46.19, 32.81],
  [-41.96, 28.48], [-37.75, 24], [-33.51, 19.52], [-29.21, 15.19], [-24.82, 11.13], [-20.28, 7.5], [-15.57, 4.43],
  [-10.64, 2.06], [-5.47, 0.54], [0, 0],
];
/** When the object reaches each ghost, as a fraction of the 600 ms move (solved from the easing). */
const GHOST_TIMES = [0, 0.132, 0.306];
const DELAY = 120;
const MOVE = 600;
const TIMELINE = 720;

export function motionDemo(root: Element): DemoStep[] {
  const recording = part(root, "recording");
  const saved = part(root, "saved");
  return [
    { el: part(root, "path"), at: 0, duration: 400, easing: FADE_IN, keyframes: [{ opacity: 0 }, { opacity: 1 }] },
    {
      el: part(root, "track"),
      at: DELAY,
      duration: MOVE,
      easing: "cubic-bezier(0.16, 1, 0.3, 1)",
      keyframes: MOTION_PATH_STEPS.map(([x, y]) => ({ transform: `translate(${x}%, ${y}%)` })),
    },
    { el: part(root, "object"), at: 0, duration: 160, easing: FADE_IN, keyframes: [{ opacity: 0 }, { opacity: 1 }] },
    ...each(parts(root, "ghost"), (g, i) => ({
      el: g,
      at: DELAY + (GHOST_TIMES[i] ?? 1) * MOVE,
      easing: S.pop.easing,
      keyframes: [
        { opacity: 0, transform: "scale(0.6)" },
        { opacity: (g as HTMLElement).style.opacity || 1, transform: "none" },
      ],
    })),
    {
      el: part(root, "playhead"),
      at: 0,
      duration: TIMELINE,
      easing: "linear",
      keyframes: [{ transform: "translateX(-100%)" }, { transform: "none" }],
    },
    // Recording shows for the length of the take, then Saved replaces it.
    {
      el: recording,
      at: 0,
      duration: TIMELINE + 260,
      easing: "linear",
      keyframes: [
        { opacity: 0, transform: "translateY(4px)" },
        { opacity: 1, transform: "none", offset: 0.15 },
        { opacity: 1, transform: "none", offset: 0.82 },
        { opacity: 0, transform: "translateY(-4px)" },
      ],
    },
    arrive(saved, TIMELINE + 160, { y: 4, scale: 0.96, easing: S.pop.easing }),
  ];
}

/* Colour: the swatches fill in one by one, then the CSS lines write themselves under them. */
export function colourDemo(root: Element): DemoStep[] {
  return [
    ...each(parts(root, "swatch"), (el, i) => ({
      el,
      at: 60 + i * 50,
      easing: S.pop.easing,
      keyframes: [
        { opacity: 0, transform: "scaleY(0.2)" },
        { opacity: 1, transform: "none" },
      ],
    })),
    ...each(parts(root, "line"), (el, i) => arrive(el, 380 + i * 60, { y: 0, x: -6 })),
    arrive(part(root, "count"), 420, { y: 0 }),
  ];
}

/*
 * Section: the helper at work. The pointer glides in, a part of the page lights up, the click locks the
 * selection (the corner handles snap in, the label slides out), and Save section pops up next to it.
 */
export function sectionDemo(root: Element): DemoStep[] {
  return [
    arrive(part(root, "cursor"), 0, { x: 70, y: 60, easing: S.gentle.easing }),
    { el: part(root, "hover"), at: 380, duration: 200, easing: FADE_IN, keyframes: [{ opacity: 0 }, { opacity: 1 }] },
    press(part(root, "cursor"), 640),
    arrive(part(root, "selection"), 660, { y: 0, scale: 1.03, easing: S.snappy.easing }),
    ...each(parts(root, "handle"), (el, i) => ({
      el,
      at: 700 + i * 30,
      easing: S.pop.easing,
      keyframes: [{ transform: "scale(0)" }, { transform: "none" }],
    })),
    arrive(part(root, "label"), 760, { y: 4 }),
    arrive(part(root, "save"), 880, { y: 8, scale: 0.8, easing: S.pop.easing }),
  ];
}

/*
 * Font: the specimen tries the weights. The highlight steps from Regular to Medium to Semibold while the
 * glyph changes weight with it (three stacked copies cross fade), and settles on the weight the page uses.
 */
export function fontDemo(root: Element): DemoStep[] {
  const highlight = part(root, "highlight") as HTMLElement | null;
  const step = highlight ? highlight.offsetHeight + 4 : 32;
  return [
    ...each(parts(root, "weight"), (el, i) => arrive(el, 40 + i * 50, { y: 0, x: -8 })),
    {
      el: highlight,
      at: 120,
      duration: 1100,
      easing: "linear",
      keyframes: [
        { opacity: 0, transform: `translateY(${-2 * step}px)`, offset: 0 },
        { opacity: 1, transform: `translateY(${-2 * step}px)`, offset: 0.12, easing: S.snappy.easing },
        { opacity: 1, transform: `translateY(${-2 * step}px)`, offset: 0.36, easing: S.snappy.easing },
        { opacity: 1, transform: `translateY(${-step}px)`, offset: 0.62, easing: S.snappy.easing },
        { opacity: 1, transform: `translateY(${-step}px)`, offset: 0.7, easing: S.snappy.easing },
        { opacity: 1, transform: "none", offset: 1 },
      ],
    },
    // Glyph copies: Regular, then Medium, then the real Semibold glyph.
    {
      el: part(root, "glyph-400"),
      at: 0,
      duration: 820,
      easing: "linear",
      keyframes: [{ opacity: 0 }, { opacity: 1, offset: 0.2 }, { opacity: 1, offset: 0.62 }, { opacity: 0, offset: 0.78 }, { opacity: 0 }],
    },
    {
      el: part(root, "glyph-500"),
      at: 0,
      duration: 1260,
      easing: "linear",
      keyframes: [{ opacity: 0 }, { opacity: 0, offset: 0.52 }, { opacity: 1, offset: 0.62 }, { opacity: 1, offset: 0.8 }, { opacity: 0, offset: 0.9 }, { opacity: 0 }],
    },
    {
      el: part(root, "glyph"),
      at: 0,
      duration: 1260,
      easing: "linear",
      keyframes: [{ opacity: 0 }, { opacity: 0, offset: 0.8 }, { opacity: 1, offset: 0.9 }, { opacity: 1 }],
    },
  ];
}

/* Icon: the set pops in tile by tile, the chosen icon gets picked, and its SVG file rises under the grid. */
export function iconDemo(root: Element): DemoStep[] {
  const tiles = Array.from(parts(root, "tile"));
  return [
    ...tiles.map((el, i) => ({
      el,
      at: 40 + i * 35,
      easing: S.pop.easing,
      keyframes: [
        { opacity: 0, transform: "scale(0.7)" },
        { opacity: 1, transform: "none" },
      ],
    })),
    {
      el: part(root, "picked"),
      at: 420,
      easing: S.pop.easing,
      keyframes: [
        { opacity: 0, transform: "scale(1.15)" },
        { opacity: 1, transform: "none" },
      ],
    },
    arrive(part(root, "file"), 560, { y: 12 }),
    press(part(root, "copy"), 860),
  ];
}

/*
 * Link: Save link is pressed, the new link drops in at the top of the list, and the older ones make room
 * by sliding down from where they were, so nothing jumps.
 */
export function linkDemo(root: Element): DemoStep[] {
  const fresh = part(root, "new-row") as HTMLElement | null;
  const shift = fresh ? fresh.offsetHeight + 4 : 52;
  return [
    arrive(part(root, "url"), 0, { y: 0, x: -6 }),
    press(part(root, "button"), 300),
    arrive(fresh, 420, { y: -10, scale: 0.97, easing: S.pop.easing }),
    ...each(parts(root, "old-row"), (el) => ({
      el,
      at: 380,
      easing: S.smooth.easing,
      keyframes: [{ transform: `translateY(${-shift}px)` }, { transform: "none" }],
    })),
    arrive(part(root, "saved"), 620, { y: 0, x: -4, easing: S.pop.easing }),
  ];
}

/* Post and video: both cards land like saves arriving, then the bookmark and the play button pop in. */
export function postDemo(root: Element): DemoStep[] {
  return [
    arrive(part(root, "post"), 0, { y: 18, scale: 0.97 }),
    arrive(part(root, "video"), 90, { y: 18, scale: 0.97 }),
    { el: part(root, "bookmark"), at: 460, easing: S.pop.easing, keyframes: [{ transform: "scale(0)" }, { transform: "none" }] },
    { el: part(root, "play"), at: 420, easing: S.pop.easing, keyframes: [{ opacity: 0, transform: "scale(0.5)" }, { opacity: 1, transform: "none" }] },
    { el: part(root, "wave"), at: 300, duration: 500, easing: FADE_IN, keyframes: [{ opacity: 0 }, { opacity: 1 }] },
  ];
}
