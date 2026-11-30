"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { Pause, Play } from "lucide-react";
import { useLayoutEffect, useRef, useState, type CSSProperties, type Key, type ReactNode } from "react";
import { FlipGroup } from "@/components/motion/flip";
import { CAPTURED } from "@/lib/captured";
import { cn } from "@/lib/cn";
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
 * The round end next to the picture is tighter than the one next to the word. A kind shows its sticker first;
 * the AI pill (`pictureLast`, `wide` for the larger tag of the moving sentence) shows its words first, its tag last.
 */
function Pill({ children, wide = false, pictureLast = false }: { children: ReactNode; wide?: boolean; pictureLast?: boolean }) {
  return (
    <span
      data-pill=""
      className={cn(
        "group/chip relative inline-flex items-center whitespace-nowrap py-[3px] leading-[1.18] md:py-1",
        pictureLast ? (wide ? "pl-5 pr-3 md:pl-9 md:pr-4" : "pl-4 pr-2 md:pl-7 md:pr-3") : "pl-2 pr-4 md:pl-3 md:pr-7",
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
 * Without a picture (before the capture) the pill holds the word alone.
 * `pictureLast` puts the picture after the word, so the AI pill reads "your AI" and then names the app on its tag:
 * the line stays a sentence ("ready for your AI, Claude"), never "ready for Claude your AI".
 */
function PillItem({
  tilt,
  picture,
  label,
  wide = false,
  pictureLast = false,
  pictureClassName,
}: {
  tilt: number;
  picture: ReactNode;
  label: string;
  wide?: boolean;
  pictureLast?: boolean;
  pictureClassName?: string;
}) {
  const shown = picture ? (
    <span
      aria-hidden="true"
      className={cn(
        "inline-flex shrink-0 rotate-[var(--tilt)] transition-transform duration-[550ms] ease-pop group-hover/chip:rotate-0 motion-reduce:transition-none",
        pictureClassName,
      )}
      style={{ "--tilt": `${tilt}deg` } as CSSProperties}
    >
      {picture}
    </span>
  ) : null;
  return (
    <span className={cn("relative inline-flex items-center", wide ? "gap-3 md:gap-4" : "gap-2.5 md:gap-3.5")}>
      {pictureLast ? null : shown}
      <span>{label}</span>
      {pictureLast ? shown : null}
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

/**
 * Below 360 px the moving sentence shows the kinds without their stickers. With its sticker the widest kind
 * (animations) no longer fits on the line of "Save" there, so that line would wrap at every third step and move the
 * page. The still sentence keeps them: it never changes, so its lines never move.
 */
const STICKER_FROM_360 = "max-[360px]:hidden";

/** The kinds the sentence scrolls through. Their stickers come from the capture (L3); before it, the words alone. */
const KINDS = [
  { label: "sections", tilt: 6, picture: CAPTURED ? <ImageSticker name="sticker-section" /> : null },
  { label: "animations", tilt: -5, picture: CAPTURED ? <ImageSticker name="sticker-animation" /> : null },
  { label: "colours", tilt: 4, picture: CAPTURED ? <PaletteSticker colours={CAPTURED.palette} /> : null },
];

/** The AI apps the sentence names, in the order of the clock (AI_APP_COUNT in hero-state). Names only, no logos. */
const AI_APPS = ["Claude", "ChatGPT", "Gemini", "Cursor"] as const;

/** One AI app's name, centred on its tag. */
function AiName({ name }: { name: string }) {
  return (
    <span className="flex h-full w-full items-center justify-center text-[12px] font-semibold leading-none tracking-normal text-on-inverse md:text-[15px] lg:text-[18px]">
      {name}
    </span>
  );
}

/** The still sentence names the first AI app on the same tag. */
function AiStill() {
  return (
    <span className="relative block h-6 w-[60px] overflow-hidden rounded-[5px] bg-inverse md:h-8 md:w-[76px] md:rounded-[7px]">
      <AiName name={AI_APPS[0]} />
    </span>
  );
}

/**
 * The AI app names as a vertical strip inside their small tag, scrolling up one app per step. The tag keeps one
 * width for every name, so the line and the Pause control never move.
 */
function AiScroller({ index }: { index: number }) {
  const name = AI_APPS[index];
  return (
    <span className="relative block h-8 w-[68px] overflow-hidden rounded-[8px] bg-inverse shadow-[0_4px_10px_rgba(0,0,0,0.35)] md:h-[38px] md:w-[84px] md:rounded-[10px] lg:h-[46px] lg:w-[100px] lg:rounded-[12px]">
      <AnimatePresence initial={false}>
        <m.span
          key={name}
          className="absolute inset-0"
          initial={{ y: "100%" }}
          animate={{ y: 0 }}
          exit={{ y: "-100%" }}
          transition={springs.gentle}
        >
          <AiName name={name} />
        </m.span>
      </AnimatePresence>
    </span>
  );
}

/**
 * The Pause and Play control for the hero pills (WCAG 2.2.2: moving content needs a way to stop it).
 * Phones: in the flow, centred under the sentence, 44 px and always visible, so a touch screen shows it and it can
 * never reach past the edge of the page. From md it sits just after the "your AI" pill and stays quiet: invisible
 * until the mouse is over the sentence or it has keyboard focus, so the loop looks the same for anyone who never
 * uses it, and always visible on screens without hover (tablets). It shows only once it is in place, so it never
 * jumps. Once paused it stays visible, so the way back is always in sight. Reduced motion: hidden, nothing moves.
 */
function HeroPause() {
  const { paused, setPaused, titleRef } = useHero();
  const button = useRef<HTMLButtonElement>(null);
  const [spot, setSpot] = useState<{ left: number; top: number } | null>(null);

  // From md, sit 12 px after the "your AI" pill. Its line never changes width, so the control never jumps with the
  // loop, and it is held inside the sentence's box, so it can never widen the page. On phones the control is in the
  // flow: the spot is unused there and only marks it ready.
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
        "flex items-center justify-center rounded-full border border-line bg-card text-fg-2 opacity-0 transition-[opacity,scale] duration-[380ms] ease-snappy hover:text-fg focus-visible:opacity-100 active:scale-[0.92] group-hover/hero:opacity-100 data-[paused=true]:opacity-100 motion-reduce:hidden [@media(hover:none)]:data-placed:opacity-100",
        // Phones: under the sentence, 44 px, shown once ready.
        "mx-auto mt-2 size-11 max-md:data-placed:opacity-100",
        // From md: after the "your AI" pill.
        "md:absolute md:bottom-2 md:right-0 md:mt-0 md:size-8 md:-translate-y-1/2 md:data-placed:bottom-auto md:data-placed:right-auto",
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
 * The first two lines join into one from 1100 px, not from lg: in bold, the line with the widest kind (animations,
 * with its sticker) needs about 970 px, and below that it would wrap at every third step and move the page.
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
        <span className="sr-only">Save sections, animations and colours from any website, ready for your AI.</span>

        <span aria-hidden="true" className="block motion-reduce:hidden">
          <FlipGroup className="block" spring="gentle">
            <span className="block min-[1100px]:inline">
              <Word i={0}>Save</Word>{" "}
              <ChipSlot i={1}>
                <Pill>
                  <ScrollWindow id={k.label}>
                    <PillItem tilt={k.tilt} picture={k.picture} label={k.label} pictureClassName={STICKER_FROM_360} />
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
                <Pill wide pictureLast>
                  <PillItem tilt={0} picture={<AiScroller index={aiShown} />} label="your AI" wide pictureLast />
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
            <Pill pictureLast>
              <PillItem tilt={0} picture={<AiStill />} label="your AI" pictureLast />
            </Pill>
          </ChipSlot>
        </span>
      </h1>
      <HeroPause />
    </div>
  );
}
