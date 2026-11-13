"use client";

import { LazyMotion, MotionConfig, domAnimation } from "motion/react";
import type { ReactNode } from "react";

/**
 * Loads only the DOM animation features of Motion (animations, exit, hover, tap, in view),
 * which keeps the motion JavaScript small. Components use `m.*` instead of `motion.*`.
 * reducedMotion="user" drops transform animations when the visitor asks for reduced motion.
 */
export function MotionProvider({ children }: { children: ReactNode }) {
  return (
    <LazyMotion features={domAnimation} strict>
      <MotionConfig reducedMotion="user">{children}</MotionConfig>
    </LazyMotion>
  );
}
