import type { SearchStep } from "@/lib/captured";
import type { Frame, Loop, TextTrack, Track } from "@/components/motion/use-loop";

/*
 * The two moving bento cards (specs/landing-bento.md 3.3, 3.4, 3.9). Each builder finds its card's parts by their
 * data-demo-part hooks and returns one Loop for use-loop.ts. The HTML of each card is drawn as its rest frame.
 * Transform and opacity only; the Reduced builders move opacity alone. Nothing overshoots.
 */

/** marked.dev's lighting curve. */
const LIGHT = "cubic-bezier(0.16, 1, 0.3, 1)";
const SOFT = "cubic-bezier(0.22, 1, 0.36, 1)";
const ACCELERATE = "cubic-bezier(0.4, 0, 1, 1)";
const IN_OUT = "cubic-bezier(0.65, 0, 0.35, 1)";

const parts = (root: Element, name: string) => Array.from(root.querySelectorAll(`[data-demo-part="${name}"]`));
const partsWith = (root: Element, name: string, attr: string, value: string) =>
  parts(root, name).filter((el) => el.getAttribute(attr) === value);

/** One frame per change: an instant switch at `ms` from the opacity before to the opacity after. */
function switches(el: Element, changes: Array<[ms: number, opacity: number]>): Track {
  const frames: Frame[] = [[0, { opacity: changes[0]?.[1] ?? 0 }]];
  let current = changes[0]?.[1] ?? 0;
  for (const [ms, opacity] of changes.slice(1)) {
    if (opacity === current) continue;
    frames.push([ms, { opacity: current }], [ms, { opacity }]);
    current = opacity;
  }
  return { el, frames };
}

/** Opacity per state of a loop that shows `values.length` states, one per `step` ms, cross fading over `fade` ms. */
function crossfade(el: Element, values: number[], step: number, fade: number): Track {
  const n = values.length;
  const frames: Frame[] = [];
  values.forEach((to, k) => {
    frames.push([k * step, { opacity: values[(k + n - 1) % n], easing: "linear" }], [k * step + fade, { opacity: to }]);
  });
  return { el, frames };
}

/* Card A: Find it by colour, font or words. Three steps of 3600 ms; the rest frame is step 1, lit, at 2000 ms. */
const SEARCH_STEP = 3600;
const typedBy = (query: string) => 200 + 55 * query.length;

/** The field's icon over the whole loop: null is the magnifier, otherwise the colour dot's hex. */
function iconChanges(steps: SearchStep[]): Array<[number, string | null]> {
  return steps.flatMap((step, s): Array<[number, string | null]> => {
    const at = s * SEARCH_STEP;
    return [[at, null], ...step.icon.map(([ms, hex]): [number, string | null] => [at + ms, hex]), [at + 3300, null]];
  });
}

