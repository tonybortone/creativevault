"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { Pause, Play } from "lucide-react";
import { useLayoutEffect, useRef, useState, type CSSProperties, type Key, type ReactNode } from "react";
import { FlipGroup } from "@/components/motion/flip";
import { Favicon } from "@/components/ui/favicon";
import { CAPTURED } from "@/lib/captured";
import { cn } from "@/lib/cn";
import { isCleared } from "@/lib/content";
import { springs, staggers } from "@/lib/motion";
import { useLagged } from "@/lib/use-rotation";
import { useHero } from "./hero-state";

/** Delay for the n-th word or chip of the sentence: starts at 0.08 s, 40 ms apart. */
const at = (i: number) => ({ "--d": `${(0.08 + i * staggers.word).toFixed(3)}s` }) as CSSProperties;

/** The AI app scrolls 180 ms after the kind, so each step ripples along the sentence. */
const AI_LAG_MS = 180;

function Word({ i, children }: { i: number; children: ReactNode }) {
  return (
    <span data-flip="" className="intro-word" style={at(i)}>
      {children}
    </span>
  );
}

/**
 * Where a chip sits in the line. Middle alignment puts the chip text a little low and makes the line
 * taller than in Figma, so the slot is lifted by 0.15em and overhangs the line box by the same amount.
 */
function ChipSlot({ i, children, anchor = false }: { i: number; children: ReactNode; anchor?: boolean }) {
  return (
    <span data-flip="" data-pause-anchor={anchor || undefined} className="intro-chip relative -top-[0.15em] -my-[0.15em] inline-block align-middle" style={at(i)}>
      {children}
    </span>
  );
}

/** One pill shape in three parts: left end, middle bar, right end. */
function PillShape({ className }: { className: string }) {
  return (
    <span aria-hidden="true" className="pointer-events-none absolute inset-0 [container-type:size]">
      <span className={cn("absolute inset-y-0 left-0 aspect-square rounded-full", className)} />
      <span data-pill-mid="" className={cn("absolute inset-y-0 left-[50cqh] right-[50cqh] origin-left", className)} />
      <span data-pill-cap="" className={cn("absolute inset-y-0 right-0 aspect-square rounded-full", className)} />
    </span>
  );
}

/**
 * Landing / Inline chip. The pill is drawn in three parts so its width can follow the word with transforms
 * only: the right end slides and the bar scales, the round ends never stretch (see FlipGroup). The brighter
 * hover pill from Figma is a second shape on top that fades in.
 */
function Pill({ children, wide = false }: { children: ReactNode; wide?: boolean }) {
  return (
    <span
      data-pill=""
      className={cn(
        "group/chip relative inline-flex items-center whitespace-nowrap py-[3px] leading-[1.18] md:py-1",
        wide ? "pl-3 pr-5 md:pl-4 md:pr-9" : "pl-2 pr-4 md:pl-3 md:pr-7",
      )}
    >
      <PillShape className="bg-elevated" />
      <span className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-[380ms] ease-snappy group-hover/chip:opacity-100">
        <PillShape className="bg-line-strong" />
      </span>
      {children}
    </span>
  );
}

/**
 * A word with its small picture, the content of a pill. The picture is a tilted sticker that straightens on hover.
 * Without a picture (before the capture, or an uncleared logo) the pill holds the word alone.
 */
function PillItem({ tilt, picture, label, wide = false }: { tilt: number; picture: ReactNode; label: string; wide?: boolean }) {
  return (
    <span className={cn("relative inline-flex items-center", wide ? "gap-3 md:gap-4" : "gap-2.5 md:gap-3.5")}>
      {picture ? (
        <span
          aria-hidden="true"
          className="inline-flex shrink-0 rotate-[var(--tilt)] transition-transform duration-[550ms] ease-pop group-hover/chip:rotate-0 motion-reduce:transition-none"
          style={{ "--tilt": `${tilt}deg` } as CSSProperties}
        >
          {picture}
        </span>
      ) : null}
      <span>{label}</span>
    </span>
  );
}

/**
 * The scroll: a vertical strip that moves up one item at a time on the gentle spring. The current item leaves
 * through the top while the next one comes up from below, touching, as one strip; after the last item the first
 * comes up again, so the loop never rewinds. The window fades at its top and bottom edges. It reaches 2.5 em to
 * the right (and gives the room back with a negative margin), so a wider word leaving is never cut off while
 * the pill narrows around the new one.
 */
function ScrollWindow({ id, children }: { id: Key; children: ReactNode }) {
  return (
    <span className="relative -mr-[2.5em] inline-flex pr-[2.5em] [mask-image:linear-gradient(to_bottom,transparent,black_18%,black_82%,transparent)]">
      <AnimatePresence initial={false} mode="popLayout">
        <m.span
          key={id}
          className="inline-flex"
          initial={{ y: "100%" }}
          animate={{ y: 0 }}
          exit={{ y: "-100%" }}
          transition={springs.gentle}
        >
          {children}
        </m.span>
      </AnimatePresence>
    </span>
  );
}

