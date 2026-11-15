"use client";

import { Bell, Bookmark, Camera, Check, Folder, Globe, Heart, ImageIcon, MousePointer2, Play, Plus, Search, Sparkles, Star } from "lucide-react";
import type { CSSProperties, ReactNode } from "react";
import { colourLoop, fontLoop, iconLoop, linkLoop, motionLoop, postLoop, sectionLoop } from "@/components/motion/save-loops";
import { useLoop, type Loop } from "@/components/motion/use-loop";
import { Favicon, type FaviconName } from "@/components/ui/favicon";
import { KindChip, SourceChip, type Kind } from "@/components/ui/kind-tag";
import { cn } from "@/lib/cn";

/*
 * Previews for the What you can save cards. Each one is a small piece of the app drawn with tokens, so it reads
 * right in light and dark.
 *
 * Every artboard plays a short loop that explains its kind (components/motion/save-loops.ts, run by useLoop): the
 * parts that move carry data-demo-part. The HTML is drawn as the loop's final frame, so without JavaScript, with
 * reduced motion or after Pause, each box shows a clear still of the result.
 * Each artboard fits its story in 300 x 224 px, the phone size, so nothing is cut off.
 * The stages are decorative (aria-hidden); the card text says the same thing in words.
 */

/** Where the sample save came from: a site favicon when we have one, a globe otherwise. */
type Source = { domain: string; icon?: FaviconName };

/**
 * A save as the app's library shows it (Collect UI style): the saved thing sits as a framed artboard on a soft
 * neutral panel, with its kind chip (uppercase mono) and its source at the bottom. The artboard has concentric
 * 12 px corners, a hairline and a soft shadow, and rises 4 px when the card is hovered.
 */
function Stage({
  demo,
  kind,
  source,
  run,
  className,
  style,
  children,
}: {
  demo: string;
  kind: Kind;
  source: Source;
  run: (root: HTMLDivElement) => Loop | null;
  className?: string;
  style?: CSSProperties;
  children: ReactNode;
}) {
  // These cards leave the page in L7; until then they play the same loop with or without reduced motion.
  const ref = useLoop<HTMLDivElement>({ full: run, reduced: run });
  return (
    <div aria-hidden="true" className="flex flex-col rounded-[20px] bg-elevated/55">
      <div className="p-4 md:p-5">
        <div
          ref={ref}
          data-demo={demo}
          style={style}
          className={cn(
            "@container relative h-56 overflow-hidden rounded-[12px] bg-canvas ring-1 ring-line-strong lg:h-60",
            "shadow-[0_18px_36px_-14px_rgba(0,0,0,0.75),0_2px_6px_-2px_rgba(0,0,0,0.45)]",
            "transition-[translate] duration-[510ms] ease-spring group-hover/save:-translate-y-1 motion-reduce:transition-none motion-reduce:group-hover/save:translate-y-0",
            className,
          )}
        >
          {children}
        </div>
      </div>
      <div className="flex items-center justify-between gap-2 px-2 pb-2">
        <KindChip kind={kind} />
        <SourceChip>
          <span className="text-fg-3">From</span>
          {source.icon ? (
            <Favicon name={source.icon} size={14} radius={4} />
          ) : (
            <Globe size={13} strokeWidth={2} className="shrink-0 text-fg-3" />
          )}
          <span className="truncate">{source.domain}</span>
        </SourceChip>
      </div>
    </div>
  );
}

const DOT_GRID: CSSProperties = {
  backgroundImage: "radial-gradient(var(--color-line-strong) 1px, transparent 1px)",
  backgroundSize: "16px 16px",
  backgroundPosition: "8px 8px",
};

/*
 * Animation. The object travels a curve; the ghosts sit where it was at equal time steps, so their spacing
 * shows the easing (big steps first, small steps at the end). Points are on the path below, in percent.
 */
const MOTION_PATH = "M 12 72 C 40 72, 56 24, 86 24";
const GHOSTS = [
  { left: 12, top: 72, opacity: 0.16 },
  { left: 55, top: 41, opacity: 0.32 },
  { left: 76, top: 26, opacity: 0.56 },
];

