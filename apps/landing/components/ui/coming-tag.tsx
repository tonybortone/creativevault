import { cn } from "@/lib/cn";
import { FEATURES, comingLabel, type FeatureId } from "@/lib/features";

/**
 * A small quiet tag for a feature that is not in the current version yet ("Coming in" and its version, or "Coming soon"
 * while no version is chosen), read from the feature status list in lib/features.ts. It renders nothing once the feature
 * ships. `features` names several features that ship together; the label comes from the first, and in development
 * a check fails if they do not share one release.
 */
export function ComingTag({ feature, features, className }: { feature?: FeatureId; features?: FeatureId[]; className?: string }) {
  const ids = features ?? (feature ? [feature] : []);
  if (process.env.NODE_ENV === "development" && ids.some((id) => FEATURES[id].release !== FEATURES[ids[0]].release)) {
    throw new Error(`ComingTag: ${ids.join(", ")} do not share one release in lib/features.ts`);
  }
  const label = ids.length ? comingLabel(ids[0]) : null;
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
