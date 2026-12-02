"use client";

import { Check, CodeXml } from "lucide-react";
import { useEffect, useRef } from "react";
import { STAGE_PANEL } from "@/components/bento/bento-card";
import { ContentSlot } from "@/components/ui/content-slot";
import { CAPTURED } from "@/lib/captured";
import { cn } from "@/lib/cn";
import { animateSafely, prefersReducedMotion, springTiming } from "@/lib/motion";

/**
 * Card C: Copy for AI. A copy of the inspector's Copy for AI button (InspectorView.swift, the primary pill with
 * CopyForAILabel: the code symbol, then "Copied" with a check for a moment), and under it the first three lines of
 * the real Copy for AI Markdown of the hero save, from lib/captured.json. One panel holds both, on one left edge: the
 * button and the word Markdown on top, the lines under a hairline, in mono, fading out at the right instead of cut.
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
    <div ref={ref} className="absolute inset-0 flex items-center justify-center px-4">
      <div className={cn(STAGE_PANEL, "w-full max-w-[272px] p-3")}>
        <div className="flex items-center justify-between gap-3">
          <span data-demo-part="button" className="grid h-8 place-items-center rounded-pill bg-inverse px-3.5 text-on-inverse type-caption">
            <span data-demo-part="copy-label" className="col-start-1 row-start-1 flex items-center gap-1.5">
              <CodeXml size={13} strokeWidth={2.25} />
              Copy for AI
            </span>
            <span data-demo-part="copied-label" className="col-start-1 row-start-1 flex items-center gap-1.5 opacity-0">
              <Check size={13} strokeWidth={2.5} />
              Copied
            </span>
          </span>
          <span className="font-mono text-[11px] leading-none text-fg-3">Markdown</span>
        </div>
        {CAPTURED ? (
          <span className="mt-2.5 flex flex-col gap-1 overflow-hidden border-t border-line pt-2.5 [mask-image:linear-gradient(to_right,black_78%,transparent)]">
            {lines.map((text, i) => (
              <span key={text} data-demo-part="line" className={cn("whitespace-nowrap font-mono text-[11px] leading-4", i === 0 ? "text-fg" : "text-fg-3")}>
                {text}
              </span>
            ))}
          </span>
        ) : (
          <span className="relative mt-2.5 block h-[56px]">
            <ContentSlot />
          </span>
        )}
      </div>
    </div>
  );
}
