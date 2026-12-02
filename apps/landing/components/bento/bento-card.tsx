import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/**
 * The one object a small card's stage holds, centred: a panel with the card's own edge and a soft drop, so the three
 * small cards read as one set (Copy for AI, Yours to keep, and the key caps of Keyboard first beside them).
 */
export const STAGE_PANEL = "rounded-[14px] border border-line bg-card shadow-[0_12px_28px_-16px_rgba(0,0,0,0.75)]";

/**
 * A bento card: the landing's card shell (28 px corners, hairline, 8 px padding), a stage on the soft panel on
 * top, and the text bottom left, as on marked.dev. A small card's text starts right under its stage instead, so the
 * titles in a row line up whatever the length of each line. The stage is decorative (aria-hidden); a moving card
 * passes an `srOnly` sentence that says what its loop shows. An optional `tag` (a ComingTag) sits above the title,
 * in the text block, so it never covers the stage. No card is a link or a tab stop, and nothing inside is focusable.
 * Hover brightens the edge with a ring layer that fades in.
 */
export function BentoCard({
  title,
  line,
  visual,
  size,
  span,
  srOnly,
  tag,
  stageClassName,
}: {
  title: string;
  line: string;
  visual: ReactNode;
  /** Wide cards carry the motion; small cards stay nearly still. */
  size: "wide" | "small";
  span?: string;
  srOnly?: string;
  tag?: ReactNode;
  stageClassName?: string;
}) {
  return (
    <article
      className={cn(
        "relative flex h-full flex-col rounded-[28px] border border-line bg-card p-2",
        "before:pointer-events-none before:absolute before:-inset-px before:rounded-[28px] before:border before:border-line-strong before:opacity-0 before:transition-opacity before:duration-[380ms] before:ease-snappy before:content-[''] hover:before:opacity-100",
        span,
      )}
    >
      <div
        aria-hidden="true"
        className={cn(
          "relative overflow-hidden rounded-[20px] bg-elevated/55",
          size === "wide" ? "h-[232px] lg:h-[248px]" : "h-[172px]",
          stageClassName,
        )}
      >
        {visual}
      </div>
      {srOnly ? <p className="sr-only">{srOnly}</p> : null}
      <div
        className={cn(
          "flex flex-1 flex-col gap-2 px-5 pb-5 pt-4 md:px-6 md:pb-6",
          size === "wide" ? "justify-end" : "justify-start",
        )}
      >
        {tag}
        <h3 className="type-card-title text-fg">{title}</h3>
        <p className="type-card-body max-w-[44ch] text-pretty text-fg-2">{line}</p>
      </div>
    </article>
  );
}
