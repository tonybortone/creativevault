"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { Pause, Play } from "lucide-react";
import { useLayoutEffect, useRef, useState, type CSSProperties, type Key, type ReactNode } from "react";
import { FlipGroup } from "@/components/motion/flip";
import { KindIcon, type Kind } from "@/components/ui/kind-tag";
import { AI_MARKS, type AiMark } from "@/lib/ai-marks";
import { cn } from "@/lib/cn";
import { KEYBOARD_ONLY } from "@/lib/keyboard-only";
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
 * Every pill leads with its icon (a kind's icon, or the AI app's mark), then its word, with nearly even ends.
 */
function Pill({ children }: { children: ReactNode }) {
  return (
    <span data-pill="" className="group/chip relative inline-flex items-center whitespace-nowrap py-[3px] pl-3 pr-4 leading-[1.18] md:py-1 md:pl-5 md:pr-6">
      <PillShape className="bg-elevated" />
      <span className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-[380ms] ease-snappy group-hover/chip:opacity-100">
        <PillShape className="bg-line-strong" />
      </span>
      {children}
    </span>
  );
}

/**
 * The content of a pill: its icon (a kind's icon in its accent colour, as the tabs of the kinds browser show it, or
 * the AI app's mark), then its word. The icon and the word change together.
 */
