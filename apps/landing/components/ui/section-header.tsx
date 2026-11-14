import type { ReactNode } from "react";
import { cn } from "@/lib/cn";
import { RevealGroup, RevealItem } from "@/components/motion/reveal";

/**
 * Landing / Section header: eyebrow, title and lead.
 * Center is 880 wide, Left is 520 wide (Figma). The title is the section's h2.
 * Reveals as a cascade: the eyebrow, then the title, then the lead, 70 ms apart, each rising out of a soft blur.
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
    <RevealGroup
      className={cn(
        "flex w-full flex-col gap-3 md:gap-4",
        align === "center" ? "mx-auto max-w-[880px] items-center text-center" : "max-w-[520px] items-start text-left",
        className,
      )}
    >
      <RevealItem>
        <p className="type-eyebrow text-fg-3">{eyebrow}</p>
      </RevealItem>
      <RevealItem>
        <h2 id={id} className="type-section-title text-balance text-fg">
          {title}
        </h2>
      </RevealItem>
      {lead ? (
        <RevealItem>
          <p className="type-lead text-pretty text-fg-2">{lead}</p>
        </RevealItem>
      ) : null}
    </RevealGroup>
  );
}
