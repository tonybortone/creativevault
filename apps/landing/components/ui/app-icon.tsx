import { cn } from "@/lib/cn";

/**
 * The CreativeVault app icon: a blue to indigo tile with a white card.
 * Proportions from Figma (card is 45 percent wide, 56 percent tall, corner 25 percent of the tile radius).
 * `size` is in pixels, or any CSS length (for drawings that scale, like `calc(var(--u) * 18)`).
 */
export function AppIcon({ size = 28, className }: { size?: number | string; className?: string }) {
  const at = (k: number) => (typeof size === "number" ? size * k : `calc(${size} * ${k})`);
  return (
    <span
      aria-hidden="true"
      className={cn("relative inline-block shrink-0 overflow-hidden", className)}
      style={{
        width: size,
        height: size,
        borderRadius: at(0.25),
        // Figma gradient: #6CCBFA to #5856D6 at 135 degrees. Brand art, not a UI colour token.
        backgroundImage: "linear-gradient(135deg, #6ccbfa 8.33%, #5856d6 91.67%)",
      }}
    >
      <span
        className="absolute bg-white"
        style={{
          left: at(0.27),
          top: at(0.22),
          width: at(0.45),
          height: at(0.56),
          borderRadius: at(0.09),
        }}
      />
    </span>
  );
}