export function searchLoop(root: Element, steps: SearchStep[]): Loop | null {
  if (!steps.length || !parts(root, "query").length) return null;
  const tracks: Track[] = [];

  for (const el of parts(root, "placeholder")) {
    tracks.push({
      el,
      frames: steps.flatMap((_, s): Frame[] => {
        const at = s * SEARCH_STEP;
        return [
          [at + 200, { opacity: 1, easing: "linear" }],
          [at + 320, { opacity: 0 }],
          [at + 3400, { opacity: 0, easing: "linear" }],
          [at + 3520, { opacity: 1 }],
        ];
      }),
    });
  }
  for (const el of parts(root, "query-full")) tracks.push({ el, frames: [[0, { opacity: 0 }]] });
  for (const el of parts(root, "query-select")) {
    tracks.push({
      el,
      frames: steps.flatMap((_, s): Frame[] => {
        const at = s * SEARCH_STEP;
        return [
          [at + 3100, { opacity: 0, easing: "linear" }],
          [at + 3220, { opacity: 1 }],
          [at + 3300, { opacity: 1 }],
          [at + 3300, { opacity: 0 }],
        ];
      }),
    });
  }

  const icons = iconChanges(steps);
  for (const el of parts(root, "icon")) {
    const hex = el.getAttribute("data-hex") || null;
    tracks.push(switches(el, icons.map(([ms, value]): [number, number] => [ms, value === hex ? 1 : 0])));
  }

  // Thumbnails: the lit ones sharpen and grow 4 percent on marked's curve, then dim back before the next step.
  for (const thumb of parts(root, "thumb")) {
    const id = thumb.getAttribute("data-id") ?? "";
    const sharp = thumb.querySelector('[data-demo-part="sharp"]');
    const tiny = thumb.querySelector('[data-demo-part="tiny"]');
    const scale: Frame[] = [[0, { transform: "none" }]];
    const sharpFrames: Frame[] = [[0, { opacity: 0 }]];
    const tinyFrames: Frame[] = [[0, { opacity: 0.45 }]];
    steps.forEach((step, s) => {
      if (!step.lit.includes(id)) return;
      const at = s * SEARCH_STEP;
      const lit = at + typedBy(step.query) + 80;
      scale.push([lit, { transform: "none", easing: LIGHT }], [lit + 900, { transform: "scale(1.04)" }], [at + 2900, { transform: "scale(1.04)", easing: IN_OUT }], [at + 3400, { transform: "none" }]);
      sharpFrames.push([lit, { opacity: 0, easing: LIGHT }], [lit + 900, { opacity: 1 }], [at + 2900, { opacity: 1, easing: IN_OUT }], [at + 3400, { opacity: 0 }]);
      tinyFrames.push([lit, { opacity: 0.45, easing: LIGHT }], [lit + 900, { opacity: 0 }], [at + 2900, { opacity: 0, easing: IN_OUT }], [at + 3400, { opacity: 0.45 }]);
    });
    tracks.push({ el: thumb, frames: scale }, { el: sharp, frames: sharpFrames }, { el: tiny, frames: tinyFrames });
  }

  // Reason chips: one per lit thumbnail and step, rising in once the thumbnail lights.
  steps.forEach((step, s) => {
    const at = s * SEARCH_STEP;
    const T = typedBy(step.query);
    for (const el of partsWith(root, "chip", "data-step", String(s))) {
      tracks.push({
        el,
        frames: [
          [0, { opacity: 0, transform: "translateY(4px)" }],
          [at + T + 380, { opacity: 0, transform: "translateY(4px)", easing: SOFT }],
          [at + T + 680, { opacity: 1, transform: "none" }],
          [at + 2900, { opacity: 1, transform: "none", easing: ACCELERATE }],
          [at + 3100, { opacity: 0, transform: "none" }],
        ],
      });
    }
  });

  // The query types itself, one character every 55 ms, and is cleared at 3300 ms.
  const text: TextTrack[] = parts(root, "query").map(
    (el): TextTrack => ({
      el,
      steps: [
        [0, ""] as [number, string],
        ...steps.flatMap((step, s): Array<[number, string]> => {
          const at = s * SEARCH_STEP;
          const typed = Array.from(step.query, (_, k): [number, string] => [at + 200 + 55 * (k + 1), step.query.slice(0, k + 1)]);
          return [...typed, [at + 3300, ""]];
        }),
      ],
    }),
  );

  return { length: 10800, rest: 2000, tracks, text };
}

/** Reduced motion: three whole states, each with its query, icon, lit thumbnails and chips, cross fading over 200 ms. */
export function searchLoopReduced(root: Element, steps: SearchStep[]): Loop | null {
  if (!steps.length || !parts(root, "query").length) return null;
  const tracks: Track[] = [];
  const hidden = (el: Element): Track => ({ el, frames: [[0, { opacity: 0 }]] });
  for (const name of ["placeholder", "query", "query-select"]) parts(root, name).forEach((el) => tracks.push(hidden(el)));

  for (const el of parts(root, "query-full")) {
    const s = Number(el.getAttribute("data-step"));
    tracks.push(crossfade(el, steps.map((_, k) => (k === s ? 1 : 0)), SEARCH_STEP, 200));
  }
  for (const el of parts(root, "icon")) {
    const hex = el.getAttribute("data-hex") || null;
    tracks.push(crossfade(el, steps.map((step) => ((step.icon.at(-1)?.[1] ?? null) === hex ? 1 : 0)), SEARCH_STEP, 200));
  }
  for (const thumb of parts(root, "thumb")) {
    const id = thumb.getAttribute("data-id") ?? "";
    const sharp = thumb.querySelector('[data-demo-part="sharp"]');
    const tiny = thumb.querySelector('[data-demo-part="tiny"]');
    if (sharp) tracks.push(crossfade(sharp, steps.map((step) => (step.lit.includes(id) ? 1 : 0)), SEARCH_STEP, 200));
    if (tiny) tracks.push(crossfade(tiny, steps.map((step) => (step.lit.includes(id) ? 0 : 0.45)), SEARCH_STEP, 200));
  }
  for (const el of parts(root, "chip")) {
    const s = Number(el.getAttribute("data-step"));
    tracks.push(crossfade(el, steps.map((_, k) => (k === s ? 1 : 0)), SEARCH_STEP, 200));
  }

  return { length: 10800, rest: 2000, tracks };
}