export function MotionPreview() {
  return (
    <Stage demo="animation" kind="animation" source={{ domain: "framer.com", icon: "framer" }} run={motionLoop} className="grid grid-rows-[1fr_auto]">
      <div className="flex min-h-0">
        <div className="relative flex-1" style={DOT_GRID}>
          <svg className="absolute inset-0 size-full" viewBox="0 0 100 100" preserveAspectRatio="none" fill="none">
            <path
              d={MOTION_PATH}
              className="stroke-purple"
              strokeWidth={1.5}
              strokeDasharray="4 6"
              strokeLinecap="round"
              vectorEffect="non-scaling-stroke"
              opacity={0.6}
            />
          </svg>
          {GHOSTS.map((g) => (
            <span
              key={g.left}
              data-demo-part="ghost"
              className="absolute size-10 -translate-x-1/2 -translate-y-1/2 rounded-[12px] border border-purple bg-purple-tint @md:size-12 @md:rounded-[14px]"
              style={{ left: `${g.left}%`, top: `${g.top}%`, opacity: g.opacity }}
            />
          ))}
          {/* The track spans the canvas, so moving it in percent moves the object across the canvas. */}
          <span data-demo-part="track" className="pointer-events-none absolute inset-0">
            <span
              data-demo-part="object"
              className="absolute size-10 -translate-x-1/2 -translate-y-1/2 rounded-[12px] bg-purple shadow-[0_12px_24px_-8px_var(--color-purple)] @md:size-12 @md:rounded-[14px]"
              style={{ left: "86%", top: "24%" }}
            />
          </span>
          {/* Reading the timing while the take plays, then Saved. 1.0 reads CSS timing, it records no video. */}
          <span className="absolute left-3 top-3 grid text-[12px] font-medium leading-4">
            <span
              data-demo-part="recording"
              className="col-start-1 row-start-1 flex items-center gap-1.5 rounded-full bg-purple-tint py-1 pl-2 pr-2.5 text-purple-text opacity-0"
            >
              <span className="size-1.5 rounded-full bg-purple" />
              Reading timing
            </span>
            <span
              data-demo-part="saved"
              className="col-start-1 row-start-1 flex w-fit items-center gap-1 rounded-full bg-green-tint py-1 pl-1.5 pr-2.5 text-green-text"
            >
              <Check size={12} strokeWidth={2.5} />
              Saved
            </span>
          </span>
        </div>

        {/* Inspector, only when the card is wide enough. */}
        <div className="hidden w-56 shrink-0 flex-col gap-2.5 border-l border-line bg-card px-4 py-3.5 @lg:flex">
          <div className="flex items-center justify-between text-[12px] leading-4">
            <span className="font-medium text-fg-3">Easing</span>
            <span className="font-mono text-fg-2">0.16, 1, 0.3, 1</span>
          </div>
          <div className="rounded-[12px] border border-line bg-canvas p-2.5">
            <svg className="h-11 w-full" viewBox="-6 -6 112 62" preserveAspectRatio="none" fill="none">
              <path d="M 0 50 L 16 0 M 100 0 L 30 0" className="stroke-fg-3" strokeWidth={1} vectorEffect="non-scaling-stroke" />
              <path d="M 0 50 C 16 0, 30 0, 100 0" className="stroke-purple" strokeWidth={2} vectorEffect="non-scaling-stroke" />
            </svg>
          </div>
          <dl className="flex flex-col gap-1 text-[12px] leading-5">
            <div className="flex justify-between">
              <dt className="text-fg-3">Duration</dt>
              <dd className="font-mono text-fg">600 ms</dd>
            </div>
            <div className="flex justify-between">
              <dt className="text-fg-3">Delay</dt>
              <dd className="font-mono text-fg">120 ms</dd>
            </div>
          </dl>
        </div>
      </div>

      {/* Timeline: 720 ms in all, 120 ms of delay, then the move and the fade. */}
      <div className="relative flex flex-col gap-1 border-t border-line bg-card px-4 py-2">
        {[
          { label: "Move", end: 100 },
          { label: "Fade", end: 50 },
        ].map((track) => (
          <div key={track.label} className="flex h-5 items-center gap-3">
            <span className="w-10 shrink-0 text-[12px] leading-4 text-fg-3">{track.label}</span>
            <div className="relative h-1 flex-1 rounded-full bg-line">
              <span
                className="absolute inset-y-0 rounded-full bg-purple"
                style={{ left: "16.7%", right: `${100 - track.end}%` }}
              />
              {[16.7, track.end].map((at) => (
                <span
                  key={at}
                  className="absolute top-1/2 size-2 -translate-x-1/2 -translate-y-1/2 rotate-45 rounded-[2px] bg-purple ring-2 ring-card"
                  style={{ left: `${at}%` }}
                />
              ))}
            </div>
          </div>
        ))}
        {/* The playhead rests at the end of the 720 ms take; the loop sweeps it across the track in real time. */}
        <span className="pointer-events-none absolute inset-y-1 left-[calc(52px+1rem)] right-4 overflow-hidden">
          <span data-demo-part="playhead" className="absolute inset-0 block">
            <span className="absolute inset-y-0 right-0 w-px bg-fg" />
          </span>
        </span>
      </div>
    </Stage>
  );
}

