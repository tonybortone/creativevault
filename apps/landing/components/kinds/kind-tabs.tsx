"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { useEffect, useId, useRef, useState, useSyncExternalStore, type KeyboardEvent } from "react";
import { ContentSlot } from "@/components/ui/content-slot";
import { KindChip, KindIcon } from "@/components/ui/kind-tag";
import { LoopVideo } from "@/components/ui/loop-video";
import { Picture } from "@/components/ui/picture";
import { CAPTURED } from "@/lib/captured";
import { cn } from "@/lib/cn";
import { KIND_ROWS, type KindRow } from "@/lib/kinds";
import { duration } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

/**
 * What you can save, as marked.dev's "Browse by what moves": the kinds on the left, one large real preview on the
 * right that changes with the selected row (specs/landing-bento.md 4.1). From 1024 px the list is vertical; below it
 * is a row that scrolls sideways above the panel. Selection by click, tap or keyboard, never by itself: the only
 * thing that moves here is the Sections video. Both arrow pairs work at every width, with Home and End; roving
 * tabIndex. Changing the tab cross fades the media (240 ms) and the text (180 ms), with no travel; with reduced
 * motion both fade in 120 ms. The selected tab carries a 2 px bar in the text colour (under it in the sideways row,
 * at its left edge in the list), so the state never rests on the fill alone; hover never shows the bar. The panel is
 * a tab stop, as the ARIA tabs pattern asks when its content holds nothing focusable.
 */
const WIDE = "(min-width: 1024px)";
const SOFT = [0.22, 1, 0.36, 1] as const;

const noSubscribe = () => () => {};

/**
 * True once the page runs scripts: false in the HTML and while hydrating, true right after. Without JavaScript the
 * tabs would be announced and focused but do nothing, so the tabs semantics and the tablist come only with scripts;
 * the no JavaScript style (app/layout.tsx) hides the tablist and lists every row in a panel as wide as the column.
 */
function useLive() {
  return useSyncExternalStore(noSubscribe, () => true, () => false);
}

function useWide() {
  return useSyncExternalStore(
    (onChange) => {
      const query = window.matchMedia(WIDE);
      query.addEventListener("change", onChange);
      return () => query.removeEventListener("change", onChange);
    },
    () => window.matchMedia(WIDE).matches,
    () => false,
  );
}


function Media({ row }: { row: KindRow }) {
  if (!CAPTURED) return <ContentSlot />;
  if (row.media.type === "video") {
    return (
      <>
        <p className="sr-only">{row.media.label}</p>
        <LoopVideo name={row.media.name} width={1440} height={900} className="size-full" />
      </>
    );
  }
  return (
    <Picture
      name={`real/${row.media.name}`}
      alt={CAPTURED.alt[row.id] ?? ""}
      width={1440}
      height={900}
      hasHalf
      sizes="(min-width: 1024px) 800px, 100vw"
      className="size-full"
    />
  );
}

