/**
 * Stands in for real captured media until the capture (work item L3) has run: nothing in a build (the parent keeps
 * its size), and a dashed placeholder under `next dev` so the gap is easy to see.
 */
export function ContentSlot() {
  if (process.env.NODE_ENV !== "development") return null;
  return (
    <span
      aria-hidden="true"
      className="absolute inset-3 flex items-center justify-center overflow-hidden rounded-[12px] border border-dashed border-line-strong p-2 text-center type-caption text-fg-3"
    >
      Placeholder: the real capture (L3)
    </span>
  );
}
