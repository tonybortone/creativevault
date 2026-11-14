"use client";

import { AnimatePresence, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import type { Key, ReactNode } from "react";
import { cn } from "@/lib/cn";
import { blur, duration, ease, springs } from "@/lib/motion";

/**
 * One slot that swaps its content as a soft morph, not a slide: the old item lifts a little, swells and
 * blurs away quickly; the new one rises a short way out of a blur and lands on the brand spring.
 * Both overlap for a moment, so there is never an empty frame. The slot needs a size; both items sit on top
 * of each other inside it. Reduced motion: a plain cross fade, nothing moves, scales or blurs.
 */
export function Swap({
  id,
  children,
  className,
  itemClassName,
  distance = "30%",
}: {
  id: Key;
  children: ReactNode;
  className?: string;
  itemClassName?: string;
  /** How far the items travel, as a CSS length or percent of their own height. Keep it short. */
  distance?: string;
}) {
  const reduce = useReducedMotion();
  return (
    <span className={cn("relative block", className)}>
      <AnimatePresence initial={false}>
        <m.span
          key={id}
          className={cn("absolute inset-0 flex items-center justify-center", itemClassName)}
          initial={reduce ? { opacity: 0 } : { y: distance, opacity: 0, scale: 0.92, filter: `blur(${blur.small}px)` }}
          animate={{
            y: 0,
            opacity: 1,
            scale: 1,
            filter: "blur(0px)",
            transition: {
              default: springs.smooth,
              opacity: { duration: duration.base, ease: ease.out },
              filter: { duration: duration.base, ease: ease.out },
            },
          }}
          exit={
            reduce
              ? { opacity: 0, transition: { duration: duration.instant } }
              : {
                  y: `-${distance}`,
                  opacity: 0,
                  scale: 1.04,
                  filter: `blur(${blur.small}px)`,
                  transition: { duration: duration.fast, ease: ease.in },
                }
          }
        >
          {children}
        </m.span>
      </AnimatePresence>
    </span>
  );
}