/** A 60 x 38 sticker preview with a 2 px white edge and a soft shadow (36 x 23 on mobile). */
function Sticker({ children }: { children: ReactNode }) {
  return (
    <span className="relative block h-[23px] w-9 overflow-hidden rounded-[6px] border-[1.5px] border-fg shadow-[0_4px_5px_rgba(0,0,0,0.45)] md:h-[38px] md:w-[60px] md:rounded-[10px] md:border-2 md:shadow-[0_6px_7px_rgba(0,0,0,0.45)]">
      {children}
    </span>
  );
}

/** A sticker cut from a real save (120 x 76, AVIF and WebP), made by the capture. */
function ImageSticker({ name }: { name: string }) {
  return (
    <Sticker>
      <picture className="absolute inset-0 block">
        <source type="image/avif" srcSet={`/images/real/${name}.avif`} />
        <img src={`/images/real/${name}.webp`} alt="" width={120} height={76} className="h-full w-full object-cover" />
      </picture>
    </Sticker>
  );
}

/** The first five colours of the real palette save, from lib/captured.json. */
function PaletteSticker({ colours }: { colours: string[] }) {
  return (
    <Sticker>
      <span className="absolute inset-0 flex">
        {colours.slice(0, 5).map((c, i) => (
          <span key={`${c}-${i}`} className="h-full flex-1" style={{ backgroundColor: c }} />
        ))}
      </span>
    </Sticker>
  );
}

/** The kinds the sentence scrolls through. Their stickers come from the capture (L3); before it, the words alone. */
const KINDS = [
  { label: "sections", tilt: 6, picture: CAPTURED ? <ImageSticker name="sticker-section" /> : null },
  { label: "animations", tilt: -5, picture: CAPTURED ? <ImageSticker name="sticker-animation" /> : null },
  { label: "colours", tilt: 4, picture: CAPTURED ? <PaletteSticker colours={CAPTURED.palette} /> : null },
];

const AI_APPS = ["claude", "chatgpt", "gemini", "cursor"] as const;
/** The AI logos show only while their slot is cleared (lib/content.ts); otherwise the pill says "your AI" alone. */
const AI_LOGOS = isCleared("hero.aiApps");

function AiIcon({ name }: { name: (typeof AI_APPS)[number] }) {
  return <Favicon name={name} className="block h-full w-full object-cover" />;
}

/** The three AI apps overlapping, used in the still sentence. */
function AiStack() {
  if (!AI_LOGOS) return null;
  return (
    <span className="flex items-center">
      {AI_APPS.slice(0, 3).map((name, idx) => (
        <span
          key={name}
          className="relative block size-6 overflow-hidden rounded-[5px] border-2 border-elevated bg-white md:size-8 md:rounded-[7px] md:border-[3px]"
          style={{ marginRight: idx < 2 ? "var(--overlap)" : 0, zIndex: 3 - idx }}
        >
          <AiIcon name={name} />
        </span>
      ))}
    </span>
  );
}

/** The AI app logos as a vertical strip inside their small frame, scrolling up one app per step. */
function AiScroller({ index }: { index: number }) {
  const name = AI_APPS[index];
  if (!AI_LOGOS) return null;
  return (
    // About 1.5 times the old size: a little taller than the capital letters.
    <span className="relative block size-8 overflow-hidden rounded-[8px] bg-white shadow-[0_4px_10px_rgba(0,0,0,0.35)] md:size-[38px] md:rounded-[10px] lg:size-[46px] lg:rounded-[12px]">
      <AnimatePresence initial={false}>
        <m.span
          key={name}
          className="absolute inset-0"
          initial={{ y: "100%" }}
          animate={{ y: 0 }}
          exit={{ y: "-100%" }}
          transition={springs.gentle}
        >
          <AiIcon name={name} />
        </m.span>
      </AnimatePresence>
    </span>
  );
}

/**
 * The quiet Pause and Play control for the hero pills (WCAG 2.2.2: moving content needs a way to stop it).
 * It sits just after the "your AI" pill and stays invisible until the mouse is over the sentence or it
 * has keyboard focus, so the loop looks the same for anyone who never uses it. Once paused it stays visible,
 * so the way back is always in sight. Reduced motion: hidden, nothing moves.
 */