/* Colour. Sample content: the palette of a saved site, so these are the site's colours, not UI colours. */
const PALETTE = [
  { name: "ink", hex: "#16161D" },
  { name: "paper", hex: "#F4F1EA" },
  { name: "coral", hex: "#FF6B4A" },
  { name: "sun", hex: "#FFC94D" },
  { name: "sea", hex: "#2BB3A3" },
  { name: "sky", hex: "#4D8DFF" },
];
const FORMATS = ["CSS", "Tailwind", "JSON", "Figma"];
/** The lines the code shows: three on phones and tablets, four where the artboard is taller. The swatches show all six. */
const CODE_LINES: Record<string, string> = { ink: "flex", coral: "flex", sea: "flex", sky: "hidden lg:flex" };

export function ColoursPreview() {
  return (
    <Stage demo="colour" kind="colour" source={{ domain: "arc.net", icon: "arc" }} run={colourLoop} className="flex flex-col gap-3 p-4">
      <div className="flex items-center justify-between">
        <div className="inline-flex rounded-[10px] bg-elevated p-1">
          {FORMATS.map((f, i) => (
            <span key={f} className={cn("rounded-[8px] px-2 py-1 text-[12px] font-medium leading-4", i === 0 ? "bg-line-strong text-fg" : "text-fg-3")}>
              {f}
            </span>
          ))}
        </div>
        {/* One line always; hidden when the stage is too narrow to hold it beside the tabs (the swatches say it anyway). */}
        <span data-demo-part="count" className="whitespace-nowrap text-[12px] leading-4 text-fg-3 @max-[17rem]:hidden">
          6 colours
        </span>
      </div>

      <div className="flex h-12 shrink-0 gap-1">
        {PALETTE.map((c) => (
          <span
            key={c.name}
            data-demo-part="swatch"
            className="flex-1 origin-bottom rounded-[8px] border border-line first:rounded-l-[12px] last:rounded-r-[12px]"
            style={{ background: c.hex }}
          />
        ))}
      </div>

      <pre className="rounded-[12px] border border-line bg-card p-3 font-mono text-[12px] leading-5 text-fg-2">
        {PALETTE.filter((c) => CODE_LINES[c.name]).map((c) => (
          <span key={c.name} data-demo-part="line" className={cn("items-center gap-2", CODE_LINES[c.name])}>
            <span className="text-fg-3">--{c.name}:</span>
            <span className="size-3 rounded-[4px] border border-line" style={{ background: c.hex }} />
            <span className="text-fg">{c.hex};</span>
          </span>
        ))}
      </pre>
    </Stage>
  );
}

/*
 * Section. A page in a small browser window, its hero picked and saved. The pointer rides a layer the size of
 * the hero block (cursor-track), so the loop can move it in percent of that block at any width.
 */
