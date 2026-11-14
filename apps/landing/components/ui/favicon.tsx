import { cn } from "@/lib/cn";

export type FaviconName =
  | "linear"
  | "stripe"
  | "framer"
  | "vercel"
  | "arc"
  | "raycast"
  | "arena"
  | "substack"
  | "x"
  | "instagram"
  | "youtube"
  | "threads"
  | "linkedin"
  | "tiktok"
  | "claude"
  | "chatgpt"
  | "gemini"
  | "cursor";

/** A real site or app favicon from Figma (Favicon component), decorative by default. */
export function Favicon({
  name,
  size,
  radius,
  className,
  alt = "",
}: {
  name: FaviconName;
  size: number;
  radius?: number;
  className?: string;
  alt?: string;
}) {
  return (
    <img
      src={`/images/fav/${name}.webp`}
      alt={alt}
      aria-hidden={alt ? undefined : true}
      width={size}
      height={size}
      loading="lazy"
      decoding="async"
      className={cn("block shrink-0 bg-white object-cover", className)}
      style={{ width: size, height: size, borderRadius: radius ?? size * 0.22 }}
    />
  );
}
