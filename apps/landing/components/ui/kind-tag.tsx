import { Droplet, ImageIcon, Link, MessageCircle, PanelsTopLeft, Play, Shapes, Type } from "lucide-react";
import type { ComponentType, ReactNode } from "react";
import { cn } from "@/lib/cn";

export type Kind = "animation" | "colour" | "section" | "font" | "image" | "icon" | "link" | "post";

type KindStyle = { label: string; Icon: ComponentType<{ size?: number; strokeWidth?: number }>; accent: string };

/**
 * The app's kinds: its names (SaveKind.displayName) and tones (KindStyle.swift). Image is green, as in the app.
 */
const KINDS: Record<Kind, KindStyle> = {
  animation: { label: "Animation", Icon: Play, accent: "text-purple-text" },
  colour: { label: "Colour", Icon: Droplet, accent: "text-pink-text" },
  section: { label: "Section", Icon: PanelsTopLeft, accent: "text-blue-text" },
  font: { label: "Font", Icon: Type, accent: "text-indigo-text" },
  image: { label: "Image", Icon: ImageIcon, accent: "text-green-text" },
  icon: { label: "Icon", Icon: Shapes, accent: "text-orange-text" },
  link: { label: "Link", Icon: Link, accent: "text-teal-text" },
  post: { label: "Post", Icon: MessageCircle, accent: "text-yellow-text" },
};

/** The small raised chip used on save cards, as in the app's library (Collect UI style). */
const chip =
  "inline-flex h-[26px] shrink-0 items-center gap-1.5 rounded-[7px] bg-card px-2 leading-none text-fg-2 " +
  "shadow-[0_0_0_1px_var(--color-line),0_1px_2px_rgba(0,0,0,0.3)]";

/** Kind chip for save cards: the kind's icon in its accent colour, the name in small uppercase mono. */
export function KindChip({ kind, className }: { kind: Kind; className?: string }) {
  const { label, Icon, accent } = KINDS[kind];
  return (
    <span className={cn(chip, "font-mono text-[12px] font-medium uppercase tracking-[-0.01em]", className)}>
      <span aria-hidden="true" className={cn("flex", accent)}>
        <Icon size={12} strokeWidth={2.25} />
      </span>
      {label}
    </span>
  );
}

/** The kind's icon alone, in its accent colour: the rows of the kinds browser lead with it. Decorative. */
export function KindIcon({ kind, size = 16, className }: { kind: Kind; size?: number; className?: string }) {
  const { Icon, accent } = KINDS[kind];
  return (
    <span aria-hidden="true" className={cn("flex shrink-0", accent, className)}>
      <Icon size={size} strokeWidth={2} />
    </span>
  );
}

/** Where a save came from, at the bottom right of a save card, like "Design by" on Collect UI. */
export function SourceChip({ children, className }: { children: ReactNode; className?: string }) {
  return <span className={cn(chip, "min-w-0 pl-1.5 text-[12px]", className)}>{children}</span>;
}
