import { cssSprings } from "@/lib/motion";
import type { Frame, Loop, Track } from "./use-loop";

/*
 * The looping demos of the What you can save boxes (components/sections/save-previews.tsx), one idea per box.
 * Each builder finds the box's parts by their data-demo-part hook and returns one Loop (see use-loop.ts).
 * Calm on purpose: one or two things move at a time, soft easing with no overshoot, a rest on the final frame,
 * then a soft reset. The HTML is drawn as the final frame. Transform and opacity only.
 */

/** Arrivals: a soft ease out. */
const SOFT = "cubic-bezier(0.22, 1, 0.36, 1)";
/** Glides across the box: the gentle spring, which never overshoots. */
const GLIDE = cssSprings.gentle.easing;
/** Leaving and gliding back: ease in and out. */
const BACK = "cubic-bezier(0.65, 0, 0.35, 1)";

const part = (root: Element, name: string) => root.querySelector(`[data-demo-part="${name}"]`);
const parts = (root: Element, name: string) => Array.from(root.querySelectorAll(`[data-demo-part="${name}"]`));

/**
 * Hidden, then shown from `at` (fading in from `from`), then hidden again from `until` (fading out to `to`).
 * Ends hidden, as it began, so the loop has no seam.
 */
function appear(
  el: Element | null,
  at: number,
  until: number,
  { from = "none", to = "none", inFor = 400, outFor = 400, opacity = 1 }: { from?: string; to?: string; inFor?: number; outFor?: number; opacity?: number } = {},
): Track {
  return {
    el,
    frames: [
      [0, { opacity: 0, transform: from }],
      [at, { opacity: 0, transform: from, easing: SOFT }],
      [at + inFor, { opacity, transform: "none" }],
      [until, { opacity, transform: "none", easing: BACK }],
      [until + outFor, { opacity: 0, transform: to }],
    ],
  };
}

/** Opacity only: shown, hidden, shown again, as `[ms, opacity]` steps. Equal times make an instant switch. */
function fades(el: Element | null, steps: Array<[number, number]>): Track {
  return { el, frames: steps.map(([ms, opacity], i) => [ms, { opacity, easing: steps[i + 1]?.[1] > opacity ? SOFT : BACK }] as Frame) };
}

/** A small press at `at`: down to 95 percent and back. */
function press(at: number): Frame[] {
  return [
    [at, { transform: "none", easing: SOFT }],
    [at + 80, { transform: "scale(0.95)", easing: SOFT }],
    [at + 260, { transform: "none" }],
  ];
}

/*
 * Motion. The idea: CreativeVault reads an animation's timing. The take plays at its real timing (120 ms delay,
 * 600 ms, cubic-bezier(0.16, 1, 0.3, 1)) while the playhead sweeps the 720 ms timeline, ghosts mark where the
 * object was, and Reading timing turns into Saved.
 */

/** The path M 12 72 C 40 72, 56 24, 86 24 sampled at 17 even steps, relative to the end point, in percent of the canvas. */
const MOTION_PATH_STEPS = [
  [-74, 48], [-68.88, 47.46], [-64.01, 45.94], [-59.34, 43.57], [-54.84, 40.5], [-50.47, 36.87], [-46.19, 32.81],
  [-41.96, 28.48], [-37.75, 24], [-33.51, 19.52], [-29.21, 15.19], [-24.82, 11.13], [-20.28, 7.5], [-15.57, 4.43],
  [-10.64, 2.06], [-5.47, 0.54], [0, 0],
];
/** When the object reaches each ghost, as a fraction of the 600 ms move. */
const GHOST_TIMES = [0, 0.132, 0.306];

/** Time fraction at which cubic-bezier(x1, y1, x2, y2) reaches progress `y`, so path points can be eased. */
function bezierTimeFor(y: number, x1: number, y1: number, x2: number, y2: number) {
  const at = (s: number, a: number, b: number) => 3 * a * s * (1 - s) ** 2 + 3 * b * s * s * (1 - s) + s ** 3;
  let lo = 0;
  let hi = 1;
  for (let i = 0; i < 30; i++) {
    const mid = (lo + hi) / 2;
    if (at(mid, y1, y2) < y) lo = mid;
    else hi = mid;
  }
  return at((lo + hi) / 2, x1, x2);
}