export function SectionsPreview() {
  return (
    <Stage demo="section" kind="section" source={{ domain: "atlas.studio" }} run={sectionLoop}>
      <div className="absolute inset-x-4 bottom-0 top-4 flex flex-col overflow-hidden rounded-t-[12px] border border-b-0 border-line bg-card">
        <div className="flex h-8 shrink-0 items-center gap-1 border-b border-line px-3">
          {[0, 1, 2].map((i) => (
            <span key={i} className="size-2 rounded-full bg-line-strong" />
          ))}
          <span className="mx-auto rounded-[6px] bg-elevated px-3 text-[12px] leading-5 text-fg-3">atlas.studio</span>
        </div>

        <div className="flex flex-col gap-3 p-3">
          {/* 8 px more under the nav, so the selection label never covers it. */}
          <div className="mb-2 flex items-center justify-between px-1">
            <span className="h-2 w-10 rounded-full bg-fg-3" />
            <span className="flex gap-2">
              {[0, 1, 2].map((i) => (
                <span key={i} className="h-2 w-6 rounded-full bg-line-strong" />
              ))}
            </span>
          </div>

          <div className="relative isolate flex flex-col gap-2 rounded-[8px] p-3">
            {/* The part the pointer is over lights up in blue. */}
            <span data-demo-part="hover" className="absolute inset-0 -z-10 rounded-[8px] bg-blue-tint/40" />
            <span className="h-2.5 w-3/4 rounded-full bg-fg-2" />
            <span className="h-2.5 w-1/2 rounded-full bg-fg-2" />
            <span className="mt-1 h-2 w-2/3 rounded-full bg-line-strong" />
            <span className="mt-2 h-4 w-14 rounded-full bg-fg-3" />

            <span data-demo-part="selection" className="absolute -inset-1 rounded-[10px] border-2 border-blue">
              {["-left-1 -top-1", "-right-1 -top-1", "-bottom-1 -left-1", "-bottom-1 -right-1"].map((pos) => (
                <span key={pos} className={cn("absolute size-2 rounded-[2px] border-2 border-blue bg-canvas", pos)} />
              ))}
              {/* The label sits on the top edge, like an element label in a design tool. */}
              <span data-demo-part="label" className="absolute left-2 top-0 flex h-6 -translate-y-1/2 items-center gap-2 rounded-[6px] bg-blue-tint px-2 text-[12px] font-medium leading-4 text-blue-text">
                <span className="font-mono">section.hero</span>
                <span className="hidden text-fg-3 @2xs:inline">1440 × 640</span>
              </span>
            </span>

            {/* Save section, then Saved once clicked. Both labels share one pill, so its size never changes. */}
            <span
              data-demo-part="button"
              className="absolute bottom-2 right-2 grid h-7 place-items-center rounded-full bg-inverse px-3 text-[12px] font-medium leading-4 text-on-inverse shadow-[0_8px_20px_-8px_rgba(0,0,0,0.5)]"
            >
              <span data-demo-part="save-label" className="col-start-1 row-start-1 flex items-center gap-1 opacity-0">
                <Plus size={12} strokeWidth={2.5} />
                Save section
              </span>
              <span data-demo-part="saved-label" className="col-start-1 row-start-1 flex items-center gap-1">
                <Check size={12} strokeWidth={2.5} />
                Saved
              </span>
            </span>

            <span data-demo-part="cursor-track" className="pointer-events-none absolute inset-0">
              <MousePointer2
                data-demo-part="cursor"
                size={20}
                strokeWidth={1.5}
                className="absolute origin-top-left fill-fg text-canvas drop-shadow-[0_4px_6px_rgba(0,0,0,0.4)]"
                style={{ left: "84%", top: "84%" }}
              />
            </span>
          </div>

          <div className="grid grid-cols-3 gap-2">
            {[0, 1, 2].map((i) => (
              <div key={i} className="flex h-16 flex-col gap-2 rounded-[8px] border border-line p-2">
                <span className="h-6 rounded-[4px] bg-elevated" />
                <span className="h-2 w-2/3 rounded-full bg-line-strong" />
              </div>
            ))}
          </div>
        </div>
      </div>
    </Stage>
  );
}

