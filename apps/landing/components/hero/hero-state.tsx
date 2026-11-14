"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode, type RefObject } from "react";
import { useRotation } from "@/lib/use-rotation";

/** One step every 2.8 s: the kind changes, then the AI app follows. */
const STEP_MS = 2800;

/** The kinds the sentence rotates through, in order. */
export const SENTENCE_KINDS = ["sections", "animations", "colours"] as const;
export const AI_APP_COUNT = 4;
const STEPS = SENTENCE_KINDS.length * AI_APP_COUNT;

export type SaveKind = "section" | "animation" | "colour" | "font";

/**
 * The six saves visible in the hero app window (public/images/hero-library), left to right, top to bottom,
 * with the kind of each and the sentence kind it matches.
 */
export const SAVES: ReadonlyArray<{ name: string; kind: SaveKind; sentence: number | null }> = [
  { name: "Linear hero", kind: "section", sentence: 0 },
  { name: "Card lift", kind: "animation", sentence: 1 },
  { name: "Stripe mesh", kind: "animation", sentence: 1 },
  { name: "Pricing table", kind: "section", sentence: 0 },
  { name: "Geist", kind: "font", sentence: null },
  { name: "Arc palette", kind: "colour", sentence: 2 },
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
  setTitleHover: (hover: boolean) => void;
  /** The save under the pointer in the app window, or null. */
  setPointed: (save: number | null) => void;
};

const HeroContext = createContext<HeroState | null>(null);

export function useHero() {
  const value = useContext(HeroContext);
  if (!value) throw new Error("useHero needs a HeroProvider");
  return value;
}

/** The step whose kind is `kind` and whose AI app is `ai` (they repeat every 12 steps). */
function stepFor(kind: number, ai: number) {
  for (let s = 0; s < STEPS; s++) if (s % SENTENCE_KINDS.length === kind && s % AI_APP_COUNT === ai) return s;
  return 0;
}

/**
 * Shared state of the hero, so the sentence and the app window move as one.
 * The sentence rotates while it is in view, the tab is visible and nothing pauses it (mouse over the sentence,
 * keyboard focus in the hero, or a pointer on the app window). A pointer on a save in the window takes over:
 * the picker follows it and the sentence switches to that save's kind; on leaving, the rotation continues from there.
 */
export function HeroProvider({ children }: { children: ReactNode }) {
  const titleRef = useRef<HTMLHeadingElement>(null);
  const [titleHover, setTitleHover] = useState(false);
  const [focusInHero, setFocusInHero] = useState(false);
  const [pointed, setPointedState] = useState<number | null>(null);
  const [held, setHeld] = useState<number | null>(null);

  useEffect(() => {
    const hero = titleRef.current?.closest("section");
    if (!hero) return;
    // Keyboard focus only: a mouse click on a button should not freeze the sentence.
    const onIn = (e: FocusEvent) => setFocusInHero((e.target as Element).matches(":focus-visible"));
    const onOut = (e: FocusEvent) => {
      if (!hero.contains(e.relatedTarget as Node | null)) setFocusInHero(false);
    };
    hero.addEventListener("focusin", onIn);
    hero.addEventListener("focusout", onOut);
    return () => {
      hero.removeEventListener("focusin", onIn);
      hero.removeEventListener("focusout", onOut);
    };
  }, []);

  const { index: step, setIndex } = useRotation({
    count: STEPS,
    interval: STEP_MS,
    ref: titleRef,
    paused: titleHover || focusInHero || pointed !== null,
  });

  const ai = step % AI_APP_COUNT;
  const kind = held ?? step % SENTENCE_KINDS.length;

  const setPointed = useCallback(
    (save: number | null) => {
      setPointedState(save);
      if (save === null) {
        // Continue the rotation from the kind the pointer left on.
        if (held !== null) setIndex(stepFor(held, ai));
        setHeld(null);
        return;
      }
      const k = SAVES[save].sentence;
      if (k !== null) setHeld(k);
    },
    [held, ai, setIndex],
  );

  const value = useMemo<HeroState>(
    () => ({
      titleRef,
      kind,
      ai,
      target: pointed ?? SAVE_FOR_KIND[kind],
      pointing: pointed !== null,
      setTitleHover,
      setPointed,
    }),
    [kind, ai, pointed, setPointed],
  );

  return <HeroContext.Provider value={value}>{children}</HeroContext.Provider>;
}
