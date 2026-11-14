"use client";

import { useReducedMotion } from "motion/react";
import { useEffect, useRef, useSyncExternalStore } from "react";

/**
 * Calm looping demos for the What you can save boxes, on the Web Animations API (no library, compositor only).
 *
 * A loop is one timeline of a few seconds: a readable "before", the action, a rest on the final frame, and a
 * soft reset back to "before". Every moving part is a track of [ms, keyframe] pairs on that timeline, so all parts
 * stay in step forever. Transform and opacity only.
 *
 * Rules the engine keeps:
 * - A box plays only while it is mostly on screen (60 percent) and the tab is visible; boxes start 0.7 s apart.
 * - Hovering a box (or focus inside it) during its rest replays it, through the soft reset.
 * - One Pause control stops every loop on the page (WCAG 2.2.2) and shows each box's final frame.
 *   With reduced motion the loops start paused on that final frame; Play starts them.
 * - The HTML is drawn as the final frame, so without JavaScript the boxes read right.
 */

/** A keyframe at a time in the loop, in ms. Its `easing` shapes the way to the next frame. */
export type Frame = [ms: number, keyframe: Keyframe];
export type Track = { el: Element | null | undefined; frames: Frame[] };
export type Loop = {
  /** One loop in ms, about 4 to 6 s. */
  length: number;
  /** The action is over and the final frame rests from here: the still frame for Pause and reduced motion. */
  rest: number;
  /** The soft reset starts here. The tracks end where they began, so the loop has no seam. */
  reset: number;
  tracks: Track[];
};

/** Time between two boxes starting, so they never all move at once. */
const START_GAP = 700;
let nextStart = 0;
let waiting: Array<{ root: Element; start: () => void; timer?: ReturnType<typeof setTimeout> }> = [];
let flushing = false;

/**
 * Asks for a start. Boxes that ask in the same frame start in reading order (top, then left), START_GAP apart.
 * Returns a cancel function.
 */
function queueStart(root: Element, start: () => void) {
  const entry: (typeof waiting)[number] = { root, start };
  waiting.push(entry);
  if (!flushing) {
    flushing = true;
    requestAnimationFrame(() => {
      flushing = false;
      const batch = waiting.filter((w) => !w.timer);
      const pos = (w: (typeof batch)[number]) => w.root.getBoundingClientRect();
      // Same row when the tops are within 64 px (cards may still be rising into place).
      batch.sort((a, b) => {
        const dy = pos(a).top - pos(b).top;
        return Math.abs(dy) > 64 ? dy : pos(a).left - pos(b).left;
      });
      for (const w of batch) {
        const now = performance.now();
        const at = Math.max(now, nextStart);
        nextStart = at + START_GAP;
        w.timer = setTimeout(() => {
          waiting = waiting.filter((x) => x !== w);
          w.start();
        }, at - now);
      }
    });
  }
  return () => {
    clearTimeout(entry.timer);
    waiting = waiting.filter((x) => x !== entry);
  };
}

/* The page wide Pause for the loops. null until the visitor chooses; then their choice wins over reduced motion. */
let chosen: boolean | null = null;
const listeners = new Set<() => void>();
const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => void listeners.delete(listener);
};

/** Paused state of the loops and its setter, for the Pause control and the boxes. */
export function useLoopsPaused(): [boolean, (paused: boolean) => void] {
  const reduce = useReducedMotion();
  const choice = useSyncExternalStore(subscribe, () => chosen, () => null);
  const set = (paused: boolean) => {
    chosen = paused;
    listeners.forEach((l) => l());
  };
  return [choice ?? Boolean(reduce), set];
}

