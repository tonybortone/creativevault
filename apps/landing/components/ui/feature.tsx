import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

export type Tint = "blue" | "orange" | "pink" | "purple" | "green" | "teal" | "indigo" | "yellow";

/** Icon tile: accent tint fill, accent solid icon (Figma: Landing / Feature). */
const tiles: Record<Tint, string> = {
  blue: "bg-blue-tint text-blue",
  orange: "bg-orange-tint text-orange",
  pink: "bg-pink-tint text-pink",
  purple: "bg-purple-tint text-purple",
  green: "bg-green-tint text-green",
  teal: "bg-teal-tint text-teal",
  indigo: "bg-indigo-tint text-indigo",
  yellow: "bg-yellow-tint text-yellow",
};

export function IconTile({ tint, children }: { tint: Tint; children: ReactNode }) {
  return (
    <span aria-hidden="true" className={cn("flex size-10 shrink-0 items-center justify-center rounded-[11px]", tiles[tint])}>
      {children}
    </span>
  );
}

/**
 * Landing / Feature: icon tile, title and one line.
 * Card style lifts 4 px on hover while the elevated fill, strong border and shadow fade in (opacity only); Plain has no box.
 */
export function Feature({
  tint,
  icon,
  title,
  body,
  variant = "card",
  className,
}: {
  tint: Tint;
  icon: ReactNode;
  title: string;
  body: string;
  variant?: "card" | "plain";
  className?: string;
}) {
  return (
    <div
      className={cn(
        "flex h-full flex-col items-start gap-5",
        variant === "card" &&
          [
          "relative isolate rounded-[24px] border border-line bg-card p-6 md:p-7",
          // Lift 4 px on the smooth spring; the elevated fill, strong border and shadow are layers that fade in.
          "transition-[translate] duration-[510ms] ease-spring hover:-translate-y-1 motion-reduce:transition-none motion-reduce:hover:translate-y-0",
          "before:absolute before:-inset-px before:-z-10 before:rounded-[24px] before:border before:border-line-strong before:bg-elevated before:opacity-0 before:transition-opacity before:duration-[380ms] before:ease-snappy before:content-[''] hover:before:opacity-100",
          "after:absolute after:inset-0 after:-z-20 after:rounded-[24px] after:shadow-[0_16px_32px_-12px_rgba(0,0,0,0.45)] after:opacity-0 after:transition-opacity after:duration-[380ms] after:ease-snappy after:content-[''] hover:after:opacity-100",
          ].join(" "),
        className,
      )}
    >
      <IconTile tint={tint}>{icon}</IconTile>
      <div className="flex flex-col gap-1.5">
        <h3 className="type-card-title text-fg">{title}</h3>
        <p className="type-card-body text-fg-2">{body}</p>
      </div>
    </div>
  );
}
