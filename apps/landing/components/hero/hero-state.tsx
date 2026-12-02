"use client";

import { createContext, useContext, useMemo, useRef, useState, type ReactNode, type RefObject } from "react";
import { AI_MARKS } from "@/lib/ai-marks";
import { useRotation } from "@/lib/use-rotation";

/**
 * Seconds between two items in the hero pills. Each step scrolls the next item up (about 0.6 s on the
 * gentle spring), then holds until the next step. Change this one number to speed the loop up or slow it down.
 */
export const HERO_STEP_SECONDS = 2.5;

/** The kinds the sentence scrolls through, in order. */
export const SENTENCE_KINDS = ["sections", "animations", "colours", "fonts", "images", "links"] as const;
/** The AI apps whose marks the sentence shows (lib/ai-marks.ts). */
export const AI_APP_COUNT = AI_MARKS.length;
const STEPS = SENTENCE_KINDS.length * AI_APP_COUNT;

type HeroState = {
  titleRef: RefObject<HTMLHeadingElement | null>;
  /** Index into SENTENCE_KINDS. */
  kind: number;
  /** Index of the AI app in AI_MARKS. */
  ai: number;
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
 * Shared state of the hero, so the sentence and the still move as one.
 * One clock drives both pills: every HERO_STEP_SECONDS the kind scrolls to the next one and the AI app follows.
 * It never pauses for hover or focus; it stops while the sentence is off screen or the tab is hidden, where nobody
 * can see it stop, and when the visitor presses the Pause control (HeroPause, for WCAG 2.2.2).
 * Reduced motion: no clock, the still sentence shows every item.
 * Each time the kind changes, the still rings the matching card (hero-shot.tsx).
 */
export function HeroProvider({ children }: { children: ReactNode }) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const [userPaused, setPaused] = useState(false);

  const { index: step } = useRotation({ count: STEPS, interval: HERO_STEP_SECONDS * 1000, ref: titleRef, paused: userPaused });

  const kind = step % SENTENCE_KINDS.length;
  const ai = step % AI_APP_COUNT;

  const value = useMemo<HeroState>(
    () => ({
      titleRef,
      kind,
      ai,
      paused: userPaused,
      setPaused,
    }),
    [kind, ai, userPaused],
  );

  return <HeroContext.Provider value={value}>{children}</HeroContext.Provider>;
}
