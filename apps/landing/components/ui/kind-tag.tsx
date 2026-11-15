import { Droplet, Link, MessageCircle, PanelsTopLeft, Play, Shapes, Type } from "lucide-react";
import type { ComponentType, ReactNode } from "react";
import { cn } from "@/lib/cn";

export type Kind = "animation" | "colour" | "section" | "font" | "icon" | "link" | "post";

type KindStyle = { label: string; Icon: ComponentType<{ size?: number; strokeWidth?: number }>; className: string; accent: string };

const KINDS: Record<Kind, KindStyle> = {
  animation: { label: "Animation", Icon: Play, className: "bg-purple-tint text-purple-text", accent: "text-purple-text" },
  colour: { label: "Colour", Icon: Droplet, className: "bg-pink-tint text-pink-text", accent: "text-pink-text" },
  section: { label: "Section", Icon: PanelsTopLeft, className: "bg-blue-tint text-blue-text", accent: "text-blue-text" },
  font: { label: "Font", Icon: Type, className: "bg-indigo-tint text-indigo-text", accent: "text-indigo-text" },
  icon: { label: "Icon", Icon: Shapes, className: "bg-orange-tint text-orange-text", accent: "text-orange-text" },
  link: { label: "Link", Icon: Link, className: "bg-teal-tint text-teal-text", accent: "text-teal-text" },
  post: { label: "Post", Icon: MessageCircle, className: "bg-yellow-tint text-yellow-text", accent: "text-yellow-text" },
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

/** Kind tag: tint fill, accent text and icon (Figma: Kind tag). The text colours pass AA in light and dark. */
export function KindTag({ kind, size = "md" }: { kind: Kind; size?: "md" | "lg" }) {
  const { label, Icon, className } = KINDS[kind];
  return (
    <span
      className={cn(
        "inline-flex w-fit items-center gap-1.5 rounded-[10px] px-2.5 py-1.5",
        size === "lg" ? "type-label md:text-[15px]" : "type-caption md:type-label",
        className,
      )}
    >
      <span aria-hidden="true" className="flex">
        <Icon size={size === "lg" ? 15 : 14} strokeWidth={2} />
      </span>
      {label}
    </span>
  );
}
