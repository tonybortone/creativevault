import { Droplet, Link, MessageCircle, PanelsTopLeft, Play, Shapes, Type } from "lucide-react";
import type { ComponentType } from "react";
import { cn } from "@/lib/cn";

export type Kind = "animation" | "colour" | "section" | "font" | "icon" | "link" | "post";

const KINDS: Record<Kind, { label: string; Icon: ComponentType<{ size?: number; strokeWidth?: number }>; className: string }> = {
  animation: { label: "Animation", Icon: Play, className: "bg-purple-tint text-purple-text" },
  colour: { label: "Colour", Icon: Droplet, className: "bg-pink-tint text-pink-text" },
  section: { label: "Section", Icon: PanelsTopLeft, className: "bg-blue-tint text-blue-text" },
  font: { label: "Font", Icon: Type, className: "bg-indigo-tint text-indigo-text" },
  icon: { label: "Icon", Icon: Shapes, className: "bg-orange-tint text-orange-text" },
  link: { label: "Link", Icon: Link, className: "bg-teal-tint text-teal-text" },
  post: { label: "Post", Icon: MessageCircle, className: "bg-yellow-tint text-yellow-text" },
};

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
