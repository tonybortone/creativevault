import { FAVICON_SLOT, isCleared } from "@/lib/content";
import { cn } from "@/lib/cn";

/**
 * Favicons the page may show. Each one passes the clearance gate in lib/content.ts (FAVICON_SLOT): an uncleared
 * favicon renders nothing. The third party names leave with their sections in work item L7; the DesignCheer
 * favicon joins in L3, when the capture adds its file.
 */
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

/** A real site or app favicon, decorative by default. Without `size`, `className` sizes it. */
export function Favicon({
  name,
  size,
  radius,
  className,
  alt = "",
}: {
  name: FaviconName;
  size?: number;
  radius?: number;
  className?: string;
  alt?: string;
}) {
  if (!isCleared(FAVICON_SLOT[name])) return null;
  return (
    <img
      src={`/images/fav/${name}.webp`}
      alt={alt}
      aria-hidden={alt ? undefined : true}
      width={size ?? 64}
      height={size ?? 64}
      loading="lazy"
      decoding="async"
      className={cn("block shrink-0 bg-white object-cover", className)}
      style={size ? { width: size, height: size, borderRadius: radius ?? size * 0.22 } : radius ? { borderRadius: radius } : undefined}
    />
  );
}
