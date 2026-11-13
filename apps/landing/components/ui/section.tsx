import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * A landing section: 128 px vertical padding and a 1120 px column on desktop,
 * 64 px and 20 px side padding on mobile (Figma).
 */
export function Section({
  id,
  labelledBy,
  children,
  className,
}: {
  id?: string;
  labelledBy: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section id={id} aria-labelledby={labelledBy} className={cn("px-5 py-16 md:px-10 md:py-32", className)}>
      <div className="mx-auto flex max-w-[1120px] flex-col items-center gap-10 md:gap-16">{children}</div>
    </section>
  );
}
