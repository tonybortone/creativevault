"use client";

import { useEffect, useRef } from "react";
import { cssSprings, prefersReducedMotion } from "@/lib/motion";

/** One move of a demo: what moves, from what to what, and when. Transform and opacity only. */
export type DemoStep = {
  el: Element | null | undefined;
  keyframes: Keyframe[];
  /** ms after the demo starts. */
  at?: number;
  /** ms; defaults to the easing's settle time (spring) or 400. */
  duration?: number;
  /** A CSS easing. Defaults to the smooth spring. */
  easing?: string;
};

/** One step per element, for staggered lists: `each(rows, (row, i) => ({ el: row, at: i * 60, ... }))`. */
export function each<E extends Element>(els: Iterable<E>, make: (el: E, i: number) => DemoStep): DemoStep[] {
  return Array.from(els, make);
}

/**
 * A live micro demo for a preview, built on the Web Animations API (no extra library, runs on the compositor).
 *
 * The parts rest in their designed, final state in the HTML, so the page reads right without JavaScript.
 * After load the demo holds its first frame while it is off screen, plays once when `amount` of it comes
 * into view, and on mouse hover over `hoverTarget` (the card) it rewinds at three times the speed, like a
 * recording, and plays again. Leaving early lets it finish. Reduced motion: the still, final state; no demo.
 * If the preview is already on screen when the page loads, it stays still until hovered (no visible jump).
 */
export function useDemo<T extends HTMLElement>(
  build: (root: T) => DemoStep[],
  { amount = 0.5, hover = "article" }: { amount?: number; hover?: string } = {},
) {
  const ref = useRef<T>(null);
  // The builder is read once, at mount; demos are static descriptions.
  const builder = useRef(build);

  useEffect(() => {
    const root = ref.current;
    if (!root || prefersReducedMotion() || typeof root.animate !== "function") return;

    const anims = builder.current(root)
      .filter((s): s is DemoStep & { el: Element } => Boolean(s.el))
      .map((s) => {
        const easing = s.easing ?? cssSprings.smooth.easing;
        const spring = Object.values(cssSprings).find((c) => c.easing === easing);
        return s.el.animate(s.keyframes, {
          delay: s.at ?? 0,
          duration: s.duration ?? spring?.duration ?? 400,
          easing,
          fill: "both",
        });
      });
    if (!anims.length) return;

    let state: "held" | "playing" | "done" = "held";
    let alive = true;
    const settle = () =>
      Promise.all(anims.map((a) => a.finished)).then(
        () => alive,
        () => false,
      );

    const play = () => {
      state = "playing";
      anims.forEach((a) => {
        a.playbackRate = 1;
        a.play();
      });
      settle().then((ok) => ok && (state = "done"));
    };

    const r = root.getBoundingClientRect();
    const onScreen = r.top < window.innerHeight && r.bottom > 0;
    if (onScreen) {
      anims.forEach((a) => a.finish());
      state = "done";
    } else {
      anims.forEach((a) => a.pause());
    }

    const io = new IntersectionObserver(
      (entries) => {
        if (state === "held" && entries.some((e) => e.isIntersecting)) {
          play();
          io.disconnect();
        }
      },
      { threshold: amount },
    );
    if (state === "held") io.observe(root);

    const replay = (e: PointerEvent) => {
      if (e.pointerType !== "mouse" || state !== "done") return;
      state = "playing";
      anims.forEach((a) => {
        a.playbackRate = -3;
        a.play();
      });
      settle().then((ok) => ok && play());
    };
    const target = (hover && root.closest<HTMLElement>(hover)) || root;
    target.addEventListener("pointerenter", replay);

    return () => {
      alive = false;
      io.disconnect();
      target.removeEventListener("pointerenter", replay);
      anims.forEach((a) => a.cancel());
    };
  }, [amount, hover]);

  return ref;
}
