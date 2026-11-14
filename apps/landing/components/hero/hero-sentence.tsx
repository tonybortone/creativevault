import type { CSSProperties, ReactNode } from "react";

/** Delay for the n-th word or chip of the sentence: starts at 0.10 s, 45 ms apart. */
const at = (i: number) => ({ "--d": `${(0.1 + i * 0.045).toFixed(3)}s` }) as CSSProperties;

function Word({ i, children }: { i: number; children: ReactNode }) {
  return (
    <span className="intro-word" style={at(i)}>
      {children}
    </span>
  );
}

/**
 * Landing / Inline chip: a word with a small picture of what it means.
 * The picture is a tilted sticker; on hover or focus within the hero it straightens and the pill brightens.
 */
function Chip({ i, tilt, picture, children }: { i: number; tilt: number; picture: ReactNode; children: ReactNode }) {
  return (
    // Middle alignment sits the chip text a little low and makes the line taller than in Figma:
    // lift it by 0.15em and let it overhang the line box by the same amount.
    <span className="intro-chip relative -top-[0.15em] -my-[0.15em] inline-block align-middle" style={at(i)}>
      <span className="group/chip inline-flex items-center gap-2 rounded-pill bg-elevated leading-[1.18] py-[3px] pl-[5px] pr-3 transition-colors duration-500 ease-spring hover:bg-line-strong md:gap-3 md:py-1 md:pl-2 md:pr-[22px]">
        <span
          aria-hidden="true"
          className="inline-flex shrink-0 rotate-[var(--tilt)] transition-transform duration-500 ease-spring group-hover/chip:rotate-0 motion-reduce:transition-none"
          style={{ "--tilt": `${tilt}deg` } as CSSProperties}
        >
          {picture}
        </span>
        <span>{children}</span>
      </span>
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

function AiStack() {
  return (
    <span className="flex items-center">
      {(["claude", "chatgpt", "gemini"] as const).map((name, idx) => (
        <span
          key={name}
          className="relative block overflow-hidden rounded-[5px] border-2 border-elevated bg-white md:rounded-[7px] md:border-[3px]"
          style={{ marginRight: idx < 2 ? "var(--overlap)" : 0, zIndex: 3 - idx }}
        >
          <img
            src={`/images/fav/${name}.webp`}
            alt=""
            width={26}
            height={26}
            decoding="async"
            className="block h-5 w-5 object-cover md:h-[26px] md:w-[26px]"
          />
        </span>
      ))}
    </span>
  );
}

/**
 * The hero sentence: "Save [sections], [animations] and [colours] from any website, ready for [your AI]".
 * Built as real text inside one h1, so it reads as one heading. Pictures are aria-hidden.
 */
export function HeroSentence() {
  return (
    <h1 id="hero-title" className="type-hero mx-auto max-w-[900px] text-center text-fg leading-[48px] [--overlap:-7px] md:leading-[76px] md:[--overlap:-12px] lg:leading-[86px]">
      <Word i={0}>Save</Word>{" "}
      {/* The comma stays on the line of its chip, as in Figma. */}
      <span className="whitespace-nowrap">
        <Chip i={1} tilt={6} picture={<ImageSticker src="/images/chip-sections.svg" />}>
          sections
        </Chip>
        <span className="intro-word ml-1.5 md:ml-3.5" style={at(2)}>
          ,
        </span>
      </span>{" "}
      <Chip i={3} tilt={-5} picture={<ImageSticker src="/images/chip-animations.svg" />}>
        animations
      </Chip>{" "}
      <Word i={4}>and</Word>{" "}
      <Chip i={5} tilt={4} picture={<PaletteSticker />}>
        colours
      </Chip>{" "}
      <Word i={6}>from</Word> <Word i={7}>any</Word> <Word i={8}>website,</Word> <Word i={9}>ready</Word>{" "}
      <Word i={10}>for</Word>{" "}
      <Chip i={11} tilt={0} picture={<AiStack />}>
        your AI
      </Chip>
    </h1>
  );
}