/* Font. A specimen and the weights the page loads; the glyph shows the selected weight. */
const WEIGHTS = [
  { name: "Regular", weight: 400 },
  { name: "Medium", weight: 500 },
  { name: "Semibold", weight: 600 },
  { name: "Bold", weight: 700 },
];
const SPECIMEN_FONT = '"Geist", var(--font-sans)';
/** The weight the page uses, where the selection rests. */
const USED_WEIGHT = 600;

export function FontsPreview() {
  return (
    <Stage demo="font" kind="font" source={{ domain: "vercel.com", icon: "vercel" }} run={fontLoop} className="flex items-center gap-6 p-5" style={{ fontFamily: SPECIMEN_FONT }}>
      {/* The specimen in the weight the page uses, with Regular and Medium copies on top for the loop to cross fade. */}
      <span className="relative text-[88px] leading-none tracking-[-0.04em] text-fg @xs:text-[104px]">
        <span data-demo-part="glyph" className="font-semibold">
          Aa
        </span>
        <span data-demo-part="glyph-400" className="absolute left-0 top-0 font-normal opacity-0">
          Aa
        </span>
        <span data-demo-part="glyph-500" className="absolute left-0 top-0 font-medium opacity-0">
          Aa
        </span>
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-3">
        <div className="flex flex-col">
          <span className="text-[15px] font-semibold leading-5 text-fg">Geist</span>
          <span className="text-[12px] leading-4 text-fg-3">4 weights, WOFF2</span>
        </div>
        <ul className="relative isolate flex flex-col gap-1">
          {/* The selection, a layer of its own so it can step from row to row. Rests on Semibold (third row). */}
          <span data-demo-part="highlight" className="absolute inset-x-0 top-16 -z-10 h-7 rounded-[8px] bg-indigo-tint" />
          {WEIGHTS.map((w) => {
            const steps = w.weight < 700;
            const row = (selected: boolean) => (
              <>
                <span style={{ fontWeight: w.weight }}>{w.name}</span>
                <span className={cn("font-mono text-[12px]", selected ? "text-indigo-text" : "text-fg-3")}>{w.weight}</span>
              </>
            );
            return (
              <li key={w.weight} className="grid h-7 text-[13px]">
                {/* The plain row, and the selected (indigo) row on top: the loop cross fades them as the selection passes. */}
                <span
                  data-demo-part={steps ? `off-${w.weight}` : undefined}
                  className={cn("col-start-1 row-start-1 flex items-center justify-between px-2 text-fg-2", w.weight === USED_WEIGHT && "opacity-0")}
                >
                  {row(false)}
                </span>
                {steps ? (
                  <span
                    data-demo-part={`on-${w.weight}`}
                    className={cn("col-start-1 row-start-1 flex items-center justify-between px-2 text-indigo-text", w.weight !== USED_WEIGHT && "opacity-0")}
                  >
                    {row(true)}
                  </span>
                ) : null}
              </li>
            );
          })}
        </ul>
      </div>
    </Stage>
  );
}

/* Icon. A set picked from a page, one selected and ready to copy as SVG. */
const ICONS = [Star, Heart, Search, Bell, Sparkles, Camera, Folder, ImageIcon];
const PICKED = 4;

