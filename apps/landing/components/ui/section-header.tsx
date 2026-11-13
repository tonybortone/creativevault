import type { ReactNode } from "react";
import { cn } from "@/lib/cn";
import { Reveal } from "@/components/motion/reveal";

/**
 * Landing / Section header: eyebrow, title and lead.
 * Center is 880 wide, Left is 520 wide (Figma). The title is the section's h2.
 */
export function SectionHeader({
  id,
  eyebrow,
  title,
  lead,
  align = "center",
  className,
}: {
  id: string;
  eyebrow: string;
  title: ReactNode;
  lead?: ReactNode;
  align?: "center" | "left";
  className?: string;
}) {
  return (
    <Reveal
      className={cn(
        "flex w-full flex-col gap-3 md:gap-4",
        align === "center" ? "mx-auto max-w-[880px] items-center text-center" : "max-w-[520px] items-start text-left",
        className,
      )}
    >
      <p className="type-eyebrow text-fg-3">{eyebrow}</p>
      <h2 id={id} className="type-section-title text-balance text-fg">
        {title}
      </h2>
      {lead ? <p className="type-lead text-pretty text-fg-2">{lead}</p> : null}
    </Reveal>
  );
}
