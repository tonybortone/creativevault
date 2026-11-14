"use client";

import { useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import type { ReactNode } from "react";
import { fade, reducedFade, reveal, spring } from "@/lib/motion";

/**
 * Scroll reveal from the motion spec: content rises 24 px and fades in once, when 20 percent is in view.
 * Siblings pass `index` to stagger by 60 ms. Reduced motion: a 150 ms fade, no travel.
 * The <noscript> style in the layout shows everything when JavaScript is off.
 */
export function Reveal({
  children,
  className,
  delay = 0,
  y = reveal.y,
  amount = reveal.amount,
}: {
  children: ReactNode;
  className?: string;
  delay?: number;
  y?: number;
  amount?: number;
}) {
  const reduce = useReducedMotion();
  return (
    <m.div
      data-reveal=""
      className={className}
      initial={{ opacity: 0, y: reduce ? 0 : y }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, amount }}
      transition={
        reduce
          ? { opacity: { ...reducedFade, delay: 0 } }
          : { y: { ...spring, delay }, opacity: { ...fade, delay } }
      }
    >
      {children}
    </m.div>
  );
}
