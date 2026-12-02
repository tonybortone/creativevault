"use client";

import { useEffect, useRef, useSyncExternalStore, type RefObject } from "react";
import { animateSafely } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

/**
 * Looping demos on the Web Animations API (no library, compositor only).
 *
 * A loop is one timeline of a few seconds. Every moving part is a track of [ms, keyframe] pairs on that timeline,
 * so all parts stay in step forever. Transform and opacity only. Text tracks swap an element's text at given
 * times (a query typing itself); they run on the same clock.
 *
 * Rules the engine keeps:
 * - A loop plays only while it is mostly on screen (60 percent) and the tab is visible; loops start 0.7 s apart,
 *   in reading order.
 * - One page wide Pause stops every loop (WCAG 2.2.2) and shows each loop's rest frame. With reduced motion the
 *   loops start paused there, and Play runs the `reduced` builder (opacity only).
 * - `hold`: a mouse over the card holds its loop where it is; leaving lets it go on. Touch never holds.
 * - The root carries data-loop: running, held or paused (paused also covers waiting off screen and a hidden tab).
 *   The server HTML has none, and is drawn as the rest frame, so without JavaScript every card reads right.
 */

/** A keyframe at a time in the loop, in ms. Its `easing` shapes the way to the next frame. */
export type Frame = [ms: number, keyframe: Keyframe];
export type Track = { el: Element | null | undefined; frames: Frame[] };
/** Text that changes at given times: each step's text shows from its ms until the next step. */
export type TextTrack = { el: Element | null | undefined; steps: Array<[ms: number, text: string]> };
export type Loop = {
  /** One loop in ms, at most 14000. */
  length: number;
  /** The still frame for Pause, reduced motion and no JavaScript. */
  rest: number;
  /** Optional: where play resumes after the rest frame (a soft reset). When absent, play goes on from where it is. */
  reset?: number;
  tracks: Track[];
  text?: TextTrack[];
};
export type LoopBuilders<T extends HTMLElement> = {
  full: (root: T) => Loop | null;
  /** Played when the visitor prefers reduced motion and presses Play: opacity only. */
  reduced: (root: T) => Loop | null;
};

/** Time between two loops starting, so they never all move at once. */
const START_GAP = 700;
let nextStart = 0;
let waiting: Array<{ root: Element; start: () => void; timer?: ReturnType<typeof setTimeout> }> = [];
let flushing = false;

