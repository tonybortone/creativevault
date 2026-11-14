"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { Swap } from "@/components/motion/swap";
import { cn } from "@/lib/cn";
import { fade, spring } from "@/lib/motion";
import { useRotation } from "@/lib/use-rotation";

/** Delay for the n-th word or chip of the sentence: starts at 0.10 s, 45 ms apart. */
const at = (i: number) => ({ "--d": `${(0.1 + i * 0.045).toFixed(3)}s` }) as CSSProperties;

/** One step every 2.8 s: the kind chip and the AI app change together. */
const STEP_MS = 2800;

function Word({ i, children }: { i: number; children: ReactNode }) {
  return (
    <span className="intro-word" style={at(i)}>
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
    <span className="intro-chip relative -top-[0.15em] -my-[0.15em] inline-block align-middle" style={at(i)}>
      {children}
    </span>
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
      className={cn(
        "group/chip inline-flex items-center whitespace-nowrap rounded-pill bg-elevated py-[3px] leading-[1.18] transition-colors duration-500 ease-spring hover:bg-line-strong md:py-1",
        wide ? "gap-3 pl-3 pr-5 md:gap-4 md:pl-4 md:pr-9" : "gap-2.5 pl-2 pr-4 md:gap-3.5 md:pl-3 md:pr-7",
      )}
    >
      <span
        aria-hidden="true"
        className="inline-flex shrink-0 rotate-[var(--tilt)] transition-transform duration-500 ease-spring group-hover/chip:rotate-0 motion-reduce:transition-none"
        style={{ "--tilt": `${tilt}deg` } as CSSProperties}
      >
        {picture}
      </span>
      <span>{children}</span>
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

/** One AI app at a time in a small frame. */
function AiRotator({ index }: { index: number }) {
  return (
    // About 1.5 times the old size: a little taller than the capital letters. It may overhang the pill; nothing clips it.
    <span className="block size-8 overflow-hidden rounded-[8px] bg-white shadow-[0_4px_10px_rgba(0,0,0,0.35)] md:size-[38px] md:rounded-[10px] lg:size-[46px] lg:rounded-[12px]">
      <Swap id={AI_APPS[index]} className="size-full" distance="100%">
        <AiIcon name={AI_APPS[index]} />
      </Swap>
    </span>
  );
}

/**
 * One kind chip at a time. Every chip is measured once (and again when the type size changes),
 * so the slot can ease to the width of the next one and the line re-centres smoothly.
 */
function KindRotator({ index }: { index: number }) {
  const measurer = useRef<HTMLSpanElement>(null);
  const [sizes, setSizes] = useState<Array<{ w: number; h: number }> | null>(null);

  useEffect(() => {
    const el = measurer.current;
    if (!el) return;
    const items = Array.from(el.children) as HTMLElement[];
    // Layout sizes (offsetWidth), not getBoundingClientRect: the intro scales the chips while they mount.
    const measure = () => setSizes(items.map((c) => ({ w: c.offsetWidth, h: c.offsetHeight })));
    measure();
    const ro = new ResizeObserver(measure);
    items.forEach((c) => ro.observe(c));
    return () => ro.disconnect();
  }, []);

  const size = sizes?.[index];
  const kind = KINDS[index];

  return (
    <span
      className="relative block transition-[width] duration-500 ease-spring"
      style={size ? { width: size.w, height: size.h } : undefined}
    >
      <span ref={measurer} className="pointer-events-none invisible absolute left-0 top-0 flex flex-col items-start">
        {KINDS.map((k) => (
          <span key={k.label} className="block w-max">
            <Pill tilt={k.tilt} picture={k.picture}>
              {k.label}
            </Pill>
          </span>
        ))}
      </span>
      {size ? (
        <AnimatePresence initial={false}>
          <m.span
            key={kind.label}
            className="absolute left-0 top-0 block w-max"
            initial={{ y: "60%", opacity: 0 }}
            animate={{ y: 0, opacity: 1 }}
            exit={{ y: "-60%", opacity: 0 }}
            transition={{ y: spring, opacity: fade }}
          >
            <Pill tilt={kind.tilt} picture={kind.picture}>
              {kind.label}
            </Pill>
          </m.span>
        </AnimatePresence>
      ) : (
        <Pill tilt={kind.tilt} picture={kind.picture}>
          {kind.label}
        </Pill>
      )}
    </span>
  );
}

/**
 * The hero sentence.
 *
 * Moving: "Save [one kind] from any website, ready for [your AI]", where the kind (sections, animations,
 * colours) and the AI app change every 2.8 s. It pauses while the mouse is over the sentence, while keyboard
 * focus is anywhere in the hero, and when the hero is off screen.
 * Reduced motion: the full still sentence from Figma with every chip.
 * Screen readers always get the full sentence once, from the visually hidden copy.
 */
export function HeroSentence() {
  const ref = useRef<HTMLHeadingElement>(null);
  const [hover, setHover] = useState(false);
  const [focusInHero, setFocusInHero] = useState(false);

  useEffect(() => {
    const hero = ref.current?.closest("section");
    if (!hero) return;
    // Keyboard focus only: a mouse click on a button should not freeze the sentence.
    const onIn = (e: FocusEvent) => setFocusInHero((e.target as Element).matches(":focus-visible"));
    const onOut = (e: FocusEvent) => {
      if (!hero.contains(e.relatedTarget as Node | null)) setFocusInHero(false);
    };
    hero.addEventListener("focusin", onIn);
    hero.addEventListener("focusout", onOut);
    return () => {
      hero.removeEventListener("focusin", onIn);
      hero.removeEventListener("focusout", onOut);
    };
  }, []);

  const { index: step } = useRotation({ count: 12, interval: STEP_MS, ref, paused: hover || focusInHero });
  const kind = step % KINDS.length;
  const ai = step % AI_APPS.length;

  return (
    <h1
      ref={ref}
      id="hero-title"
      onPointerEnter={(e) => e.pointerType === "mouse" && setHover(true)}
      onPointerLeave={() => setHover(false)}
      className="type-hero mx-auto text-center text-fg leading-[48px] [--overlap:-7px] md:leading-[76px] md:[--overlap:-12px] lg:leading-[86px]"
    >
      <span className="sr-only">Save sections, animations and colours from any website, ready for your AI.</span>

      <span aria-hidden="true" className="block motion-reduce:hidden">
        <span className="block lg:inline">
          <Word i={0}>Save</Word>{" "}
          <ChipSlot i={1}>
            <KindRotator index={kind} />
          </ChipSlot>
        </span>{" "}
        <span className="block lg:inline">
          <Word i={2}>from</Word> <Word i={3}>any</Word> <Word i={4}>website,</Word>
        </span>{" "}
        <span className="block">
          <Word i={5}>ready</Word> <Word i={6}>for</Word>{" "}
          <ChipSlot i={7}>
            <Pill tilt={0} picture={<AiRotator index={ai} />} wide>
              your AI
            </Pill>
          </ChipSlot>
        </span>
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
