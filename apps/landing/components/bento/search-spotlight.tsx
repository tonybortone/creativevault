"use client";

import { Search } from "lucide-react";
import type { ReactNode } from "react";
import { useLoop } from "@/components/motion/use-loop";
import { ContentSlot } from "@/components/ui/content-slot";
import { CAPTURED, type Captured, type SearchStep } from "@/lib/captured";
import { cn } from "@/lib/cn";
import { BentoCard } from "./bento-card";
import { ReasonChip } from "./reason-chip";
import { searchLoop, searchLoopReduced } from "./loops";

/**
 * Card A: Find it by colour, font or words. A hex code, a font and words from a picture type themselves into a
 * copy of the app's ⌘K field, and every save the real search returned lights up with the app's reason chip.
 * Everything comes from lib/captured.json (the real search on the real saves); nothing says by hand what lights.
 *
 * The field copies the top bar of CommandPalette.swift at 0.85 scale: 17 px corners, hairline, the page surface,
 * 17 px padding, 10 px gap, the magnifier or a colour dot, the 15 px query and the esc key (Kbd). Deviation: the app
 * shows no shadow under its field because it floats over a dimmed window; here the shadow lifts it off the saves.
 * Deviation: the app updates its results at every keystroke; the card lights only the final results.
 */
const PLACEHOLDER = "Search saves, sites, colours, fonts and text";

/** "a, b and c". */
const list = (items: string[]) => (items.length < 2 ? items.join("") : `${items.slice(0, -1).join(", ")} and ${items.at(-1)}`);

/** One sentence for screen readers, from the same data the loop plays. */
export function searchSentence(steps: SearchStep[]): string {
  const how = ["by colour", "by font", "by the words in their pictures"];
  const found = steps.map((step, s) => {
    const titles = step.lit.map((id) => step.hits.find((h) => h.id === id)?.title ?? "").filter(Boolean);
    return `${step.query} finds ${list(titles)} ${how[s] ?? ""}`.trim();
  });
  return `Example: searching ${found.join("; ")}.`;
}

