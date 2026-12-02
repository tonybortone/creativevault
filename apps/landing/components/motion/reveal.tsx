"use client";

import * as m from "motion/react-m";
import type { ReactNode } from "react";
import { duration, ease, reducedFade, reveals, type RevealRole } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

/**
 * Scroll reveal, played once. The preset depends on what is revealed (lib/motion.ts, `reveals`):
 * text rises 16 px out of an 8 px blur, a card rises 28 px from 98 percent, media rises 40 px from 96 percent
 * while it tips back up from 8 degrees on the gentle spring. Opacity eases out over the same time as the move.
 * Siblings pass `delay` (use `staggerDelay`). Reduced motion: a 120 ms fade, nothing moves or blurs.
 * The <noscript> style in the layout shows everything when JavaScript is off. It forces only elements marked
 * data-reveal (a wrapper) or data-reveal-item (a Motion element that starts hidden inside one), so any such element
 * must carry the mark; inline rest frames inside the bento cards are left as they are.
 *
 * Reduced motion is read live (useReducedMotionLive): hydration renders the motion version, as the server did, so
 * the HTML matches; the page then re-renders as reduced. `initial` only counts at mount, so the end state always
 * lists every property, and the reduced transition sets them at once (duration 0) and fades only the opacity.
 */
const REDUCED = { default: { duration: 0 }, opacity: reducedFade };
export function Reveal({
  children,
  className,
  delay = 0,
  variant = "card",
  y,
  amount,
}: {
  children: ReactNode;
  className?: string;
  delay?: number;
  /** What is revealed: text, a card or a picture. */
  variant?: RevealRole;
  /** Override the travel in px. */
  y?: number;
  /** Override how much must be in view, 0 to 1. */
  amount?: number;
}) {
  const reduce = useReducedMotionLive();
  const preset = reveals[variant];
  const blurred = preset.blur > 0;

  return (
    <m.div
      data-reveal=""
      className={className}
      initial={
        reduce
          ? { opacity: 0 }
          : {
              opacity: 0,
              y: y ?? preset.y,
              scale: preset.scale,
              rotateX: preset.rotateX,
              transformPerspective: 1200,
              ...(blurred ? { filter: `blur(${preset.blur}px)` } : {}),
            }
      }
      whileInView={{ opacity: 1, y: 0, scale: 1, rotateX: 0, ...(blurred ? { filter: "blur(0px)" } : {}) }}
      viewport={{ once: true, amount: amount ?? preset.amount }}
      transition={
        reduce
          ? REDUCED
          : {
              default: { ...preset.spring, delay },
              opacity: { duration: variant === "media" ? duration.slow : duration.base, ease: ease.out, delay },
              filter: { duration: duration.slow, ease: ease.out, delay },
            }
      }
    >
      {children}
    </m.div>
  );
}

/**
 * A group that reveals its RevealItem children in order, once, when `amount` of it is in view:
 * 70 ms apart, each with the preset of its role. Used by section headers (title, then lead).
 */
export function RevealGroup({
  children,
  className,
  amount = 0.3,
  delay = 0,
}: {
  children: ReactNode;
  className?: string;
  amount?: number;
  delay?: number;
}) {
  return (
    <m.div
      data-reveal=""
      className={className}
      initial="hidden"
      whileInView="shown"
      viewport={{ once: true, amount }}
      variants={{ hidden: {}, shown: { transition: { staggerChildren: 0.07, delayChildren: delay } } }}
    >
      {children}
    </m.div>
  );
}

export function RevealItem({
  children,
  className,
  variant = "text",
}: {
  children: ReactNode;
  className?: string;
  variant?: RevealRole;
}) {
  const reduce = useReducedMotionLive();
  const preset = reveals[variant];
  const blurred = preset.blur > 0;
  return (
    <m.div
      data-reveal-item=""
      className={className}
      variants={{
        hidden: reduce
          ? { opacity: 0 }
          : { opacity: 0, y: preset.y, scale: preset.scale, ...(blurred ? { filter: `blur(${preset.blur}px)` } : {}) },
        shown: {
          opacity: 1,
          y: 0,
          scale: 1,
          ...(blurred ? { filter: "blur(0px)" } : {}),
          transition: reduce
            ? REDUCED
            : {
                default: preset.spring,
                opacity: { duration: duration.base, ease: ease.out },
                filter: { duration: duration.slow, ease: ease.out },
              },
        },
      }}
    >
      {children}
    </m.div>
  );
}
