"use client";

import type { CSSProperties, ReactNode } from "react";
import { useLoop } from "@/components/motion/use-loop";
import { ContentSlot } from "@/components/ui/content-slot";
import { CAPTURED, type Receipt } from "@/lib/captured";
import { BentoCard } from "./bento-card";
import { POSITIONS, arrivalsLoop, arrivalsLoopReduced } from "./loops";
import { RECEIPT_SHELL, ReceiptBody } from "./receipt";

/**
 * Card B: Save from any page. Real receipts land one after another on a stack, as the extension shows them after a
 * save. The stack is a preserve-3d context and every position has a translateZ, so the front receipt always paints
 * on top; nothing on the stack element itself flattens it (no opacity, filter or overflow there).
 * The HTML is the rest frame: save 1 in front, saves 5 and 4 behind.
 */
const KIND_NAMES: Record<string, string> = {
  section: "a section",
  colours: "a colour palette",
  colour: "a colour palette",
  font: "fonts",
  fonts: "fonts",
  motion: "an animation",
  animation: "an animation",
  icon: "an icon",
  image: "an image",
  link: "a link",
};

/** One sentence for screen readers, from the same data the loop plays: each save's kind and the site it came from. */
export function arrivalsSentence(receipts: Receipt[], saveOf: (target: string) => { kind: string; domain: string } | undefined): string {
  const things = receipts.map((r) => {
    const save = saveOf(r.target);
    return `${KIND_NAMES[save?.kind ?? ""] ?? "a save"}${save?.domain ? ` from ${save.domain}` : ""}`;
  });
  const listed = things.length < 2 ? things.join("") : `${things.slice(0, -1).join(", ")} and ${things.at(-1)}`;
  return `Example: ${listed}, each saved to a space with what it holds.`;
}

/** Where each receipt rests in the HTML: the first in front, the last two behind it, the others out of sight. */
function restStyle(i: number, n: number): CSSProperties {
  const at = i === 0 ? POSITIONS.front : i === n - 1 ? POSITIONS.second : i === n - 2 ? POSITIONS.third : POSITIONS.out;
  return { transform: at.transform, opacity: at.opacity };
}

function Stack({ receipts }: { receipts: Receipt[] }) {
  const ref = useLoop<HTMLDivElement>({ full: arrivalsLoop, reduced: arrivalsLoopReduced }, { hold: true });
  const n = receipts.length;
  return (
    <div ref={ref} data-demo="arrivals" className="absolute inset-0">
      <div className="absolute inset-x-0 top-[56px] flex justify-center px-3">
        <div data-demo-part="stack" className="relative h-[110px] w-[min(100%,340px)] [transform-style:preserve-3d]">
          {receipts.map((receipt, i) => (
            <div key={receipt.target} data-demo-part="receipt" className={`absolute inset-x-0 top-0 ${RECEIPT_SHELL}`} style={restStyle(i, n)}>
              <div data-demo-part="receipt-content" className="flex flex-col gap-3" style={{ opacity: i === 0 ? 1 : 0 }}>
                <ReceiptBody receipt={receipt} />
              </div>
            </div>
          ))}
          {/* Reduced motion: two still shells behind, and the receipts' contents cross fading in front. */}
          <div data-demo-part="reduced-layer" className="absolute inset-0 opacity-0">
            <div className={`absolute inset-x-0 top-0 h-full ${RECEIPT_SHELL}`} style={{ transform: POSITIONS.third.transform, opacity: POSITIONS.third.opacity }} />
            <div className={`absolute inset-x-0 top-0 h-full ${RECEIPT_SHELL}`} style={{ transform: POSITIONS.second.transform, opacity: POSITIONS.second.opacity }} />
            <div className={`absolute inset-x-0 top-0 ${RECEIPT_SHELL}`}>
              <div className="grid">
                {receipts.map((receipt, i) => (
                  <div key={receipt.target} data-demo-part="reduced-content" className="col-start-1 row-start-1 flex flex-col gap-3" style={{ opacity: i === 0 ? 1 : 0 }}>
                    <ReceiptBody receipt={receipt} />
                  </div>
                ))}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

/** Card B, whole: the stack once the capture exists, the empty stage (or the dev placeholder) before. */
export function ArrivalsCard({ title, line, span, tag }: { title: string; line: string; span?: string; tag?: ReactNode }) {
  const saveOf = (target: string) => CAPTURED?.saves.find((save) => save.target === target);
  return (
    <BentoCard
      size="wide"
      span={span}
      title={title}
      line={line}
      tag={tag}
      srOnly={CAPTURED ? arrivalsSentence(CAPTURED.receipts, saveOf) : undefined}
      visual={CAPTURED ? <Stack receipts={CAPTURED.receipts} /> : <ContentSlot />}
    />
  );
}
