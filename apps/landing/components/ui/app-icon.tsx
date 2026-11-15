import { cn } from "@/lib/cn";

const TILE = { fill: "var(--cv-surface-inverse)" };
const INK = { fill: "var(--cv-text-on-inverse)" };

/**
 * The CreativeVault app icon, "Kept card": a save with a second save behind it and a bookmark
 * in its top edge. The shapes of packages/tokens/assets/icon/icon-compact.svg (824 unit tile,
 * from geometry.json); test/landing.test.mjs keeps them equal. The tile takes the inverse surface,
 * so on this dark page it is the white icon with a black glyph.
 * `size` is in pixels, or any CSS length (for drawings that scale, like `calc(var(--u) * 18)`).
 */
export function AppIcon({ size = 28, className }: { size?: number | string; className?: string }) {
  return (
    <svg
      aria-hidden="true"
      focusable="false"
      viewBox="0 0 824 824"
      className={cn("inline-block shrink-0", className)}
      style={{ width: size, height: size }}
    >
      <rect width="824" height="824" rx="185.4" style={TILE} />
      <rect x="226" y="180" width="420" height="516" rx="110" style={INK} />
      <rect x="208" y="158" width="360" height="456" rx="80" strokeWidth="60" style={{ fill: TILE.fill, stroke: INK.fill }} />
      <path d="M384.4 128L492.4 128L492.4 349.79A12 12 0 0 1 472.08 358.43L443.39 330.81A7.2 7.2 0 0 0 433.41 330.81L404.72 358.43A12 12 0 0 1 384.4 349.79Z" style={INK} />
    </svg>
  );
}