function toKeyframes(frames: Frame[], length: number): Keyframe[] {
  const sorted = [...frames].sort((a, b) => a[0] - b[0]);
  if (sorted[0][0] > 0) sorted.unshift([0, { ...sorted[0][1], easing: undefined }]);
  if (sorted[sorted.length - 1][0] < length) sorted.push([length, { ...sorted[sorted.length - 1][1], easing: undefined }]);
  return sorted.map(([ms, keyframe]) => {
    const frame: Keyframe = { ...keyframe, offset: Math.min(1, Math.max(0, ms / length)) };
    if (!frame.easing) delete frame.easing;
    return frame;
  });
}

/**
 * Runs `build(root)` once after mount and loops it under the rules above.
 * `hover` is the ancestor that replays the loop on mouse hover or focus (the card).
 */
export function useLoop<T extends HTMLElement>(build: (root: T) => Loop | null, { hover = "article", amount = 0.6 } = {}) {
  const ref = useRef<T>(null);
  const builder = useRef(build);
  const [paused] = useLoopsPaused();
  const control = useRef<{ setPaused: (paused: boolean) => void } | null>(null);

  useEffect(() => {
    const root = ref.current;
    const loop = root && typeof root.animate === "function" ? builder.current(root) : null;
    if (!root || !loop) return;

    const anims = loop.tracks
      .filter((t): t is Track & { el: Element } => Boolean(t.el) && t.frames.length > 0)
      .map((t) => t.el.animate(toKeyframes(t.frames, loop.length), { duration: loop.length, iterations: Infinity, fill: "both" }));
    const seek = (ms: number) => anims.forEach((a) => (a.currentTime = ms));
    const time = () => Number(anims[0]?.currentTime ?? 0) % loop.length;
    anims.forEach((a) => a.pause());

    let visible = false;
    let stopped = false;
    let running = false;
    let cancelStart: (() => void) | undefined;

    // On screen already (a reload half way down): keep the final frame the HTML shows, and leave it softly on play.
    // Off screen: wait on "before", so the box starts from the beginning when it arrives.
    const r = root.getBoundingClientRect();
    let leaveFromRest = r.top < window.innerHeight && r.bottom > 0;
    seek(leaveFromRest ? loop.rest : 0);

    const start = () => {
      if (leaveFromRest) seek(loop.reset);
      leaveFromRest = false;
      anims.forEach((a) => a.play());
      running = true;
    };
    const halt = () => {
      cancelStart?.();
      cancelStart = undefined;
      if (running) anims.forEach((a) => a.pause());
      running = false;
    };
    const update = () => {
      if (visible && !stopped && !document.hidden) {
        if (!running && !cancelStart) {
          cancelStart = queueStart(root, () => {
            cancelStart = undefined;
            start();
          });
        }
      } else {
        halt();
      }
    };

    const io = new IntersectionObserver(
      ([entry]) => {
        visible = entry.intersectionRatio >= amount - 0.01;
        update();
      },
      { threshold: [0, amount] },
    );
    io.observe(root);
    document.addEventListener("visibilitychange", update);

    // Replay: only from the rest, through the soft reset, so nothing jumps.
    const replay = (e: Event) => {
      if (e instanceof PointerEvent && e.pointerType !== "mouse") return;
      const t = time();
      if (running && t >= loop.rest && t < loop.reset) seek(loop.reset);
    };
    const target = (hover && root.closest<HTMLElement>(hover)) || root;
    target.addEventListener("pointerenter", replay);
    target.addEventListener("focusin", replay);

    control.current = {
      setPaused(p) {
        stopped = p;
        if (p) {
          halt();
          seek(loop.rest);
          leaveFromRest = true;
        }
        update();
      },
    };

    return () => {
      control.current = null;
      cancelStart?.();
      io.disconnect();
      document.removeEventListener("visibilitychange", update);
      target.removeEventListener("pointerenter", replay);
      target.removeEventListener("focusin", replay);
      anims.forEach((a) => a.cancel());
    };
  }, [hover, amount]);

  useEffect(() => {
    control.current?.setPaused(paused);
  }, [paused]);

  return ref;
}
