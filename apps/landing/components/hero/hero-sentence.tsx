"use client";

import { AnimatePresence, type Variants } from "motion/react";
import * as m from "motion/react-m";
import { useEffect, useRef, type CSSProperties, type ReactNode } from "react";
import { FlipGroup } from "@/components/motion/flip";
import { cn } from "@/lib/cn";
import { blur, cssSprings, duration, ease, prefersReducedMotion, springs, staggers } from "@/lib/motion";
import { useLagged } from "@/lib/use-rotation";
import { useHero } from "./hero-state";

/** Delay for the n-th word or chip of the sentence: starts at 0.08 s, 40 ms apart. */
const at = (i: number) => ({ "--d": `${(0.08 + i * staggers.word).toFixed(3)}s` }) as CSSProperties;

/** The AI app follows the kind change by 180 ms, so the change ripples along the sentence. */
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
function ChipSlot({ i, children }: { i: number; children: ReactNode }) {
  return (
    <span data-flip="" className="intro-chip relative -top-[0.15em] -my-[0.15em] inline-block align-middle" style={at(i)}>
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
 * The pill behind a chip, in three parts so its width can morph with transforms only: the right end slides
 * and the bar scales, the round ends never stretch (see FlipGroup). The brighter hover pill from Figma is a
 * second shape on top that fades in, so hover is an opacity change only.
 */
function PillBackground() {
  return (
    <>
      <PillShape className="bg-elevated" />
      <span className="pointer-events-none absolute inset-0 opacity-0 transition-opacity duration-[380ms] ease-snappy group-hover/chip:opacity-100">
        <PillShape className="bg-line-strong" />
      </span>
    </>
  );
}

/**
 * Landing / Inline chip: a word with a small picture of what it means.
 * The picture is a tilted sticker; on hover it straightens and the pill brightens.
 */
function Pill({
  tilt,
  picture,
  children,
  wide = false,
}: {
  tilt: number;
  picture: ReactNode;
  children: ReactNode;
  /** More room on both sides, for the "your AI" pill with its large logo. */
  wide?: boolean;
}) {
  return (
    <span
      data-pill=""
      className={cn(
        "group/chip relative inline-flex items-center whitespace-nowrap py-[3px] leading-[1.18] md:py-1",
        wide ? "gap-3 pl-3 pr-5 md:gap-4 md:pl-4 md:pr-9" : "gap-2.5 pl-2 pr-4 md:gap-3.5 md:pl-3 md:pr-7",
      )}
    >
      <PillBackground />
      <span
        aria-hidden="true"
        className="relative inline-flex shrink-0 rotate-[var(--tilt)] transition-transform duration-[550ms] ease-pop group-hover/chip:rotate-0 motion-reduce:transition-none"
        style={{ "--tilt": `${tilt}deg` } as CSSProperties}
      >
        {picture}
      </span>
      <span className="relative">{children}</span>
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

function ImageSticker({ src }: { src: string }) {
  return (
    <Sticker>
      <img src={src} alt="" width={60} height={38} className="absolute inset-0 h-full w-full object-cover" />
    </Sticker>
  );
}

/** The Arc palette from the colours preview in Figma (sample content, not UI colours). */
const PALETTE = ["#0a0a0a", "#5856d6", "#ff2d55", "#ffd60a", "#f2f2f7"];

function PaletteSticker() {
  return (
    <Sticker>
      <span className="absolute inset-0 flex">
        {PALETTE.map((c) => (
          <span key={c} className="h-full flex-1" style={{ backgroundColor: c }} />
        ))}
      </span>
    </Sticker>
  );
}

const KINDS = [
  { label: "sections", tilt: 6, picture: <ImageSticker src="/images/chip-sections.svg" /> },
  { label: "animations", tilt: -5, picture: <ImageSticker src="/images/chip-animations.svg" /> },
  { label: "colours", tilt: 4, picture: <PaletteSticker /> },
];

/**
 * The sticker swap: the old one tips away and blurs out quickly, the new one drops in a little turned
 * and lands on the pop spring, so it overshoots and settles like something set down.
 */
function StickerSwap({ kind }: { kind: number }) {
  return (
    <span className="relative block h-[23px] w-9 md:h-[38px] md:w-[60px]">
      <AnimatePresence initial={false}>
        <m.span
          key={kind}
          className="absolute inset-0"
          initial={{ opacity: 0, scale: 0.6, rotate: 14, y: "35%", filter: `blur(${blur.small}px)` }}
          animate={{
            opacity: 1,
            scale: 1,
            rotate: 0,
            y: 0,
            filter: "blur(0px)",
            transition: {
              ...springs.pop,
              delay: 0.05,
              opacity: { duration: 0.2, ease: ease.out, delay: 0.05 },
              filter: { duration: 0.24, ease: ease.out, delay: 0.05 },
            },
          }}
          exit={{
            opacity: 0,
            scale: 0.8,
            rotate: -12,
            y: "-30%",
            filter: `blur(${blur.small}px)`,
            transition: { duration: duration.fast, ease: ease.in },
          }}
        >
          {KINDS[kind].picture}
        </m.span>
      </AnimatePresence>
    </span>
  );
}

const word: Variants = {
  shown: { transition: { staggerChildren: staggers.letter, delayChildren: 0.1 } },
  // Leaving letters go from the end, the side the pill closes on.
  gone: { transition: { staggerChildren: 0.006, staggerDirection: -1 } },
};

const letter: Variants = {
  hidden: { opacity: 0, y: "0.32em", filter: "blur(6px)" },
  shown: {
    opacity: 1,
    y: 0,
    filter: "blur(0px)",
    transition: {
      y: springs.smooth,
      opacity: { duration: duration.base, ease: ease.out },
      filter: { duration: duration.base, ease: ease.out },
    },
  },
  // The old word clears fast (its letters fade in 110 ms), so the pill can close around the new one cleanly.
  gone: {
    opacity: 0,
    y: "-0.2em",
    filter: "blur(6px)",
    transition: { opacity: { duration: 0.11, ease: ease.out }, default: { duration: duration.fast, ease: ease.in } },
  },
};

/**
 * The word swap: letters of the old word lift and blur away, letters of the new one rise out of a blur
 * 18 ms apart. The leaving word steps out of the flow at once, so the pill morphs to the new width while it fades.
 */
function LabelSwap({ label }: { label: string }) {
  return (
    <span className="relative inline-block">
      <AnimatePresence initial={false} mode="popLayout">
        <m.span key={label} className="inline-block" variants={word} initial="hidden" animate="shown" exit="gone">
          {Array.from(label).map((ch, i) => (
            <m.span key={i} className="inline-block" variants={letter}>
              {ch}
            </m.span>
          ))}
        </m.span>
      </AnimatePresence>
    </span>
  );
}

function KindChip({ kind }: { kind: number }) {
  const k = KINDS[kind];
  return (
    <Pill tilt={k.tilt} picture={<StickerSwap kind={kind} />}>
      <LabelSwap label={k.label} />
    </Pill>
  );
}

const AI_APPS = ["claude", "chatgpt", "gemini", "cursor"] as const;

function AiIcon({ name }: { name: string }) {
  return (
    <img
      src={`/images/fav/${name}.webp`}
      alt=""
      width={30}
      height={30}
      decoding="async"
      className="block h-full w-full object-cover"
    />
  );
}

/** The three AI apps overlapping, used in the still sentence. */
function AiStack() {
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

/**
 * One AI app at a time in a small frame. The new logo grows out of a blur while the old one swells and
 * dissolves through the frame, and the frame gives a small squeeze as it takes the new app.
 */
function AiRotator({ index }: { index: number }) {
  const tile = useRef<HTMLSpanElement>(null);
  const first = useRef(true);

  useEffect(() => {
    if (first.current) {
      first.current = false;
      return;
    }
    if (prefersReducedMotion()) return;
    const { easing, duration: ms } = cssSprings.pop;
    tile.current?.animate([{ scale: "0.88" }, { scale: "1" }], { duration: ms, easing });
  }, [index]);

  const name = AI_APPS[index];
  return (
    // About 1.5 times the old size: a little taller than the capital letters. It may overhang the pill; nothing clips it.
    <span
      ref={tile}
      className="relative block size-8 overflow-hidden rounded-[8px] bg-white shadow-[0_4px_10px_rgba(0,0,0,0.35)] md:size-[38px] md:rounded-[10px] lg:size-[46px] lg:rounded-[12px]"
    >
      <AnimatePresence initial={false}>
        <m.span
          key={name}
          className="absolute inset-0"
          initial={{ opacity: 0, scale: 0.5, filter: `blur(${blur.small}px)` }}
          animate={{
            opacity: 1,
            scale: 1,
            filter: "blur(0px)",
            transition: {
              scale: springs.pop,
              opacity: { duration: 0.24, ease: ease.out },
              filter: { duration: 0.28, ease: ease.out },
            },
          }}
          exit={{
            opacity: 0,
            scale: 1.3,
            filter: `blur(${blur.small}px)`,
            transition: { duration: duration.fast, ease: ease.in },
          }}
        >
          <AiIcon name={name} />
        </m.span>
      </AnimatePresence>
    </span>
  );
}

/**
 * The hero sentence.
 *
 * Moving: "Save [one kind] from any website, ready for [your AI]". The kind (sections, animations, colours)
 * changes every 2.8 s and the AI app follows 180 ms later. The line re-centres with transforms (FlipGroup).
 * The kind also follows the app window below: pointing at a save there switches the sentence to its kind.
 * It pauses while the mouse is over the sentence, while keyboard focus is in the hero, and off screen.
 * Reduced motion: the full still sentence from Figma with every chip.
 * Screen readers always get the full sentence once, from the visually hidden copy.
 */
export function HeroSentence() {
  const { titleRef, kind, ai, setTitleHover } = useHero();
  const aiShown = useLagged(ai, AI_LAG_MS);

  return (
    <h1
      ref={titleRef}
      id="hero-title"
      onPointerEnter={(e) => e.pointerType === "mouse" && setTitleHover(true)}
      onPointerLeave={() => setTitleHover(false)}
      className="type-hero mx-auto text-center text-fg leading-[48px] [--overlap:-7px] md:leading-[76px] md:[--overlap:-12px] lg:leading-[86px]"
    >
      <span className="sr-only">Save sections, animations and colours from any website, ready for your AI.</span>

      <span aria-hidden="true" className="block motion-reduce:hidden">
        <FlipGroup className="relative block">
          <span className="block lg:inline">
            <Word i={0}>Save</Word>{" "}
            <ChipSlot i={1}>
              <KindChip kind={kind} />
            </ChipSlot>
          </span>{" "}
          <span className="block lg:inline">
            <Word i={2}>from</Word> <Word i={3}>any</Word> <Word i={4}>website,</Word>
          </span>{" "}
          <span className="block">
            <Word i={5}>ready</Word> <Word i={6}>for</Word>{" "}
            <ChipSlot i={7}>
              <Pill tilt={0} picture={<AiRotator index={aiShown} />} wide>
                your AI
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
            <Pill tilt={KINDS[0].tilt} picture={KINDS[0].picture}>
              sections
            </Pill>
          </ChipSlot>
          <span className="intro-word ml-1.5 md:ml-3.5" style={at(2)}>
            ,
          </span>
        </span>{" "}
        <ChipSlot i={3}>
          <Pill tilt={KINDS[1].tilt} picture={KINDS[1].picture}>
            animations
          </Pill>
        </ChipSlot>{" "}
        <Word i={4}>and</Word>{" "}
        <ChipSlot i={5}>
          <Pill tilt={KINDS[2].tilt} picture={KINDS[2].picture}>
            colours
          </Pill>
        </ChipSlot>{" "}
        <Word i={6}>from</Word> <Word i={7}>any</Word> <Word i={8}>website,</Word> <Word i={9}>ready</Word>{" "}
        <Word i={10}>for</Word>{" "}
        <ChipSlot i={11}>
          <Pill tilt={0} picture={<AiStack />}>
            your AI
          </Pill>
        </ChipSlot>
      </span>
    </h1>
  );
}
