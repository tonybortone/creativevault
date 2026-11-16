import type { ReactNode } from "react";
import { SLOTS, isCleared, type SlotId } from "@/lib/content";

/**
 * Shows its children only when the slot is cleared (lib/content.ts). Otherwise the fallback: nothing in a build
 * (the parent keeps its size), and a dashed placeholder under `next dev` so the gap is easy to see.
 */
export function ContentSlot({ id, children }: { id: SlotId; children?: ReactNode }) {
  if (isCleared(id)) return <>{children}</>;
  if (process.env.NODE_ENV !== "development") return null;
  const slot = SLOTS[id];
  const message =
    slot.status === "needs-permission"
      ? `Placeholder: needs written permission${slot.who ? ` from ${slot.who}` : ""} for ${slot.what}`
      : `Placeholder: ${slot.short ?? `waiting for the founder on ${slot.what}`}`;
  return (
    <span
      aria-hidden="true"
      className="absolute inset-3 flex items-center justify-center overflow-hidden rounded-[12px] border border-dashed border-line-strong p-2 text-center type-caption text-fg-3"
    >
      {message}
    </span>
  );
}