export function IconsPreview() {
  return (
    <Stage demo="icon" kind="icon" source={{ domain: "raycast.com", icon: "raycast" }} run={iconLoop} className="flex flex-col justify-center gap-4 p-5">
      <div className="grid grid-cols-4 gap-2">
        {ICONS.map((Icon, i) => (
          <span key={i} className="relative flex h-12 items-center justify-center rounded-[12px] border border-line bg-card text-fg-2">
            <Icon size={20} strokeWidth={1.75} />
            {i === PICKED ? (
              // The pick: an opaque layer over the tile, so the loop only fades it in and out.
              <span data-demo-part="picked" className="absolute -inset-px rounded-[12px] bg-card">
                <span className="absolute inset-0 flex items-center justify-center rounded-[12px] border border-orange bg-orange-tint text-orange-text">
                  <Icon size={20} strokeWidth={1.75} />
                </span>
              </span>
            ) : null}
          </span>
        ))}
      </div>
      <div data-demo-part="file" className="flex items-center gap-3 rounded-[12px] border border-line bg-card p-2 pr-2">
        <span className="flex size-8 shrink-0 items-center justify-center rounded-[8px] bg-orange-tint text-orange-text">
          <Sparkles size={16} strokeWidth={1.75} />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-[13px] font-medium leading-4 text-fg">sparkles.svg</span>
          <span className="truncate text-[12px] leading-4 text-fg-3">24 × 24, 1 KB</span>
        </span>
        {/* Copy SVG, then Copied. Both labels share one button, so its size never changes. */}
        <span data-demo-part="copy" className="grid h-7 shrink-0 place-items-center rounded-[8px] bg-elevated px-3 text-[12px] font-medium leading-4 text-fg">
          <span data-demo-part="copy-label" className="col-start-1 row-start-1 opacity-0">
            Copy SVG
          </span>
          <span data-demo-part="copied-label" className="col-start-1 row-start-1 flex items-center gap-1">
            <Check size={12} strokeWidth={2.5} className="text-orange-text" />
            Copied
          </span>
        </span>
      </div>
    </Stage>
  );
}

/* Link. The address of the page you are on, saved to the top of the list. */
const LINKS = [
  { letter: "F", title: "A field guide to spacing", domain: "fieldnotes.studio", fresh: true },
  { letter: "S", title: "Why defaults matter", domain: "slow.design", fresh: false },
  { letter: "G", title: "Grids that breathe", domain: "grid.systems", fresh: false },
];

export function LinksPreview() {
  return (
    <Stage demo="link" kind="link" source={{ domain: "fieldnotes.studio" }} run={linkLoop} className="flex flex-col justify-center gap-2.5 p-4">
      <div className="flex h-10 shrink-0 items-center gap-2 rounded-[12px] border border-line bg-card pl-3 pr-1">
        <Globe size={14} strokeWidth={1.75} className="shrink-0 text-fg-3" />
        <span className="min-w-0 flex-1 truncate font-mono text-[12px] leading-4 text-fg-2">fieldnotes.studio/spacing</span>
        <span data-demo-part="button" className="flex h-8 shrink-0 items-center rounded-[8px] bg-teal-tint px-3 text-[12px] font-medium leading-4 text-teal-text">
          Save link
        </span>
      </div>
      <ul className="flex flex-col gap-1">
        {LINKS.map((l) => (
          <li
            key={l.domain}
            data-demo-part={l.fresh ? "new-row" : "old-row"}
            className={cn("flex items-center gap-3 rounded-[12px] border px-2 py-1", l.fresh ? "border-line bg-card" : "border-transparent")}
          >
            <span
              className={cn(
                "flex size-8 shrink-0 items-center justify-center rounded-[8px] text-[13px] font-semibold",
                l.fresh ? "bg-teal-tint text-teal-text" : "bg-elevated text-fg-2",
              )}
            >
              {l.letter}
            </span>
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="truncate text-[13px] font-medium leading-4 text-fg">{l.title}</span>
              <span className="truncate text-[12px] leading-4 text-fg-3">{l.domain}</span>
            </span>
            {l.fresh ? (
              <span data-demo-part="saved" className="flex shrink-0 items-center gap-1 text-[12px] font-medium leading-4 text-teal-text">
                <Check size={14} strokeWidth={2.5} />
                Saved
              </span>
            ) : (
              <span className="shrink-0 text-[12px] leading-4 text-fg-3">2 d</span>
            )}
          </li>
        ))}
      </ul>
    </Stage>
  );
}

