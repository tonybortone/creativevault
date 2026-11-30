"use client";

import { useEffect, useRef, type CSSProperties } from "react";
import { preload } from "react-dom";
import { ContentSlot } from "@/components/ui/content-slot";
import { Picture } from "@/components/ui/picture";
import { CAPTURED, type Box } from "@/lib/captured";
import { animateSafely } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";
import { useHero } from "./hero-state";

/**
 * The hero picture: the real still of the CreativeVault library (dark, All saves, Medium cards), captured from the
 * app (specs/landing-bento.md 5). Nothing is drawn over the app: each time the sentence's kind changes, the matching
 * card in the still gets the app's own arrival ring, as SaveViews.swift draws it for a save that just arrived:
 * a 2 px ring in the focus line colour, its radius the app's 14 pt panel radius scaled to the still, at full
 * opacity within 60 ms and gone over 1600 ms. Card rectangles come from lib/captured.json (heroCards).
 * Reduced motion: no clock, so no ring. Until the capture runs, the frame keeps its size and shows nothing.
 */
/** The card each kind of the moving sentence rings, in its order (SENTENCE_KINDS); links has no card in view. */
const KIND_CARD = ["section", "animation", "colour", "font", "image", null] as const;
const RING_CARDS = KIND_CARD.filter((card) => card !== null);
/** The still is a 1280 x 800 pt window at 2000 x 1250 px. */
const WINDOW_PT = 1280;

const at = (box: Box): CSSProperties => ({
  left: `${box.x * 100}%`,
  top: `${box.y * 100}%`,
  width: `${box.w * 100}%`,
  height: `${box.h * 100}%`,
  borderRadius: `calc(100cqw * 14 / ${WINDOW_PT})`,
});

export function HeroShot() {
  const { kind } = useHero();
  const reduce = useReducedMotionLive();
  const rings = useRef<HTMLDivElement>(null);
  const lastKind = useRef(kind);
  const data = CAPTURED;

  if (data) {
    preload("/images/real/hero-library-1x.avif", {
      as: "image",
      type: "image/avif",
      fetchPriority: "high",
      imageSrcSet: "/images/real/hero-library-1x.avif 1000w, /images/real/hero-library.avif 2000w",
      imageSizes: "(min-width: 1080px) 1000px, 100vw",
    });
  }

  // The arrival ring on the card for the new kind, only when the kind changes: not on the first render (nothing has
  // arrived yet), and not when Reduce motion is switched while the page is open.
  useEffect(() => {
    if (kind === lastKind.current) return;
    lastKind.current = kind;
    const card = KIND_CARD[kind];
    if (!card) return;
    const ring = rings.current?.querySelector(`[data-card="${card}"]`);
    if (!ring || reduce) return;
    // Guarded like every Web Animations call on the page: a refused animation never throws into React.
    animateSafely(
      ring,
      [
        { opacity: 0, easing: "linear" },
        { opacity: 1, offset: 60 / 1660, easing: "cubic-bezier(0, 0, 0.2, 1)" },
        { opacity: 0, offset: 1 },
      ],
      { duration: 1660 },
    );
  }, [kind, reduce]);

  return (
    <div className="intro-set relative mx-auto w-full max-w-[1000px]" style={{ "--d": "0.7s" } as CSSProperties}>
      <span
        aria-hidden="true"
        className="absolute inset-0 rounded-[10px] shadow-[0_24px_60px_-12px_rgba(0,0,0,0.6),0_2px_6px_rgba(0,0,0,0.25)] md:rounded-[14px]"
      />
      <div className="@container relative aspect-[1000/625] overflow-hidden rounded-[10px] ring-1 ring-line-strong md:rounded-[14px]">
        {data ? (
          <>
            <Picture
              name="real/hero-library"
              alt={
                data.alt.hero ??
                "The CreativeVault library on a Mac in dark mode: All saves as cards, each with its preview, its kind and its source."
              }
              width={2000}
              height={1250}
              hasHalf
              sizes="(min-width: 1080px) 1000px, 100vw"
              priority
            />
            <div ref={rings} aria-hidden="true" className="pointer-events-none absolute inset-0">
              {RING_CARDS.map((card) => (
                <span
                  key={card}
                  data-card={card}
                  className="absolute opacity-0 shadow-[0_0_0_2px_var(--cv-line-focus)]"
                  style={at(data.heroCards[card])}
                />
              ))}
            </div>
          </>
        ) : (
          <ContentSlot />
        )}
      </div>
    </div>
  );
}