function Spotlight({ data }: { data: Captured }) {
  const { steps, grid, phone } = data.search;
  const first = steps[0];
  const ref = useLoop<HTMLDivElement>(
    { full: (root) => searchLoop(root, steps), reduced: (root) => searchLoopReduced(root, steps) },
    { hold: true },
  );
  const hexes = [...new Set(steps.flatMap((step) => step.icon.map(([, hex]) => hex).filter((hex): hex is string => Boolean(hex))))];
  const restIcon = first?.icon.at(-1)?.[1] ?? null;
  const target = (id: string) => data.saves.find((save) => save.id === id)?.target ?? id;

  return (
    <div ref={ref} data-demo="search" className="absolute inset-0">
      {/* The field. Drawn as the rest frame: step 1 typed, its icon shown. */}
      <div className="absolute left-1/2 top-4 z-20 flex h-11 w-[calc(100%-32px)] -translate-x-1/2 items-center gap-[10px] rounded-[17px] border border-hairline bg-[var(--cv-surface-page)] px-[17px] shadow-[0_18px_36px_-14px_rgba(0,0,0,0.75)] md:w-[min(86%,490px)]">
        <span className="relative size-[15px] shrink-0">
          <Search
            data-demo-part="icon"
            data-hex=""
            size={15}
            strokeWidth={2.25}
            className={cn("absolute inset-0 text-fg-2", restIcon && "opacity-0")}
          />
          {hexes.map((hex) => (
            <span
              key={hex}
              data-demo-part="icon"
              data-hex={hex}
              className={cn("absolute inset-0 rounded-full shadow-[inset_0_0_0_0.5px_var(--cv-line-strong)]", restIcon !== hex && "opacity-0")}
              style={{ background: hex }}
            />
          ))}
        </span>
        <span className="relative flex h-full min-w-0 flex-1 items-center overflow-hidden text-[15px]">
          <span data-demo-part="placeholder" className="absolute inset-y-0 left-0 flex items-center truncate text-fg-3 opacity-0">
            {PLACEHOLDER}
          </span>
          <span className="relative flex items-center">
            <span data-demo-part="query-select" className="absolute -inset-x-0.5 -inset-y-0.5 rounded-[3px] bg-[var(--cv-accent-blue-soft)] opacity-0" />
            <span data-demo-part="query" className="relative whitespace-pre text-fg">
              {first?.query}
            </span>
            <span className="demo-caret ml-px h-[18px] w-[1.5px] shrink-0 bg-fg" />
          </span>
          {steps.map((step, s) => (
            <span key={step.query} data-demo-part="query-full" data-step={s} className="absolute inset-y-0 left-0 flex items-center whitespace-pre text-fg opacity-0">
              {step.query}
            </span>
          ))}
        </span>
        <span className="shrink-0 rounded-[4px] border border-hairline bg-raised px-1 text-[11px] font-medium leading-4 text-fg-3">esc</span>
      </div>

      {/* Six real saves; on phones four. Each is a tiny blurred copy under the sharp one: lighting up is opacity. */}
      <div className="bento-bleed absolute inset-x-0 bottom-0 top-[72px]">
        <div className="mx-auto grid w-[314px] grid-cols-2 gap-[10px] md:w-[476px] md:grid-cols-3">
          {grid.map((id) => {
            const lit = first?.lit.includes(id) ?? false;
            const name = target(id);
            return (
              <div
                key={id}
                data-demo-part="thumb"
                data-id={id}
                className={cn(
                  "relative h-[95px] w-[152px] overflow-hidden rounded-[10px] bg-raised",
                  !phone.includes(id) && "hidden md:block",
                  // The rest frame holds a lit thumbnail 4 percent larger (loops.ts). Only when motion is allowed:
                  // the reduced loop has no scale, so its rest frame is flat. The loop's transform track overrides this.
                  lit && "motion-safe:[transform:scale(1.04)]",
                )}
              >
                <img
                  data-demo-part="tiny"
                  src={`/images/real/thumb-${name}-tiny.webp`}
                  alt=""
                  width={40}
                  height={25}
                  className="absolute inset-0 size-full object-cover"
                  style={{ opacity: lit ? 0 : 0.45 }}
                />
                <picture data-demo-part="sharp" className="absolute inset-0 block" style={{ opacity: lit ? 1 : 0 }}>
                  <source type="image/avif" srcSet={`/images/real/thumb-${name}.avif`} />
                  <img src={`/images/real/thumb-${name}.webp`} alt="" width={320} height={200} loading="lazy" decoding="async" className="size-full object-cover" />
                </picture>
                {steps.map((step, s) => {
                  const hit = step.lit.includes(id) ? step.hits.find((h) => h.id === id) : undefined;
                  if (!hit?.reason) return null;
                  return (
                    <span
                      key={step.query}
                      data-demo-part="chip"
                      data-step={s}
                      className="absolute right-1.5 top-1.5 z-10"
                      style={{ opacity: s === 0 ? 1 : 0 }}
                    >
                      <ReasonChip label={hit.reason} hex={hit.hex} />
                    </span>
                  );
                })}
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}

/**
 * Card A, whole: the spotlight once the capture exists, the empty stage (or the dev placeholder) before, and the
 * screen reader sentence built from the same data. A client component, so the sentence and the loop share one module.
 */
export function SearchCard({ title, line, span, tag }: { title: string; line: string; span?: string; tag?: ReactNode }) {
  return (
    <BentoCard
      size="wide"
      span={span}
      title={title}
      line={line}
      tag={tag}
      srOnly={CAPTURED ? searchSentence(CAPTURED.search.steps) : undefined}
      visual={CAPTURED ? <Spotlight data={CAPTURED} /> : <ContentSlot id="capture.pending" />}
    />
  );
}