export function motionLoop(root: Element): Loop {
  const TAKE = 900;
  const MOVE_AT = TAKE + 120;
  const MOVE = 600;
  const REST = 2300;
  const RESET = 4300;
  const BACK_AT = 4800;
  const start = `translate(${MOTION_PATH_STEPS[0][0]}%, ${MOTION_PATH_STEPS[0][1]}%)`;
  const path: Frame[] = MOTION_PATH_STEPS.map(([x, y], i, all) => [
    MOVE_AT + MOVE * bezierTimeFor(i / (all.length - 1), 0.16, 1, 0.3, 1),
    { transform: `translate(${x}%, ${y}%)` },
  ]);
  const ghosts = parts(root, "ghost");
  return {
    length: 5200,
    rest: REST,
    reset: RESET,
    tracks: [
      { el: part(root, "track"), frames: [[0, { transform: start }], ...path, [BACK_AT, { transform: "none" }], [BACK_AT, { transform: start }]] },
      { el: part(root, "object"), frames: [[0, { opacity: 1 }], [RESET, { opacity: 1, easing: BACK }], [RESET + 400, { opacity: 0 }], [BACK_AT, { opacity: 0, easing: SOFT }], [5200, { opacity: 1 }]] },
      ...ghosts.map((g, i) =>
        appear(g, MOVE_AT + GHOST_TIMES[i] * MOVE, RESET, { inFor: 250, opacity: Number((g as HTMLElement).style.opacity) || 1 }),
      ),
      {
        el: part(root, "playhead"),
        frames: [
          [0, { transform: "translateX(-100%)", opacity: 1 }],
          [TAKE, { transform: "translateX(-100%)", opacity: 1, easing: "linear" }],
          [TAKE + 720, { transform: "none", opacity: 1 }],
          [RESET, { transform: "none", opacity: 1, easing: BACK }],
          [RESET + 400, { transform: "none", opacity: 0 }],
          [BACK_AT, { transform: "translateX(-100%)", opacity: 0, easing: SOFT }],
          [5200, { transform: "translateX(-100%)", opacity: 1 }],
        ],
      },
      appear(part(root, "recording"), 300, 1900, { from: "translateY(4px)", outFor: 300 }),
      appear(part(root, "saved"), 1900, RESET, { inFor: 300 }),
    ],
  };
}

/* Colours. The idea: the palette comes out of the page and becomes code. The swatches fill left to right, then the lines write themselves. */
export function colourLoop(root: Element): Loop {
  const RESET = 4300;
  return {
    length: 5000,
    rest: 2100,
    reset: RESET,
    tracks: [
      ...parts(root, "swatch").map((el, i) => ({
        el,
        frames: [
          [0, { opacity: 0, transform: "scaleY(0.2)" }],
          [300 + i * 90, { opacity: 0, transform: "scaleY(0.2)", easing: GLIDE }],
          [300 + i * 90 + 560, { opacity: 1, transform: "none" }],
          [RESET, { opacity: 1, transform: "none", easing: BACK }],
          [RESET + 400, { opacity: 0, transform: "scaleY(0.2)" }],
        ] as Frame[],
      })),
      appear(part(root, "count"), 900, RESET),
      ...parts(root, "line").map((el, i) => appear(el, 1300 + i * 110, RESET, { from: "translateX(-6px)", inFor: 380, outFor: 350 })),
    ],
  };
}

/*
 * Section. The idea: point at a part of a page and save it. The pointer glides to the hero, it lights up, a click
 * outlines it with its label, Save section rises, and the pointer clicks it: Saved.
 * The pointer rides a layer the size of the hero block, so its moves are in percent of that block at any width.
 */
export function sectionLoop(root: Element): Loop {
  const RESET = 5000;
  const NAV = "translate(8%, -107%)";
  const HERO = "translate(-50%, -42%)";
  return {
    length: 6000,
    rest: 3500,
    reset: RESET,
    tracks: [
      {
        el: part(root, "cursor-track"),
        frames: [
          [0, { transform: NAV }],
          [300, { transform: NAV, easing: GLIDE }],
          [1100, { transform: HERO }],
          [2400, { transform: HERO, easing: GLIDE }],
          [3000, { transform: "none" }],
          [RESET, { transform: "none", easing: BACK }],
          [5700, { transform: NAV }],
        ],
      },
      { el: part(root, "cursor"), frames: [[0, { transform: "none" }], ...press(1400), ...press(3050)] },
      appear(part(root, "hover"), 1000, RESET, { inFor: 300 }),
      appear(part(root, "selection"), 1400, RESET, { from: "scale(1.02)", inFor: 350 }),
      appear(part(root, "label"), 1500, RESET + 400, { from: "translateY(3px)", inFor: 300, outFor: 1 }),
      {
        el: part(root, "button"),
        frames: [
          [0, { opacity: 0, transform: "translateY(6px)" }],
          [2000, { opacity: 0, transform: "translateY(6px)", easing: SOFT }],
          [2350, { opacity: 1, transform: "none" }],
          ...press(3050).map(([ms, k]) => [ms, { ...k, opacity: 1 }] as Frame),
          [RESET, { opacity: 1, transform: "none", easing: BACK }],
          [RESET + 400, { opacity: 0, transform: "none" }],
        ],
      },
      fades(part(root, "save-label"), [[0, 1], [3150, 1], [3400, 0], [RESET + 400, 0], [RESET + 400, 1]]),
      fades(part(root, "saved-label"), [[0, 0], [3150, 0], [3400, 1], [RESET + 400, 1], [RESET + 400, 0]]),
    ],
  };
}

/*
 * Font. The idea: every weight the page loads comes with the font. The selection steps from Regular to Medium to
 * Semibold, the specimen changes weight with it, and it rests on Semibold, the weight the page uses.
 */
