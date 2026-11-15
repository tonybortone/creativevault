import { X } from "lucide-react";
import type { Receipt as ReceiptData } from "@/lib/captured";

/**
 * The extension's receipt in its saved state, value for value from styles.ts (.cv-card[data-state="saved"]) as
 * progress.ts saved() builds it, in dark tokens: 20 px corners, 12 px padding and gap, hairline border, page surface,
 * panel shadow. The title row: a 48 px thumbnail (thumbFor rules), "Saved to" and the space, the parts line, and the
 * close mark. The actions row: up to five colour dots.
 * Deviation: the Copy for AI and Open buttons are left out, because a button that does nothing would be a fake
 * control. The close mark is decorative (aria-hidden, not a button).
 * Parts, dots and thumbnails are computed from the real saves by capture/receipt-rules.mjs, never written here.
 */
export function ReceiptBody({ receipt }: { receipt: ReceiptData }) {
  const { thumb } = receipt;
  return (
    <>
      <div className="flex items-center gap-3">
        <span className="flex size-12 shrink-0 items-center justify-center overflow-hidden rounded-[12px] border border-hairline bg-raised">
          {thumb.kind === "colours" ? (
            <span className="grid size-full grid-cols-2 grid-rows-2">
              {thumb.colours.slice(0, 4).map((colour, i) => (
                <span key={`${colour}-${i}`} style={{ background: colour }} />
              ))}
            </span>
          ) : (
            <picture className="block size-full">
              <source type="image/avif" srcSet={`${thumb.src}.avif`} />
              <img
                src={`${thumb.src}.webp`}
                alt=""
                width={96}
                height={96}
                loading="lazy"
                decoding="async"
                className={thumb.kind === "image" && thumb.contain ? "m-auto size-7 object-contain" : "size-full object-cover"}
              />
            </picture>
          )}
        </span>
        <span className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="truncate [font:var(--cv-text-headline)] tracking-[-0.11px] text-fg">Saved to {receipt.space}</span>
          <span className="line-clamp-2 [font:var(--cv-text-caption)] text-fg-3">{receipt.parts.join(" · ")}</span>
        </span>
        <span aria-hidden="true" className="flex size-6 shrink-0 items-center justify-center text-fg-3">
          <X size={12} strokeWidth={2} />
        </span>
      </div>
      <div className="flex items-center gap-2">
        <span className="flex h-3 flex-1 gap-1 pl-1">
          {receipt.swatches.slice(0, 5).map((colour, i) => (
            <span key={`${colour}-${i}`} className="size-3 rounded-full shadow-[inset_0_0_0_1px_var(--cv-line-hairline)]" style={{ background: colour }} />
          ))}
        </span>
      </div>
    </>
  );
}

/** The receipt's shell, without content: what the cards behind the front one show. */
export const RECEIPT_SHELL =
  "flex w-full flex-col gap-3 rounded-[20px] border border-hairline bg-[var(--cv-surface-page)] p-3 shadow-[var(--cv-shadow-panel)]";