/**
 * Asks for a start. Loops that ask in the same frame start in reading order (top, then left), START_GAP apart.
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

/** Paused state of the loops and its setter, for the Pause control and the cards. */
export function useLoopsPaused(): [boolean, (paused: boolean) => void] {
  const reduce = useReducedMotionLive();
  const choice = useSyncExternalStore(subscribe, () => chosen, () => null);
  const set = (paused: boolean) => {
    chosen = paused;
    listeners.forEach((l) => l());
  };
  return [choice ?? reduce, set];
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

/** The text of a track at `ms`: its last step at or before that time. */
function textAt(track: TextTrack, ms: number) {
  let text = track.steps[0]?.[1] ?? "";
  for (const [at, value] of track.steps) if (at <= ms) text = value;
  return text;
}

/**
 * Builds the loop after mount and runs it under the rules above. The effect depends on reduced motion, so a change
 * cancels the running animations and builds the other loop, starting from its rest frame.
 */
export function useLoop<T extends HTMLElement>(
  builders: LoopBuilders<T>,
  { hold = false, amount = 0.6 }: { hold?: boolean; amount?: number } = {},
): RefObject<T | null> {
  const ref = useRef<T>(null);
  const latest = useRef(builders);
  const reduce = useReducedMotionLive();
  const [paused] = useLoopsPaused();
  const control = useRef<{ setPaused: (paused: boolean) => void } | null>(null);
  const built = useRef(false);
  const pausedNow = useRef(paused);

  useEffect(() => {
    latest.current = builders;
  });

  useEffect(() => {
    const root = ref.current;
    if (!root || typeof root.animate !== "function") return;
    const loop = (reduce ? latest.current.reduced : latest.current.full)(root);
    if (!loop) return;

    // A track the engine refuses stays on the rest frame the HTML draws; it never throws into React.
    const anims = loop.tracks
      .filter((t): t is Track & { el: Element } => Boolean(t.el) && t.frames.length > 0)
      .map((t) => animateSafely(t.el, toKeyframes(t.frames, loop.length), { duration: loop.length, iterations: Infinity, fill: "both" }))
      .filter((a): a is Animation => a !== null);
    const texts = (loop.text ?? []).filter((t): t is TextTrack & { el: Element } => Boolean(t.el) && t.steps.length > 0);
    const time = () => Number(anims[0]?.currentTime ?? 0) % loop.length;
    const applyText = (ms: number) => {
      for (const t of texts) {
        const text = textAt(t, ms);
        if (t.el.textContent !== text) t.el.textContent = text;
      }
    };
    const seek = (ms: number) => {
      anims.forEach((a) => (a.currentTime = ms));
      applyText(ms);
    };
    anims.forEach((a) => a.pause());

    let visible = false;
    let stopped = false;
    let held = false;
    let running = false;
    let frame = 0;
    let cancelStart: (() => void) | undefined;
    const state = (value: "running" | "held" | "paused") => root.setAttribute("data-loop", value);

    // First build, off screen: wait on the loop's start, so it begins from the beginning when it arrives.
    // On screen already, or a rebuild: keep the rest frame the HTML shows, and go on from there.
    const r = root.getBoundingClientRect();
    let fromRest = built.current || (r.top < window.innerHeight && r.bottom > 0);
    built.current = true;
    seek(fromRest ? loop.rest : 0);
    state("paused");

    const tick = () => {
      applyText(time());
      frame = requestAnimationFrame(tick);
    };
    const start = () => {
      if (fromRest && loop.reset !== undefined) seek(loop.reset);
      fromRest = false;
      anims.forEach((a) => a.play());
      running = true;
      state("running");
      if (texts.length) frame = requestAnimationFrame(tick);
    };
    const halt = () => {
      cancelStart?.();
      cancelStart = undefined;
      cancelAnimationFrame(frame);
      if (running) anims.forEach((a) => a.pause());
      running = false;
    };
    const update = () => {
      if (visible && !stopped && !held && !document.hidden) {
        if (!running && !cancelStart) {
          cancelStart = queueStart(root, () => {
            cancelStart = undefined;
            start();
          });
        }
      } else {
        halt();
        state(held && !stopped ? "held" : "paused");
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

    // Hold: a mouse over the card holds the loop where it is. Touch and pen never hold.
    const card = root.closest<HTMLElement>("article") ?? root;
    const enter = (e: PointerEvent) => {
      if (!hold || e.pointerType !== "mouse") return;
      held = true;
      update();
    };
    const leave = (e: PointerEvent) => {
      if (!hold || e.pointerType !== "mouse") return;
      held = false;
      update();
    };
    card.addEventListener("pointerenter", enter);
    card.addEventListener("pointerleave", leave);

    control.current = {
      setPaused(p) {
        stopped = p;
        if (p) {
          halt();
          seek(loop.rest);
          fromRest = true;
        }
        update();
      },
    };
    control.current.setPaused(pausedNow.current);

    return () => {
      control.current = null;
      cancelStart?.();
      cancelAnimationFrame(frame);
      io.disconnect();
      document.removeEventListener("visibilitychange", update);
      card.removeEventListener("pointerenter", enter);
      card.removeEventListener("pointerleave", leave);
      anims.forEach((a) => a.cancel());
      root.removeAttribute("data-loop");
    };
  }, [reduce, hold, amount]);

  useEffect(() => {
    pausedNow.current = paused;
    control.current?.setPaused(paused);
  }, [paused]);

  return ref;
}