function HeroPause() {
  const { paused, setPaused, titleRef } = useHero();
  const button = useRef<HTMLButtonElement>(null);
  const [spot, setSpot] = useState<{ left: number; top: number } | null>(null);

  // Sit 12 px after the "your AI" pill. Its line never changes width, so the control never jumps with the loop.
  useLayoutEffect(() => {
    const title = titleRef.current;
    const anchor = title?.querySelector<HTMLElement>("[data-pause-anchor]");
    const parent = button.current?.offsetParent;
    if (!title || !anchor || !parent) return;
    const place = () => {
      let left = anchor.offsetWidth + 12;
      let top = anchor.offsetHeight / 2;
      for (let n: HTMLElement | null = anchor; n && n !== parent; n = n.offsetParent as HTMLElement | null) {
        left += n.offsetLeft;
        top += n.offsetTop;
      }
      setSpot({ left, top });
    };
    place();
    const ro = new ResizeObserver(place);
    ro.observe(title);
    return () => ro.disconnect();
  }, [titleRef]);

  return (
    <button
      ref={button}
      type="button"
      onClick={() => setPaused(!paused)}
      aria-label={paused ? "Play the moving words" : "Pause the moving words"}
      data-paused={paused}
      style={spot ? { left: spot.left, top: spot.top } : undefined}
      className="absolute bottom-2 right-0 flex size-8 -translate-y-1/2 items-center justify-center rounded-full border border-line bg-card text-fg-2 opacity-0 transition-[opacity,scale] duration-[380ms] ease-snappy hover:text-fg focus-visible:opacity-100 active:scale-[0.92] group-hover/hero:opacity-100 data-[paused=true]:opacity-100 motion-reduce:hidden [&[style]]:bottom-auto [&[style]]:right-auto"
    >
      {paused ? <Play size={13} strokeWidth={2.25} fill="currentColor" aria-hidden="true" /> : <Pause size={13} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />}
    </button>
  );
}

/**
 * The hero sentence.
 *
 * Moving: "Save [one kind] from any website, ready for [your AI]". Both pills scroll like small vertical strips
 * on one clock (HERO_STEP_SECONDS in hero-state): the kind scrolls up to the next one, the AI app follows 180 ms
 * later, then they hold. The loop never rewinds and never pauses for hover or focus; it stops off screen,
 * in a hidden tab, or when the visitor presses the quiet Pause control next to it. The pill width follows the word and the line re-centres with transforms (FlipGroup).
 * Reduced motion: the full still sentence from Figma with every chip.
 * Screen readers always get the full sentence once, from the visually hidden copy.
 */
export function HeroSentence() {
  const { titleRef, kind, ai } = useHero();
  const aiShown = useLagged(ai, AI_LAG_MS);
  const k = KINDS[kind];

  return (
    <div className="group/hero relative w-full">
      <h1
        ref={titleRef}
        id="hero-title"
        className="type-hero mx-auto overflow-x-clip text-center text-fg leading-[48px] [--overlap:-7px] md:leading-[76px] md:[--overlap:-12px] lg:leading-[86px]"
      >
        <span className="sr-only">Save sections, animations and colours from any website, ready for your AI.</span>

        <span aria-hidden="true" className="block motion-reduce:hidden">
          <FlipGroup className="block" spring="gentle">
            <span className="block lg:inline">
              <Word i={0}>Save</Word>{" "}
              <ChipSlot i={1}>
                <Pill>
                  <ScrollWindow id={k.label}>
                    <PillItem tilt={k.tilt} picture={k.picture} label={k.label} />
                  </ScrollWindow>
                </Pill>
              </ChipSlot>
            </span>{" "}
            <span className="block lg:inline">
              <Word i={2}>from</Word> <Word i={3}>any</Word> <Word i={4}>website,</Word>
            </span>{" "}
            <span className="block">
              <Word i={5}>ready</Word> <Word i={6}>for</Word>{" "}
              <ChipSlot i={7} anchor>
                <Pill wide>
                  <PillItem tilt={0} picture={AI_LOGOS ? <AiScroller index={aiShown} /> : null} label="your AI" wide />
                </Pill>
              </ChipSlot>
            </span>
          </FlipGroup>
        </span>

        <span aria-hidden="true" className="mx-auto hidden max-w-[900px] motion-reduce:block">
          <Word i={0}>Save</Word>{" "}
          {/* The comma stays on the line of its chip, as in Figma. */}
          <span className="whitespace-nowrap">
            <ChipSlot i={1}>
              <Pill>
                <PillItem tilt={KINDS[0].tilt} picture={KINDS[0].picture} label="sections" />
              </Pill>
            </ChipSlot>
            <span className="intro-word ml-1.5 md:ml-3.5" style={at(2)}>
              ,
            </span>
          </span>{" "}
          <ChipSlot i={3}>
            <Pill>
              <PillItem tilt={KINDS[1].tilt} picture={KINDS[1].picture} label="animations" />
            </Pill>
          </ChipSlot>{" "}
          <Word i={4}>and</Word>{" "}
          <ChipSlot i={5}>
            <Pill>
              <PillItem tilt={KINDS[2].tilt} picture={KINDS[2].picture} label="colours" />
            </Pill>
          </ChipSlot>{" "}
          <Word i={6}>from</Word> <Word i={7}>any</Word> <Word i={8}>website,</Word> <Word i={9}>ready</Word>{" "}
          <Word i={10}>for</Word>{" "}
          <ChipSlot i={11}>
            <Pill>
              <PillItem tilt={0} picture={AI_LOGOS ? <AiStack /> : null} label="your AI" />
            </Pill>
          </ChipSlot>
        </span>
      </h1>
      <HeroPause />
    </div>
  );
}
