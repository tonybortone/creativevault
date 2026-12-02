/**
 * CreativeVault motion system.
 *
 * One family of springs, named by what moves, so weight matches size:
 * small things snap or pop, text glides on the brand spring, big surfaces move slower and never bounce.
 * Fades run on an ease out that ends with the travel, so things arrive instead of sliding in already visible.
 * Only transform and opacity animate; filter blur only on small elements (text, icons, chips).
 *
 * Every spring has a CSS twin in globals.css (`--spring-*`), a `linear()` curve sampled from the same physics,
 * with the settle time as its duration. `npm test` checks that the two stay identical.
 */

/** Spring physics for Motion. Settle times are to 0.1 percent. */
export const springs = {
  /** The brand spring (300 / 30). Text, pills, panels, most moves. Settles in 0.51 s, 0.4 percent overshoot. */
  smooth: { type: "spring", stiffness: 300, damping: 30, mass: 1 },
  /** Presses, small controls, follow ups. Settles in 0.38 s, no visible overshoot. */
  snappy: { type: "spring", stiffness: 500, damping: 40, mass: 1 },
  /** Small objects that land: stickers, icons, checks. 9 percent overshoot, settles in 0.55 s. */
  pop: { type: "spring", stiffness: 400, damping: 24, mass: 1 },
  /** Large surfaces: pictures, cards, the picker gliding across the app. No overshoot, settles in 0.71 s. */
  gentle: { type: "spring", stiffness: 150, damping: 24, mass: 1 },
  /** Following a pointer: a little weight and lag. Settles in 0.67 s, 0.7 percent overshoot. */
  float: { type: "spring", stiffness: 170, damping: 22, mass: 1 },
} as const;

export type SpringName = keyof typeof springs;

/**
 * The same springs as CSS `linear()` curves with their settle time in ms, for the Web Animations API.
 * Used for transform only moves that must work before the Motion features load, like the hero line.
 * Components read them through `springTiming`, which hands engines without `linear()` the stand ins below.
 */
export const cssSprings: Record<SpringName, { easing: string; duration: number }> = {
  smooth: {
    duration: 510,
    easing:
      "linear(0, 0.0358, 0.1196, 0.2272, 0.3422, 0.4544, 0.5577, 0.6488, 0.7268, 0.7917, 0.8446, 0.8855, 0.9186, 0.944, 0.963, 0.9769, 0.9868, 0.9937, 0.9983, 1.0012, 1.0029, 1.0037, 1.004, 1.0039, 1.0036, 1.0032, 1.0027, 1.0023, 1.0018, 1.0015, 1.0012, 1)",
  },
  snappy: {
    duration: 380,
    easing:
      "linear(0, 0.0596, 0.1835, 0.3281, 0.469, 0.594, 0.6985, 0.7821, 0.8466, 0.8949, 0.9302, 0.9552, 0.9725, 0.9841, 0.9916, 0.9963, 0.9991, 1.0006, 1.0013, 1.0016, 1.0015, 1.0014, 1.0011, 1)",
  },
  pop: {
    duration: 550,
    easing:
      "linear(0, 0.0518, 0.1715, 0.326, 0.495, 0.6504, 0.786, 0.8992, 0.9816, 1.0387, 1.0742, 1.0906, 1.0934, 1.0867, 1.0744, 1.0595, 1.0438, 1.0296, 1.0174, 1.0074, 1.0002, 0.9954, 0.9925, 0.9913, 0.9913, 0.9921, 0.9933, 0.9948, 0.9962, 0.9975, 0.9986, 0.9995, 1.0001, 1)",
  },
  gentle: {
    duration: 710,
    easing:
      "linear(0, 0.0196, 0.0658, 0.1284, 0.1998, 0.2748, 0.3497, 0.4219, 0.4899, 0.5528, 0.6101, 0.6617, 0.7079, 0.7487, 0.7846, 0.8159, 0.8432, 0.8668, 0.8872, 0.9047, 0.9196, 0.9324, 0.9432, 0.9524, 0.9602, 0.9668, 0.9723, 0.9769, 0.9809, 0.9841, 0.9868, 0.9891, 0.991, 0.9926, 0.9939, 0.995, 0.9959, 0.9966, 0.9972, 0.9977, 0.9982, 0.9985, 0.9988, 1)",
  },
  float: {
    duration: 670,
    easing:
      "linear(0, 0.0224, 0.0759, 0.1513, 0.2353, 0.3259, 0.4132, 0.499, 0.5763, 0.6484, 0.7105, 0.7664, 0.8131, 0.8538, 0.8869, 0.915, 0.9372, 0.9555, 0.9695, 0.9807, 0.989, 0.9953, 0.9997, 1.0029, 1.0049, 1.0061, 1.0067, 1.0068, 1.0067, 1.0063, 1.0058, 1.0052, 1.0045, 1.0039, 1.0034, 1.0028, 1.0024, 1.0019, 1.0016, 1.0012, 1)",
  },
};