/*
 * Card B: Save from any page. Five receipts take turns: each step a new one lands in front and the stack shifts
 * back, then everything holds for 2 s. Every position has a translateZ, so the front receipt paints on top whatever
 * the DOM order, in the stack's preserve-3d context. The rest frame is save 1 in front, at 1600 ms.
 */
const ARRIVAL_STEP = 2600;

/** The stack positions, value for value from the spec: transform, the receipt's opacity, its content's opacity. */
export const POSITIONS = {
  entering: { transform: "translate3d(0, -20px, 10px) scale(0.98)", opacity: 0, content: 1 },
  front: { transform: "translate3d(0, 0, 0) scale(1)", opacity: 1, content: 1 },
  second: { transform: "translate3d(0, 12px, -10px) scale(0.95)", opacity: 0.55, content: 0 },
  third: { transform: "translate3d(0, 24px, -20px) scale(0.9)", opacity: 0.25, content: 0 },
  out: { transform: "translate3d(0, 30px, -30px) scale(0.88)", opacity: 0, content: 0 },
} as const;
type Position = keyof typeof POSITIONS;

/** Each phase of a receipt's life: where it moves from and to, and when within its step. */
const PHASES: Array<{ from: Position; to: Position; start: number; end: number }> = [
  { from: "entering", to: "front", start: 0, end: 520 },
  { from: "front", to: "second", start: 0, end: 520 },
  { from: "second", to: "third", start: 40, end: 560 },
  { from: "third", to: "out", start: 80, end: 600 },
  { from: "out", to: "out", start: 0, end: 0 },
];

/** Where receipt `i` of `n` is, phase by phase, over one loop. */
function phasesOf(i: number, n: number) {
  return Array.from({ length: n }, (_, step) => ({ step, phase: PHASES[(step - i + n) % n] ?? PHASES[4] }));
}

/** The stack shows exactly five saves (13000 ms, five steps). */
const RECEIPTS = 5;

export function arrivalsLoop(root: Element): Loop | null {
  const receipts = parts(root, "receipt");
  if (receipts.length !== RECEIPTS) return null;
  const count = RECEIPTS;
  const tracks: Track[] = [];
  for (const el of parts(root, "reduced-layer")) tracks.push({ el, frames: [[0, { opacity: 0 }]] });

  receipts.forEach((el, i) => {
    const moves: Frame[] = [];
    const content: Frame[] = [];
    for (const { step, phase } of phasesOf(i, count)) {
      const at = step * ARRIVAL_STEP;
      const from = POSITIONS[phase.from];
      const to = POSITIONS[phase.to];
      moves.push(
        [at + phase.start, { transform: from.transform, opacity: from.opacity, easing: SOFT }],
        [at + phase.end, { transform: to.transform, opacity: to.opacity }],
      );
      content.push([at + phase.start, { opacity: from.content, easing: SOFT }], [at + phase.end, { opacity: to.content }]);
    }
    tracks.push({ el, frames: moves });
    const inside = el.querySelector('[data-demo-part="receipt-content"]');
    if (inside) tracks.push({ el: inside, frames: content });
  });

  return { length: 13000, rest: 1600, tracks };
}

/** Reduced motion: still shells behind, and the five receipts' contents cross fading in front every 2600 ms. */
export function arrivalsLoopReduced(root: Element): Loop | null {
  const layers = parts(root, "reduced-content");
  if (layers.length !== RECEIPTS) return null;
  const count = RECEIPTS;
  const tracks: Track[] = [];
  for (const el of parts(root, "receipt")) tracks.push({ el, frames: [[0, { opacity: 0 }]] });
  for (const el of parts(root, "reduced-layer")) tracks.push({ el, frames: [[0, { opacity: 1 }]] });
  layers.forEach((el, i) => tracks.push(crossfade(el, Array.from({ length: count }, (_, k) => (k === i ? 1 : 0)), ARRIVAL_STEP, 200)));
  return { length: 13000, rest: 1600, tracks };
}
