"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import type { Key, ReactNode } from "react";
import { cn } from "@/lib/cn";
import { fade, spring } from "@/lib/motion";

/**
 * One slot that swaps its content on the spring: the old item rises and fades out,
 * the new one comes in from below. The slot needs a size; both items sit on top of each other inside it.
 */
export function Swap({
  id,
  children,
  className,
  itemClassName,
  distance = "70%",
}: {
  id: Key;
  children: ReactNode;
  className?: string;
  itemClassName?: string;
  /** How far the items travel, as a CSS length or percent of their own height. */
  distance?: string;
}) {
  return (
    <span className={cn("relative block", className)}>
      <AnimatePresence initial={false}>
        <m.span
          key={id}
          className={cn("absolute inset-0 flex items-center justify-center", itemClassName)}
          initial={{ y: distance, opacity: 0 }}
          animate={{ y: 0, opacity: 1 }}
          exit={{ y: `-${distance}`, opacity: 0 }}
          transition={{ y: spring, opacity: fade }}
        >
          {children}
        </m.span>
      </AnimatePresence>
    </span>
  );
}