export function KindTabs() {
  const [selected, setSelected] = useState(0);
  const wide = useWide();
  const live = useLive();
  const reduce = useReducedMotionLive();
  const list = useRef<HTMLDivElement>(null);
  const base = useId();
  const row = KIND_ROWS[selected];

  const choose = (i: number, focus = false) => {
    setSelected(i);
    if (focus) document.getElementById(`${base}-tab-${i}`)?.focus();
  };

  // A sideways row keeps the selected tab in view without moving the page.
  useEffect(() => {
    const el = list.current;
    const tab = document.getElementById(`${base}-tab-${selected}`);
    if (!el || !tab || el.scrollWidth <= el.clientWidth) return;
    el.scrollTo({ left: tab.offsetLeft - (el.clientWidth - tab.clientWidth) / 2, behavior: reduce ? "auto" : "smooth" });
  }, [selected, base, reduce]);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const last = KIND_ROWS.length - 1;
    const keys: Record<string, number> = {
      ArrowUp: selected === 0 ? last : selected - 1,
      ArrowLeft: selected === 0 ? last : selected - 1,
      ArrowDown: selected === last ? 0 : selected + 1,
      ArrowRight: selected === last ? 0 : selected + 1,
      Home: 0,
      End: last,
    };
    if (e.key in keys) {
      e.preventDefault();
      choose(keys[e.key], true);
    }
  };

  const fade = (ms: number) => ({ duration: reduce ? duration.instant : ms / 1000, ease: SOFT });

  return (
    <div data-kinds="" className="grid w-full gap-4 lg:grid-cols-[280px_1fr]">
      {/* Below 1024 px the row scrolls sideways; 4 px above and below keep the focus ring (2 px, offset 2) unclipped. */}
      <div
        ref={list}
        data-needs-js=""
        role={live ? "tablist" : undefined}
        aria-label="Kinds of saves"
        aria-orientation={live ? (wide ? "vertical" : "horizontal") : undefined}
        onKeyDown={onKeyDown}
        className="no-scrollbar -mx-5 -my-1 flex gap-1 overflow-x-auto px-5 py-1 md:-mx-10 md:px-10 lg:mx-0 lg:my-0 lg:flex-col lg:overflow-visible lg:px-0 lg:py-0"
      >
        {KIND_ROWS.map((r, i) => {
          const active = i === selected;
          return (
            <button
              key={r.id}
              id={`${base}-tab-${i}`}
              type="button"
              role={live ? "tab" : undefined}
              aria-selected={live ? active : undefined}
              aria-controls={live ? `${base}-panel` : undefined}
              tabIndex={live ? (active ? 0 : -1) : undefined}
              onClick={() => choose(i)}
              className={cn(
                "relative flex min-h-11 shrink-0 items-center gap-2.5 whitespace-nowrap rounded-[12px] px-3 text-left type-label transition-colors duration-[380ms] ease-snappy",
                active
                  ? "bg-elevated text-fg before:absolute before:bottom-0 before:left-3 before:right-3 before:h-0.5 before:rounded-full before:bg-fg before:content-[''] lg:before:bottom-2.5 lg:before:left-0 lg:before:right-auto lg:before:top-2.5 lg:before:h-auto lg:before:w-0.5"
                  : "text-fg-2 hover:text-fg focus-visible:text-fg",
              )}
            >
              <KindIcon kind={r.kind} />
              {r.label}
            </button>
          );
        })}
      </div>

      <div
        id={`${base}-panel`}
        role={live ? "tabpanel" : undefined}
        aria-labelledby={live ? `${base}-tab-${selected}` : undefined}
        tabIndex={live ? 0 : undefined}
        className="rounded-[28px] border border-line bg-card p-2"
      >
        <div className="relative aspect-[16/10] overflow-hidden rounded-[20px] bg-elevated/55">
          <AnimatePresence initial={false} mode="popLayout">
            <m.div
              key={row.id}
              className="absolute inset-0"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1, transition: fade(240) }}
              exit={{ opacity: 0, transition: fade(240) }}
            >
              <Media row={row} />
            </m.div>
          </AnimatePresence>
        </div>
        <div className="flex items-end justify-between gap-4 px-5 pb-5 pt-4 md:px-6 md:pb-6">
          {/*
           * One grid cell holds the shown caption over every row's title and line, set invisible, so the cell is as
           * tall as the longest row at every width and nothing below moves when the tab changes. Invisible text is
           * out of the accessibility tree. Without JavaScript the layout's noscript style shows them as a list.
           */}
          <div data-kind-captions="" className="relative grid flex-1">
            {KIND_ROWS.map((r) => (
              <div key={r.id} data-kind-sizer="" className="invisible col-start-1 row-start-1 flex flex-col gap-2">
                <p className="type-card-title text-fg">{r.title}</p>
                <p className="type-card-body max-w-[52ch] text-pretty text-fg-2">{r.line}</p>
              </div>
            ))}
            <AnimatePresence initial={false} mode="popLayout">
              <m.div
                key={row.id}
                data-kind-caption=""
                className="col-start-1 row-start-1 flex flex-col gap-2 self-start"
                initial={{ opacity: 0 }}
                animate={{ opacity: 1, transition: fade(180) }}
                exit={{ opacity: 0, transition: fade(180) }}
              >
                <h3 className="type-card-title text-fg">{row.title}</h3>
                <p className="type-card-body max-w-[52ch] text-pretty text-fg-2">{row.line}</p>
              </m.div>
            </AnimatePresence>
          </div>
          <span data-needs-js="" className="hidden shrink-0 md:block">
            <KindChip kind={row.kind} />
          </span>
        </div>
      </div>
    </div>
  );
}
