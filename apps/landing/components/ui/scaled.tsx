import type { CSSProperties, ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * Drawings of the product that scale like pictures: lay them out on a fixed design grid and size everything in
 * `u(n)`, n design pixels. One design pixel is the drawing's width divided by its design width (container query
 * units), so the whole thing scales with the column and text stays sharp at every size.
 */
export const u = (n: number) => `calc(var(--u) * ${n})`;

/** Width and height of n design pixels, for icons. */
export const box = (n: number): CSSProperties => ({ width: u(n), height: u(n) });

/**
 * The frame of a scaled drawing: one description for assistive technology (role="img"), parts not read out.
 */
export function Scaled({
  width,
  height,
  label,
  className,
  innerClassName,
  children,
}: {
  /** Design width in design pixels. */
  width: number;
  /** Design height; leave it out to let the drawing's own content set the height. */
  height?: number;
  label: string;
  className?: string;
  innerClassName?: string;
  children: ReactNode;
}) {
  return (
    <div role="img" aria-label={label} className={cn("@container relative w-full", className)}>
      <div
        className={cn("relative w-full select-none overflow-hidden font-sans", innerClassName)}
        style={{ "--u": `calc(100cqw / ${width})`, aspectRatio: height ? `${width} / ${height}` : undefined } as CSSProperties}
      >
        {children}
      </div>
    </div>
  );
}
