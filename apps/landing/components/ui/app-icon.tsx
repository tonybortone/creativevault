import { cn } from "@/lib/cn";

/**
 * The CreativeVault app icon: a blue to indigo tile with a white card.
 * Proportions from Figma (card is 45 percent wide, 56 percent tall, corner 25 percent of the tile radius).
 */
export function AppIcon({ size = 28, className }: { size?: number; className?: string }) {
  const radius = size * 0.25;
  return (
    <span
      aria-hidden="true"
      className={cn("relative inline-block shrink-0 overflow-hidden", className)}
      style={{
        width: size,
        height: size,
        borderRadius: radius,
        // Figma gradient: #6CCBFA to #5856D6 at 135 degrees. Brand art, not a UI colour token.
        backgroundImage: "linear-gradient(135deg, #6ccbfa 8.33%, #5856d6 91.67%)",
      }}
    >
      <span
        className="absolute bg-white"
        style={{
          left: size * 0.27,
          top: size * 0.22,
          width: size * 0.45,
          height: size * 0.56,
          borderRadius: size * 0.09,
        }}
      />
    </span>
  );
}
