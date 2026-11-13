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
 * Card style lifts 4 px on hover with the elevated fill and a strong border; Plain has no box.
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
          "rounded-[24px] border border-line bg-card p-6 transition-[background-color,border-color,transform,box-shadow] duration-500 ease-spring hover:-translate-y-1 hover:border-line-strong hover:bg-elevated hover:shadow-[0_16px_32px_-12px_rgba(0,0,0,0.45)] motion-reduce:hover:translate-y-0 md:p-7",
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
