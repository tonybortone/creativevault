"use client";

import { useInView, useReducedMotion } from "motion/react";
import { useCallback, useEffect, useState, type FocusEvent, type PointerEvent, type RefObject } from "react";

/**
 * Shows one item of a list at a time and moves to the next every `interval` ms.
 * Runs only while the element is in view, the tab is visible and nothing pauses it.
 * With reduced motion it never advances; callers show the full list instead.
 */
export function useRotation({
  count,
  interval,
  ref,
  paused = false,
}: {
  count: number;
  interval: number;
  ref: RefObject<Element | null>;
  paused?: boolean;
}) {
  const reduce = useReducedMotion();
  const inView = useInView(ref, { amount: 0.3 });
  const [index, setIndex] = useState(0);
  const [tabHidden, setTabHidden] = useState(false);

  useEffect(() => {
    const onChange = () => setTabHidden(document.hidden);
    document.addEventListener("visibilitychange", onChange);
    return () => document.removeEventListener("visibilitychange", onChange);
  }, []);

  const running = !reduce && inView && !paused && !tabHidden && count > 1;

  useEffect(() => {
    if (!running) return;
    const id = window.setInterval(() => setIndex((i) => (i + 1) % count), interval);
    return () => window.clearInterval(id);
  }, [running, count, interval]);

  return { index, setIndex, running };
}

/**
 * The value, a little late: it follows `value` after `delay` ms. Lets one change ripple across a group
 * (the hero kind changes first, the AI app follows) instead of everything switching on the same tick.
 */
export function useLagged<T>(value: T, delay: number) {
  const [lagged, setLagged] = useState(value);
  useEffect(() => {
    if (lagged === value) return;
    const id = window.setTimeout(() => setLagged(value), delay);
    return () => window.clearTimeout(id);
  }, [value, delay, lagged]);
  return lagged;
}

/**
 * Pauses while a mouse is over the element or keyboard focus is inside it. Touch does not pause.
 * Used by the Your AI stage. The hero pills do not use it: they never pause (see components/hero/hero-state.tsx).
 */
export function useHoverFocusPause() {
  const [hover, setHover] = useState(false);
  const [focus, setFocus] = useState(false);

  const onPointerEnter = useCallback((e: PointerEvent) => {
    if (e.pointerType === "mouse") setHover(true);
  }, []);
  const onPointerLeave = useCallback(() => setHover(false), []);
  // Keyboard focus only (focus visible): a mouse click should not freeze the rotation.
  const onFocus = useCallback((e: FocusEvent) => setFocus((e.target as Element).matches(":focus-visible")), []);
  const onBlur = useCallback((e: FocusEvent) => {
    if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setFocus(false);
  }, []);

  return { paused: hover || focus, bind: { onPointerEnter, onPointerLeave, onFocus, onBlur } };
}
