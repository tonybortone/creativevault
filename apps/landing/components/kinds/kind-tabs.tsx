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
import { isCleared } from "@/lib/content";
import { KIND_ROWS, type KindRow } from "@/lib/kinds";
import { duration } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

/**
 * What you can save, as marked.dev's "Browse by what moves": the kinds on the left, one large real preview on the
 * right that changes with the selected row (specs/landing-bento.md 4.1). From 1024 px the list is vertical; below it
 * is a row that scrolls sideways above the panel. Selection by click, tap or keyboard, never by itself: the only
 * thing that moves here is the Sections video. Both arrow pairs work at every width, with Home and End; roving
 * tabIndex. Changing the tab cross fades the media (240 ms) and the text (180 ms), with no travel; with reduced
 * motion both fade in 120 ms.
 */
const WIDE = "(min-width: 1024px)";
const SOFT = [0.22, 1, 0.36, 1] as const;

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

const ROWS = KIND_ROWS.filter((row) => !row.slot || isCleared(row.slot));

function Media({ row }: { row: KindRow }) {
  if (!CAPTURED) return <ContentSlot id="capture.pending" />;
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
  const reduce = useReducedMotionLive();
  const list = useRef<HTMLDivElement>(null);
  const base = useId();
  const row = ROWS[selected];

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
    const last = ROWS.length - 1;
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
    <div className="grid w-full gap-4 lg:grid-cols-[280px_1fr]">
      {/* Below 1024 px the row scrolls sideways; 4 px above and below keep the focus ring (2 px, offset 2) unclipped. */}
      <div
        ref={list}
        role="tablist"
        aria-label="Kinds of saves"
        aria-orientation={wide ? "vertical" : "horizontal"}
        onKeyDown={onKeyDown}
        className="no-scrollbar -mx-5 -my-1 flex gap-1 overflow-x-auto px-5 py-1 md:-mx-10 md:px-10 lg:mx-0 lg:my-0 lg:flex-col lg:overflow-visible lg:px-0 lg:py-0"
      >
        {ROWS.map((r, i) => {
          const active = i === selected;
          return (
            <button
              key={r.id}
              id={`${base}-tab-${i}`}
              type="button"
              role="tab"
              aria-selected={active}
              aria-controls={`${base}-panel`}
              tabIndex={active ? 0 : -1}
              onClick={() => choose(i)}
              className={cn(
                "flex min-h-11 shrink-0 items-center gap-2.5 whitespace-nowrap rounded-[12px] px-3 text-left type-label transition-colors duration-[380ms] ease-snappy",
                active ? "bg-elevated text-fg" : "text-fg-2 hover:text-fg focus-visible:text-fg",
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
        role="tabpanel"
        aria-labelledby={`${base}-tab-${selected}`}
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
          <AnimatePresence initial={false} mode="popLayout">
            <m.div
              key={row.id}
              className="flex flex-col gap-2"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1, transition: fade(180) }}
              exit={{ opacity: 0, transition: fade(180) }}
            >
              <h3 className="type-card-title text-fg">{row.title}</h3>
              <p className="type-card-body max-w-[52ch] text-pretty text-fg-2">{row.line}</p>
            </m.div>
          </AnimatePresence>
          <span className="hidden shrink-0 md:block">
            <KindChip kind={row.kind} />
          </span>
        </div>
      </div>
    </div>
  );
}
