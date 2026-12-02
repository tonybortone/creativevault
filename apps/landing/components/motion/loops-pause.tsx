"use client";

import { Pause, Play } from "lucide-react";
import { cn } from "@/lib/cn";
import { KEYBOARD_ONLY } from "@/lib/keyboard-only";
import { useLoopsPaused } from "./use-loop";

/**
 * Pause and Play for every card loop on the page (WCAG 2.2.2: moving content needs a way to stop it).
 * Paused, each card shows its final frame. With reduced motion the loops start paused and Play starts them.
 * Same quiet round button as the Your AI control, out of sight until it has keyboard focus (KEYBOARD_ONLY). Hidden
 * without JavaScript, when nothing loops (data-needs-js).
 */
export function LoopsPause({ className }: { className?: string }) {
  const [paused, setPaused] = useLoopsPaused();
  return (
    <button
      type="button"
      onClick={() => setPaused(!paused)}
      data-needs-js=""
      aria-label={paused ? "Play the card animations" : "Pause the card animations"}
      className={cn(
        "flex size-11 shrink-0 items-center justify-center rounded-full border border-line bg-card text-fg-2 transition-[background-color,color,scale,opacity] duration-[380ms] ease-snappy hover:bg-elevated hover:text-fg focus-visible:bg-elevated focus-visible:text-fg active:scale-[0.92] md:size-9",
        KEYBOARD_ONLY,
        className,
      )}
    >
      {paused ? (
        <Play size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
      ) : (
        <Pause size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
      )}
    </button>
  );
}
