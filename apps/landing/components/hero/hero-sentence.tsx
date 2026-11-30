"use client";

import { AnimatePresence } from "motion/react";
import * as m from "motion/react-m";
import { Pause, Play } from "lucide-react";
import { useLayoutEffect, useRef, useState, type CSSProperties, type Key, type ReactNode } from "react";
import { FlipGroup } from "@/components/motion/flip";
import { KindIcon, type Kind } from "@/components/ui/kind-tag";
import { AI_MARKS, type AiMark } from "@/lib/ai-marks";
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
 * Every pill leads with its picture (a kind's sticker, or the AI app's mark), so the round end next to the picture
 * is tighter than the one next to the word.
 */
function Pill({ children }: { children: ReactNode }) {
  return (
    <span data-pill="" className="group/chip relative inline-flex items-center whitespace-nowrap py-[3px] pl-2 pr-4 leading-[1.18] md:py-1 md:pl-3 md:pr-7">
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
 * A kind's word leads with its icon, in its accent colour, as the tabs of the kinds browser show it, so the sticker,
 * the icon and the word change together. Without a picture (before the capture) the pill holds the icon and word.
 */
function PillItem({
  tilt,
  picture,
  label,
  icon,
  pictureClassName,
}: {
  tilt: number;
  picture: ReactNode;
  label: string;
  icon?: ReactNode;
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
    <span className="relative inline-flex items-center gap-2.5 md:gap-3.5">
      {shown}
      <span className="inline-flex items-center gap-[0.18em]">
        {icon}
        <span>{label}</span>
      </span>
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
 * Below 375 px the moving sentence shows the kinds as words alone, without their stickers and icons. With them, the
 * widest kind (animations) no longer fits on the line of "Save" there, so that line would wrap at every sixth step and
 * move the page (measured from 320 to 368 px; from 375 px it fits). Tailwind's max-[375px] means narrower than 375.
 * The still sentence keeps them: it never changes, so its lines never move.
 */
const PICTURES_FROM_375 = "max-[375px]:hidden";

/**
 * The kinds the sentence scrolls through, in the order of SENTENCE_KINDS (hero-state): the six tabs of the kinds
 * browser, each with its sticker from the capture (L3) and its icon. Before the capture, the icons and words alone.
 */
const KINDS: { label: string; kind: Kind; tilt: number; picture: ReactNode }[] = [
  { label: "sections", kind: "section", tilt: 6, picture: CAPTURED ? <ImageSticker name="sticker-section" /> : null },
  { label: "animations", kind: "animation", tilt: -5, picture: CAPTURED ? <ImageSticker name="sticker-animation" /> : null },
  { label: "colours", kind: "colour", tilt: 4, picture: CAPTURED ? <PaletteSticker colours={CAPTURED.palette} /> : null },
  { label: "fonts", kind: "font", tilt: -4, picture: CAPTURED ? <ImageSticker name="sticker-font" /> : null },
  { label: "images", kind: "image", tilt: 5, picture: CAPTURED ? <ImageSticker name="sticker-image" /> : null },
  { label: "links", kind: "link", tilt: -6, picture: CAPTURED ? <ImageSticker name="sticker-link" /> : null },
];

/** A kind's icon at the size of the word around it. */
function WordIcon({ kind, className }: { kind: Kind; className?: string }) {
  return <KindIcon kind={kind} className={cn("[&>svg]:size-[0.62em]", className)} />;
}

/** One AI app's mark (lib/ai-marks.ts), in the text colour, at the size of the word next to it. */
function Mark({ mark, className }: { mark: AiMark; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" className={cn("block size-[0.7em] fill-current", className)}>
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
                    <PillItem tilt={k.tilt} picture={k.picture} label={k.label} icon={<WordIcon kind={k.kind} className={PICTURES_FROM_375} />} pictureClassName={PICTURES_FROM_375} />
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
                  <PillItem tilt={0} picture={<AiScroller index={aiShown} />} label="your AI" />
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
                <PillItem tilt={KINDS[0].tilt} picture={KINDS[0].picture} label="sections" icon={<WordIcon kind={KINDS[0].kind} />} />
              </Pill>
            </ChipSlot>
            <span className="intro-word ml-1.5 md:ml-3.5" style={at(2)}>
              ,
            </span>
          </span>{" "}
          <ChipSlot i={3}>
            <Pill>
              <PillItem tilt={KINDS[1].tilt} picture={KINDS[1].picture} label="animations" icon={<WordIcon kind={KINDS[1].kind} />} />
            </Pill>
          </ChipSlot>{" "}
          <Word i={4}>and</Word>{" "}
          <ChipSlot i={5}>
            <Pill>
              <PillItem tilt={KINDS[2].tilt} picture={KINDS[2].picture} label="colours" icon={<WordIcon kind={KINDS[2].kind} />} />
            </Pill>
          </ChipSlot>{" "}
          <Word i={6}>from</Word> <Word i={7}>any</Word> <Word i={8}>website,</Word> <Word i={9}>ready</Word>{" "}
          <Word i={10}>for</Word>{" "}
          <ChipSlot i={11}>
            <Pill>
              <PillItem tilt={0} picture={<AiStill />} label="your AI" />
            </Pill>
          </ChipSlot>
        </span>
      </h1>
      <HeroPause />
    </div>
  );
}
