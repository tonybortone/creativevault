"use client";

import { createContext, useContext, useMemo, useRef, useState, type ReactNode, type RefObject } from "react";
import { useRotation } from "@/lib/use-rotation";

/**
 * Seconds between two items in the hero pills. Each step scrolls the next item up (about 0.6 s on the
 * gentle spring), then holds until the next step. Change this one number to speed the loop up or slow it down.
 */
export const HERO_STEP_SECONDS = 2.5;

/** The kinds the sentence scrolls through, in order. */
export const SENTENCE_KINDS = ["sections", "animations", "colours"] as const;
export const AI_APP_COUNT = 4;
const STEPS = SENTENCE_KINDS.length * AI_APP_COUNT;

export type SaveKind = "section" | "animation" | "colour" | "font";

/**
 * The six saves visible in the hero app window (public/images/hero-library), left to right, top to bottom,
 * with the kind of each.
 */
export const SAVES: ReadonlyArray<{ name: string; kind: SaveKind }> = [
  { name: "Linear hero", kind: "section" },
  { name: "Card lift", kind: "animation" },
  { name: "Stripe mesh", kind: "animation" },
  { name: "Pricing table", kind: "section" },
  { name: "Geist", kind: "font" },
  { name: "Arc palette", kind: "colour" },
];

/** The save the picker points at for each sentence kind: Linear hero, Stripe mesh, Arc palette. */
export const SAVE_FOR_KIND = [0, 2, 5] as const;

type HeroState = {
  titleRef: RefObject<HTMLHeadingElement | null>;
  /** Index into SENTENCE_KINDS. */
  kind: number;
  /** Index of the AI app, 0 to 3. */
  ai: number;
  /** The save the picker points at. */
  target: number;
  /** True while a pointer is on a save in the app window. */
  pointing: boolean;
  /** The save under the pointer in the app window, or null. */
  setPointed: (save: number | null) => void;
  /** True after the visitor pressed Pause (WCAG 2.2.2). */
  paused: boolean;
  setPaused: (paused: boolean) => void;
};

const HeroContext = createContext<HeroState | null>(null);

export function useHero() {
  const value = useContext(HeroContext);
  if (!value) throw new Error("useHero needs a HeroProvider");
  return value;
}

/**
 * Shared state of the hero, so the sentence and the app window move as one.
 * One clock drives both pills: every HERO_STEP_SECONDS the kind scrolls to the next one and the AI app follows.
 * It never pauses for hover or focus; it stops while the sentence is off screen or the tab is hidden, where nobody
 * can see it stop, and when the visitor presses the quiet Pause control (HeroPause, for WCAG 2.2.2).
 * Reduced motion: no clock, the still sentence shows every item.
 * The picker in the app window points at the save for the current kind, or at the save under the pointer.
 */
export function HeroProvider({ children }: { children: ReactNode }) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const [pointed, setPointed] = useState<number | null>(null);
  const [userPaused, setPaused] = useState(false);

  const { index: step } = useRotation({ count: STEPS, interval: HERO_STEP_SECONDS * 1000, ref: titleRef, paused: userPaused });

  const kind = step % SENTENCE_KINDS.length;
  const ai = step % AI_APP_COUNT;

  const value = useMemo<HeroState>(
    () => ({
      titleRef,
      kind,
      ai,
      target: pointed ?? SAVE_FOR_KIND[kind],
      pointing: pointed !== null,
      setPointed,
      paused: userPaused,
      setPaused,
    }),
    [kind, ai, pointed, userPaused],
  );

  return <HeroContext.Provider value={value}>{children}</HeroContext.Provider>;
}
