"use client";

import { Check, CodeXml } from "lucide-react";
import { useEffect, useRef } from "react";
import { ContentSlot } from "@/components/ui/content-slot";
import { CAPTURED } from "@/lib/captured";
import { animateSafely, prefersReducedMotion, springTiming } from "@/lib/motion";

/**
 * Card C: Copy for AI. A copy of the inspector's Copy for AI button (InspectorView.swift, the primary pill with
 * CopyForAILabel: the code symbol, then "Copied" with a check for a moment), and under it the first three lines of
 * the real Copy for AI Markdown of the hero save, from lib/captured.json.
 * Moves once, when it comes into view: the button presses, its label turns to Copied and back, and the lines fade
 * in. Then it stays still, so it needs no Pause. Reduced motion: the final state, with the card's 120 ms fade.
 */
const SOFT = "cubic-bezier(0.22, 1, 0.36, 1)";

export function CopyForAi() {
  const ref = useRef<HTMLDivElement>(null);
  const lines = CAPTURED?.copyForAI.lines.slice(0, 3) ?? [];

  useEffect(() => {
    const root = ref.current;
    if (!root || typeof root.animate !== "function" || prefersReducedMotion()) return;
    const part = (name: string) => root.querySelectorAll(`[data-demo-part="${name}"]`);
    // Every animate call is guarded: an engine that refuses one leaves that part as the HTML draws it.
    const play = () => {
      part("button").forEach((el) =>
        animateSafely(el, [{ transform: "none" }, { transform: "scale(0.96)" }, { transform: "none" }], {
          delay: 400,
          duration: 300,
          easing: springTiming("snappy").easing,
        }),
      );
      // "Copied" shows from 700 to 2300 ms; the label rests on "Copy for AI", as the HTML does.
      const swap = (name: string, from: number, to: number) =>
        part(name).forEach((el) =>
          animateSafely(
            el,
            [
              { opacity: from, offset: 0 },
              { opacity: from, offset: 700 / 2500 },
              { opacity: to, offset: 900 / 2500 },
              { opacity: to, offset: 2300 / 2500 },
              { opacity: from, offset: 1 },
            ],
            { duration: 2500, easing: "linear" },
          ),
        );
      swap("copy-label", 1, 0);
      swap("copied-label", 0, 1);
      part("line").forEach((el, i) => {
        const shown = animateSafely(el, [{ opacity: 0, transform: "translateY(4px)" }, { opacity: 1, transform: "none" }], {
          delay: 700 + i * 60,
          duration: 300,
          easing: SOFT,
          fill: "both",
        });
        // Refused: show the line at once rather than leave it hidden.
        if (!shown) (el as HTMLElement).style.opacity = "";
      });
    };
    // The lines wait hidden until the card is in view, so they never show, vanish and come back. The HTML keeps
    // them visible, for no JavaScript and reduced motion.
    part("line").forEach((el) => ((el as HTMLElement).style.opacity = "0"));
    const io = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        io.disconnect();
        play();
      },
      { threshold: 0.6 },
    );
    io.observe(root);
    return () => io.disconnect();
  }, []);

  return (
    <div ref={ref} className="absolute inset-0 flex flex-col items-center justify-center gap-3 px-5">
      <span data-demo-part="button" className="grid h-9 place-items-center rounded-pill bg-inverse px-4 text-on-inverse type-label">
        <span data-demo-part="copy-label" className="col-start-1 row-start-1 flex items-center gap-1.5">
          <CodeXml size={14} strokeWidth={2.25} />
          Copy for AI
        </span>
        <span data-demo-part="copied-label" className="col-start-1 row-start-1 flex items-center gap-1.5 opacity-0">
          <Check size={14} strokeWidth={2.5} />
          Copied
        </span>
      </span>
      {CAPTURED ? (
        <span className="flex w-full max-w-[280px] flex-col">
          {lines.map((text) => (
            <span key={text} data-demo-part="line" className="truncate font-sans text-fg-2 type-caption">
              {text}
            </span>
          ))}
        </span>
      ) : (
        <span className="relative h-[60px] w-full max-w-[280px]">
          <ContentSlot />
        </span>
      )}
    </div>
  );
}