export function fontLoop(root: Element): Loop {
  const RESET = 4600;
  const ROW = 32; // row height (28) and gap (4)
  return {
    length: 5600,
    rest: 2700,
    reset: RESET,
    tracks: [
      {
        el: part(root, "highlight"),
        frames: [
          [0, { transform: `translateY(${-2 * ROW}px)` }],
          [900, { transform: `translateY(${-2 * ROW}px)`, easing: GLIDE }],
          [1500, { transform: `translateY(${-ROW}px)` }],
          [2000, { transform: `translateY(${-ROW}px)`, easing: GLIDE }],
          [2600, { transform: "none" }],
          [RESET, { transform: "none", easing: BACK }],
          [5300, { transform: `translateY(${-2 * ROW}px)` }],
        ],
      },
      fades(part(root, "glyph-400"), [[0, 1], [1000, 1], [1350, 0], [4700, 0], [5100, 1]]),
      fades(part(root, "glyph-500"), [[0, 0], [1000, 0], [1350, 1], [2100, 1], [2450, 0]]),
      fades(part(root, "glyph"), [[0, 0], [2100, 0], [2450, 1], [4700, 1], [5100, 0]]),
      // Each row's selected (indigo) copy fades in as the selection reaches it, and its plain copy fades out.
      ...Object.entries(SELECTED).flatMap(([weight, steps]) => [
        fades(part(root, `on-${weight}`), steps),
        fades(part(root, `off-${weight}`), steps.map(([ms, opacity]) => [ms, 1 - opacity] as [number, number])),
      ]),
    ],
  };
}

/** When each row of the font box shows as selected, as [ms, opacity] steps of its indigo copy. */
const SELECTED: Record<number, Array<[number, number]>> = {
  400: [[0, 1], [900, 1], [1200, 0], [4900, 0], [5200, 1]],
  500: [[0, 0], [1150, 0], [1450, 1], [2000, 1], [2300, 0]],
  600: [[0, 0], [2250, 0], [2550, 1], [4600, 1], [4900, 0]],
};

/* Icon. The idea: pick an icon and take it as an SVG file. One icon gets picked, its file rises, Copy SVG turns into Copied. */
export function iconLoop(root: Element): Loop {
  const RESET = 4500;
  return {
    length: 5400,
    rest: 2600,
    reset: RESET,
    tracks: [
      appear(part(root, "picked"), 500, RESET, { from: "scale(1.06)" }),
      appear(part(root, "file"), 1200, RESET, { from: "translateY(10px)", to: "translateY(4px)", inFor: 450 }),
      { el: part(root, "copy"), frames: [[0, { transform: "none" }], ...press(2200)] },
      fades(part(root, "copy-label"), [[0, 1], [2300, 1], [2500, 0], [RESET + 400, 0], [RESET + 400, 1]]),
      fades(part(root, "copied-label"), [[0, 0], [2300, 0], [2550, 1], [RESET + 400, 1], [RESET + 400, 0]]),
    ],
  };
}

/* Link. The idea: one click keeps the page you are on. Save link is pressed, the older links slide down to make room, and the new one lands on top: Saved. */
export function linkLoop(root: Element): Loop {
  const RESET = 4600;
  const fresh = part(root, "new-row") as HTMLElement | null;
  const shift = fresh ? fresh.offsetHeight + 4 : 46;
  const up = `translateY(${-shift}px)`;
  return {
    length: 5600,
    rest: 2100,
    reset: RESET,
    tracks: [
      { el: part(root, "button"), frames: [[0, { transform: "none" }], ...press(700)] },
      ...parts(root, "old-row").map((el) => ({
        el,
        frames: [
          [0, { transform: up }],
          [950, { transform: up, easing: GLIDE }],
          [1600, { transform: "none" }],
          [4950, { transform: "none", easing: BACK }],
          [5500, { transform: up }],
        ] as Frame[],
      })),
      appear(fresh, 1000, RESET, { from: "translateY(-6px)", inFor: 500, outFor: 350 }),
      appear(part(root, "saved"), 1700, RESET + 350, { from: "translateX(-4px)", inFor: 300, outFor: 1 }),
    ],
  };
}

/* Post. The idea: posts and videos land in your library as ideas, each with its link. The post lands, then the video. */
export function postLoop(root: Element): Loop {
  const RESET = 4800;
  const card = { from: "translateY(14px)", to: "translateY(-6px)", inFor: 700, outFor: 450 };
  return {
    length: 5600,
    rest: 3000,
    reset: RESET,
    tracks: [
      appear(part(root, "post"), 400, RESET, card),
      appear(part(root, "post-link"), 1300, RESET + 450, { from: "translateX(-4px)", inFor: 350, outFor: 1 }),
      ...parts(root, "video").map((el) => appear(el, 1800, RESET, card)),
      ...parts(root, "play").map((el) => appear(el, 2600, RESET + 450, { from: "scale(0.9)", inFor: 300, outFor: 1 })),
    ],
  };
}