/* The video, drawn twice: a compact row under the post on narrow boxes, a card beside it on wide ones. */
function VideoWave({ className }: { className?: string }) {
  return (
    <svg className={cn("absolute inset-0 size-full", className)} viewBox="0 0 100 50" preserveAspectRatio="none" fill="none">
      <path
        d="M 0 40 C 10 4, 18 4, 26 30 S 40 44, 48 24 S 60 18, 68 27 S 82 28, 100 25"
        className="stroke-yellow"
        strokeWidth={2}
        vectorEffect="non-scaling-stroke"
        opacity={0.5}
      />
    </svg>
  );
}

/* Post. A post and a video, each kept as an idea with its link. Side by side on wide boxes; stacked on narrow ones. */
export function PostsPreview() {
  return (
    <Stage demo="post" kind="post" source={{ domain: "x.com", icon: "x" }} run={postLoop}>
      {/* Container queries only reach children, so the layout lives on this inner box. */}
      <div className="flex h-full flex-col items-center gap-2 px-4 pt-4 @xl:flex-row @xl:justify-center @xl:gap-4 @xl:px-5 @xl:pt-0">
        <article data-demo-part="post" className="flex w-full max-w-72 shrink-0 flex-col gap-2.5 rounded-[16px] border border-line bg-card p-3.5 @xl:w-72 @xl:gap-3 @xl:p-4">
          <div className="flex items-center gap-2">
            <span className="flex size-8 items-center justify-center rounded-full bg-yellow-tint text-[12px] font-semibold text-yellow-text">
              MO
            </span>
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="truncate text-[13px] font-medium leading-4 text-fg">Mira Okafor</span>
              <span className="truncate text-[12px] leading-4 text-fg-3">@miramakes</span>
            </span>
            <Favicon name="x" size={16} radius={4} />
          </div>
          <p className="text-[13px] leading-5 text-fg">Motion should feel like it was always there, not added later.</p>
          <span data-demo-part="post-link" className="flex items-center gap-1 text-[12px] leading-4 text-fg-3">
            <Bookmark size={12} strokeWidth={2} className="text-yellow-text" />
            Saved from x.com
          </span>
        </article>

        <div data-demo-part="video" className="flex w-full max-w-72 shrink-0 items-center gap-3 rounded-[14px] border border-line bg-card p-2 @xl:hidden">
          <span className="relative flex h-10 w-16 shrink-0 items-center justify-center overflow-hidden rounded-[8px] bg-elevated">
            <VideoWave />
            <span data-demo-part="play" className="relative flex size-6 items-center justify-center rounded-full bg-inverse text-on-inverse">
              <Play size={10} strokeWidth={2} fill="currentColor" className="translate-x-px" />
            </span>
          </span>
          <span className="flex min-w-0 flex-1 flex-col gap-0.5">
            <span className="truncate text-[13px] font-medium leading-4 text-fg">Springs, not curves</span>
            <span className="flex items-center gap-1 text-[12px] leading-4 text-fg-3">
              <Favicon name="youtube" size={14} radius={4} />
              Studio Mono, 0:42
            </span>
          </span>
        </div>

        <article data-demo-part="video" className="hidden w-72 shrink-0 flex-col gap-2 rounded-[16px] border border-line bg-card p-2 @xl:flex">
          <div className="relative flex h-32 items-center justify-center overflow-hidden rounded-[10px] bg-elevated">
            <VideoWave />
            <span data-demo-part="play" className="relative flex size-10 items-center justify-center rounded-full bg-inverse text-on-inverse">
              <Play size={16} strokeWidth={2} fill="currentColor" className="translate-x-px" />
            </span>
            <span className="absolute bottom-2 right-2 rounded-[6px] bg-canvas px-1 font-mono text-[12px] leading-4 text-fg">0:42</span>
          </div>
          <div className="flex flex-col gap-1 px-2 pb-2">
            <span className="truncate text-[13px] font-medium leading-4 text-fg">Springs, not curves</span>
            <span className="flex items-center gap-1 text-[12px] leading-4 text-fg-3">
              <Favicon name="youtube" size={16} radius={4} />
              Studio Mono
            </span>
          </div>
        </article>
      </div>
    </Stage>
  );
}
