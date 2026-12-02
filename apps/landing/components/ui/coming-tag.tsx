import { cn } from "@/lib/cn";
import { comingLabel, type FeatureId } from "@/lib/features";

/**
 * A small quiet tag for a feature that is not in the current version yet ("Coming in" and its version, or "Coming soon"
 * while no version is chosen), read from the feature status list in lib/features.ts. It renders nothing once the feature
 * ships.
 */
export function ComingTag({ feature, className }: { feature: FeatureId; className?: string }) {
  const label = comingLabel(feature);
  if (!label) return null;
  return (
    <span
      className={cn(
        "inline-flex h-[26px] w-fit shrink-0 items-center rounded-[7px] border border-line-strong px-2 font-mono text-[12px] font-medium uppercase leading-none tracking-[-0.01em] text-fg-2",
        className,
      )}
    >
      {label}
    </span>
  );
}
