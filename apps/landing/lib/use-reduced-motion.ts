"use client";

import { useSyncExternalStore } from "react";

/**
 * True while the visitor prefers reduced motion, read live from the media query: turning Reduce motion on or off
 * while the page is open switches every loop, clock and ring at once. The server (and the first paint) says false;
 * the CSS fallbacks under prefers-reduced-motion cover that moment.
 */
const QUERY = "(prefers-reduced-motion: reduce)";

function subscribe(onChange: () => void) {
  const query = window.matchMedia(QUERY);
  query.addEventListener("change", onChange);
  return () => query.removeEventListener("change", onChange);
}

export function useReducedMotionLive(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => window.matchMedia(QUERY).matches,
    () => false,
  );
}