function PillItem({ picture, label, pictureClassName }: { picture: ReactNode; label: string; pictureClassName?: string }) {
  return (
    <span className="relative inline-flex items-center gap-2.5 md:gap-3.5">
      <span aria-hidden="true" className={cn("inline-flex shrink-0", pictureClassName)}>
        {picture}
      </span>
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

/**
 * Below 344 px the moving sentence shows the kinds as words alone, without their icons. With its icon the widest kind
 * (animations) no longer fits on the line of "Save" there, so that line would wrap at every sixth step and move the
 * page (measured at 320 px; from 344 px it fits). Tailwind's max-[344px] means narrower than 344. The still sentence
 * keeps the icons: it never changes, so its lines never move.
 */
const ICON_FROM_344 = "max-[344px]:hidden";

/**
 * The kinds the sentence scrolls through, in the order of SENTENCE_KINDS (hero-state): the six tabs of the kinds
 * browser, each shown by its icon and its word (the founder chose icons over pictures on 2 Dec 2026).
 */
const KINDS: { label: string; kind: Kind }[] = [
  { label: "sections", kind: "section" },
  { label: "animations", kind: "animation" },
  { label: "colours", kind: "colour" },
  { label: "fonts", kind: "font" },
  { label: "images", kind: "image" },
  { label: "links", kind: "link" },
];

/** A kind's icon at the size of the word around it. */
function WordIcon({ kind, className }: { kind: Kind; className?: string }) {
  return <KindIcon kind={kind} className={cn("[&>svg]:size-[0.7em]", className)} />;
}

/** One AI app's mark (lib/ai-marks.ts), in its brand colour, at the size of the word next to it. */
function Mark({ mark, className }: { mark: AiMark; className?: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      aria-hidden="true"
      className={cn("block size-[0.7em] fill-current", className)}
      style={mark.color ? { color: mark.color } : undefined}
    >
      <path d={mark.path} />
    </svg>
  );
}

/** The still sentence shows every app's mark, side by side. */
function AiStill() {
  return (
    <span className="flex items-center gap-[0.14em] text-fg">
      {AI_MARKS.map((mark) => (
        <Mark key={mark.name} mark={mark} className="size-[0.56em]" />
      ))}
    </span>
  );
}

/**
 * The AI apps' marks as a vertical strip in a square slot, scrolling up one app per step, as the kind's word does.
 * The slot keeps one size for every mark, so the line and the Pause control never move.
 */
function AiScroller({ index }: { index: number }) {
  const mark = AI_MARKS[index];
  return (
    <span className="relative block size-[0.7em] overflow-hidden text-fg">
      <AnimatePresence initial={false}>
        <m.span
          key={mark.name}
          className="absolute inset-0"
          initial={{ y: "100%" }}
          animate={{ y: 0 }}
          exit={{ y: "-100%" }}
          transition={springs.gentle}
        >
          <Mark mark={mark} />
        </m.span>
      </AnimatePresence>
    </span>
  );
}

/**
 * The Pause and Play control for the hero pills (WCAG 2.2.2: moving content needs a way to stop it). It is out of
 * sight and out of the pointer's way (KEYBOARD_ONLY), and shows while it has keyboard focus, 12 px after the "your AI"
 * pill. It never takes room in the page, on phones either. Reduced motion: hidden, nothing moves.
 */
function HeroPause() {
  const { paused, setPaused, titleRef } = useHero();
  const button = useRef<HTMLButtonElement>(null);
  const [spot, setSpot] = useState<{ left: number; top: number } | null>(null);

  // Sit 12 px after the "your AI" pill. Its line never changes width, so the control never jumps with the loop, and
  // it is held inside the sentence's box, so it can never widen the page.
  useLayoutEffect(() => {
    const title = titleRef.current;
    const anchor = title?.querySelector<HTMLElement>("[data-pause-anchor]");
    if (!title || !anchor) return;
    const place = () => {
      const self = button.current;
      const parent = self?.offsetParent;
      if (!self || !parent) return;
      let left = anchor.offsetWidth + 12;
      let top = anchor.offsetHeight / 2;
      for (let n: HTMLElement | null = anchor; n && n !== parent; n = n.offsetParent as HTMLElement | null) {
        left += n.offsetLeft;
        top += n.offsetTop;
      }
      setSpot({ left: Math.min(left, parent.clientWidth - self.offsetWidth), top });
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
      data-needs-js=""
      data-paused={paused}
      data-placed={spot ? "" : undefined}
      style={spot ? { left: spot.left, top: spot.top } : undefined}
      className={cn(
        "absolute bottom-2 right-0 flex size-11 -translate-y-1/2 items-center justify-center rounded-full border border-line bg-card text-fg-2 transition-[opacity,scale] duration-[380ms] ease-snappy hover:text-fg active:scale-[0.92] motion-reduce:hidden data-placed:bottom-auto data-placed:right-auto md:size-8",
        KEYBOARD_ONLY,
      )}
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
 * in a hidden tab, or when the visitor presses the Pause control next to it. The pill width follows the word and the line re-centres with transforms (FlipGroup).
 * The first two lines join into one from 1100 px, not from lg: in bold, the line with the widest kind (animations)
 * needs most of a 1024 px window, and below 1100 px it could wrap mid cycle and move the page.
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
        className="type-hero mx-auto overflow-x-clip text-center text-fg leading-[48px] md:leading-[86px]"
      >
        <span className="sr-only">
          Save sections, animations, colours, fonts, images and links from any website, ready for your AI, such as Claude, Gemini or Cursor.
        </span>

        <span aria-hidden="true" className="block motion-reduce:hidden">
          <FlipGroup className="block" spring="gentle">
            <span className="block min-[1100px]:inline">
              <Word i={0}>Save</Word>{" "}
              <ChipSlot i={1}>
                <Pill>
                  <ScrollWindow id={k.label}>
                    <PillItem picture={<WordIcon kind={k.kind} />} label={k.label} pictureClassName={ICON_FROM_344} />
                  </ScrollWindow>
                </Pill>
              </ChipSlot>
            </span>{" "}
            <span className="block min-[1100px]:inline">
              <Word i={2}>from</Word> <Word i={3}>any</Word> <Word i={4}>website,</Word>
            </span>{" "}
            <span className="block">
              <Word i={5}>ready</Word> <Word i={6}>for</Word>{" "}
              <ChipSlot i={7} anchor>
                <Pill>
                  <PillItem picture={<AiScroller index={aiShown} />} label="your AI" />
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
                <PillItem picture={<WordIcon kind={KINDS[0].kind} />} label="sections" />
              </Pill>
            </ChipSlot>
            <span className="intro-word ml-1.5 md:ml-3.5" style={at(2)}>
              ,
            </span>
          </span>{" "}
          <ChipSlot i={3}>
            <Pill>
              <PillItem picture={<WordIcon kind={KINDS[1].kind} />} label="animations" />
            </Pill>
          </ChipSlot>{" "}
          <Word i={4}>and</Word>{" "}
          <ChipSlot i={5}>
            <Pill>
              <PillItem picture={<WordIcon kind={KINDS[2].kind} />} label="colours" />
            </Pill>
          </ChipSlot>{" "}
          <Word i={6}>from</Word> <Word i={7}>any</Word> <Word i={8}>website,</Word> <Word i={9}>ready</Word>{" "}
          <Word i={10}>for</Word>{" "}
          <ChipSlot i={11}>
            <Pill>
              <PillItem picture={<AiStill />} label="your AI" />
            </Pill>
          </ChipSlot>
        </span>
      </h1>
      <HeroPause />
    </div>
  );
}
