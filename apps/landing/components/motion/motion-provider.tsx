"use client";

import { LazyMotion, MotionConfig } from "motion/react";
import type { ReactNode } from "react";

/**
 * Loads only the DOM animation features of Motion (animations, exit, hover, tap, in view), in their own
 * chunk after the page is interactive, which keeps the first JavaScript small. Components use `m.*`
 * from "motion/react-m" instead of `motion.*`.
 * reducedMotion="user" drops transform animations when the visitor asks for reduced motion.
 */
const loadFeatures = () => import("./motion-features").then((mod) => mod.default);

export function MotionProvider({ children }: { children: ReactNode }) {
  return (
    <LazyMotion features={loadFeatures} strict>
      <MotionConfig reducedMotion="user">{children}</MotionConfig>
    </LazyMotion>
  );
}
