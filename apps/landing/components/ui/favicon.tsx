import { cn } from "@/lib/cn";

/**
 * Favicons the page shows: the AI apps in the hero pill. Site favicons come with each save from the capture (L3).
 */
export type FaviconName = "claude" | "chatgpt" | "gemini" | "cursor";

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