/**
 * Cubic bezier stand ins for the same springs, over the same durations, for engines that cannot read `linear()`
 * (Safari before 17.2, Chrome before 113, Firefox before 112). There the Web Animations API throws on a `linear()`
 * easing. Each curve is fitted to its spring: within 3.2 percent of it (pop within 5.4), and it never overshoots
 * more than its spring does. `test/motion-fallback.test.mjs` checks both.
 */
export const springFallbacks: Record<SpringName, string> = {
  smooth: "cubic-bezier(0.35, 0.7, 0.05, 1.03)",
  snappy: "cubic-bezier(0.35, 0.7, 0.1, 1)",
  pop: "cubic-bezier(0.35, 1.18, 0, 1.1)",
  gentle: "cubic-bezier(0.3, 0.49, 0.06, 1)",
  float: "cubic-bezier(0.35, 0.69, 0.05, 1.05)",
};

/** True when the given `CSS` object (the page's; none on the server) parses `linear()` easing. Never throws. */
export function cssParsesLinear(css: { supports?: (property: string, value: string) => boolean } | undefined) {
  try {
    return typeof css?.supports === "function" && css.supports("transition-timing-function", "linear(0, 1)");
  } catch {
    return false;
  }
}

let linearEasing: boolean | undefined;

/**
 * Whether this browser reads `linear()` easing, decided once, on the first call in the browser. Nothing animates
 * on the server, so there it answers true and keeps no answer: the first call in the browser decides.
 */
export function supportsLinearEasing() {
  if (typeof window === "undefined") return true;
  linearEasing ??= cssParsesLinear(globalThis.CSS);
  return linearEasing;
}

/** Duration in ms and easing of a spring for the Web Animations API, on this engine. */
export function springTiming(name: SpringName, linear = supportsLinearEasing()) {
  const { duration, easing } = cssSprings[name];
  return { duration, easing: linear ? easing : springFallbacks[name] };
}

/**
 * `el.animate` that never throws into React or a callback. When an engine refuses a keyframe or an easing, the
 * element stays in its final, resting state (a FLIP move simply snaps into place). Returns null when nothing runs.
 */
export function animateSafely(el: Element, keyframes: Keyframe[], options: KeyframeAnimationOptions): Animation | null {
  if (typeof el.animate !== "function") return null;
  try {
    return el.animate(keyframes, options);
  } catch {
    return null;
  }
}

/** Cubic bezier easings for opacity and blur. Entrances ease out, exits ease in and are shorter. */
export const ease = {
  out: [0.22, 1, 0.36, 1],
  in: [0.4, 0, 1, 1],
  inOut: [0.65, 0, 0.35, 1],
} as const;

/** Durations in seconds for tweens (fades, blur). Moves use springs. */
export const duration = {
  /** Reduced motion fade. */
  instant: 0.12,
  /** Exits and presses: leaving is always quicker than arriving. */
  fast: 0.18,
  /** Fades that go with a spring move. */
  base: 0.32,
  /** Fades of big surfaces and text that unblurs. */
  slow: 0.56,
} as const;

/** Stagger steps in seconds, from the finest to the coarsest. */
export const staggers = {
  /** Letters of one word. */
  letter: 0.018,
  /** Words of a sentence. */
  word: 0.04,
  /** Items of a group: cards, rows, checks. */
  item: 0.06,
  /** Groups after each other: a header, then its content. */
  group: 0.12,
} as const;

/** Delay of the i-th sibling. Capped at 6 steps so long lists never feel slow. */
export function staggerDelay(i: number, step: number = staggers.item, max = 6) {
  return Math.min(i, max) * step;
}

/** Blur in pixels for text and small elements while they arrive or leave. Never on big surfaces. */
export const blur = { text: 8, small: 4 } as const;

/**
 * Scroll reveal presets by role. Text moves least and unblurs, cards rise further, media also tips back
 * a little in depth and settles on the gentle spring. All play once, when `amount` of the element is in view.
 */
export const reveals = {
  text: { y: 16, scale: 1, rotateX: 0, blur: blur.text, spring: springs.smooth, amount: 0.4 },
  card: { y: 28, scale: 0.98, rotateX: 0, blur: 0, spring: springs.smooth, amount: 0.2 },
  media: { y: 40, scale: 0.96, rotateX: 8, blur: 0, spring: springs.gentle, amount: 0.15 },
} as const;

export type RevealRole = keyof typeof reveals;

/** Reduced motion: nothing travels, scales, turns or blurs. Everything fades over 120 ms. */
export const reducedFade = { duration: duration.instant, ease: "linear" } as const;

/** True when the visitor asks for reduced motion. False on the server. */
export function prefersReducedMotion() {
  return typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}
