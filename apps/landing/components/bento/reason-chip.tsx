import { CodeXml, Copy, ScanText, StickyNote, Type, type LucideIcon } from "lucide-react";
import { cn } from "@/lib/cn";

/**
 * Why a save matched, as the app says it: a copy of ReasonChip.swift value for value (22 px capsule, hairline,
 * page surface, 6 px gap; a 10 px colour dot for a colour, otherwise a 10 px symbol in the tertiary text colour;
 * the label 12 px medium with tabular digits). The label is SearchReason.label from the real search.
 */
const SYMBOLS: Array<[prefix: string, icon: LucideIcon]> = [
  ["font", Type],
  ["text in image", ScanText],
  ["in code", CodeXml],
  ["in note", StickyNote],
  ["looks alike", Copy],
];

export function ReasonChip({ label, hex, className }: { label: string; hex?: string | null; className?: string }) {
  const Icon = SYMBOLS.find(([prefix]) => label.startsWith(prefix))?.[1];
  return (
    <span
      className={cn(
        "inline-flex h-[22px] items-center gap-1.5 whitespace-nowrap rounded-pill border border-hairline bg-[var(--cv-surface-page)] px-2",
        className,
      )}
    >
      {hex ? (
        <span className="size-2.5 shrink-0 rounded-full shadow-[inset_0_0_0_0.5px_var(--cv-line-strong)]" style={{ background: hex }} />
      ) : Icon ? (
        <Icon size={10} strokeWidth={2.5} className="shrink-0 text-fg-3" />
      ) : null}
      <span className="text-[12px] font-medium leading-4 tabular-nums text-fg-2">{label}</span>
    </span>
  );
}
