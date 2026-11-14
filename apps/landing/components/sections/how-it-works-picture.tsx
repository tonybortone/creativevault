import {
  ChevronLeft,
  ChevronRight,
  Droplet,
  Folder,
  ImageIcon,
  Layers,
  Link,
  MousePointer2,
  PanelsTopLeft,
  Play,
  Puzzle,
  Search,
  Settings,
  Type,
} from "lucide-react";
import type { ComponentType, CSSProperties } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { Favicon } from "@/components/ui/favicon";
import { box, Scaled, u } from "@/components/ui/scaled";
import { cn } from "@/lib/cn";

/*
 * How it works, drawn in HTML so it shows the helper as it is now (labels, picker and Save to from
 * apps/extension) and the real shortcut, and stays sharp at every size. Two drawings:
 * the browser with the helper at work (wide screens) and the helper's popup alone (phones).
 * The website in the browser is drawn in fixed light colours: it is somebody's site, not our UI.
 */

const SHORTCUT = "⌃ ⇧ C";

type IconType = ComponentType<{ style?: CSSProperties; strokeWidth?: number; className?: string }>;

/**
 * The one click actions, as the popup lists them (apps/extension/src/popup/main.ts). Motion is worded as 1.0
 * works: it reads the timing and records no video (the popup still says "Record an animation and its timing").
 */
const ACTIONS: Array<{ title: string; text: string; Icon: IconType; tint: string }> = [
  { title: "Section", text: "A block of the page, with its code", Icon: PanelsTopLeft, tint: "bg-blue-tint text-blue-text" },
  { title: "Motion", text: "The timing of an animation", Icon: Play, tint: "bg-purple-tint text-purple-text" },
  { title: "Fonts", text: "Every font this page uses", Icon: Type, tint: "bg-indigo-tint text-indigo-text" },
  { title: "Colours", text: "The whole colour palette", Icon: Droplet, tint: "bg-pink-tint text-pink-text" },
  { title: "Images and icons", text: "Pictures and SVG icons on the page", Icon: ImageIcon, tint: "bg-green-tint text-green-text" },
  { title: "Whole page", text: "A full page screenshot with its code", Icon: Layers, tint: "bg-orange-tint text-orange-text" },
  { title: "Link", text: "Just bookmark this page", Icon: Link, tint: "bg-teal-tint text-teal-text" },
];

/** The helper's popup, 300 design pixels wide. Uses the landing tokens, so it follows the theme like the real one. */
function HelperPopup({ className, style }: { className?: string; style?: CSSProperties }) {
  return (
    <span
      className={cn("flex flex-col bg-card text-fg ring-1 ring-line-strong", className)}
      style={{
        width: u(300),
        padding: u(12),
        gap: u(10),
        borderRadius: u(14),
        boxShadow: `0 ${u(18)} ${u(40)} ${u(-12)} rgb(0 0 0 / 0.55)`,
        ...style,
      }}
    >
      <span className="flex items-center" style={{ gap: u(8) }}>
        <AppIcon size={u(20)} />
        <span className="font-semibold" style={{ fontSize: u(13) }}>
          CreativeVault
        </span>
        <Settings className="ml-auto text-fg-2" style={box(14)} strokeWidth={2} />
      </span>
      <span className="flex items-center bg-elevated/70" style={{ height: u(34), gap: u(8), paddingInline: u(10), borderRadius: u(9) }}>
        <Favicon name="linear" size={16} className="!size-[calc(var(--u)*16)] !rounded-[calc(var(--u)*4)]" />
        <span style={{ fontSize: u(12) }}>linear.app</span>
        <span className="ml-auto flex items-center text-green-text" style={{ gap: u(5), fontSize: u(10.5) }}>
          <span className="block rounded-full bg-green" style={box(6)} />
          Ready to capture
        </span>
      </span>
      <span
        className="flex items-center justify-center rounded-full bg-inverse font-medium text-on-inverse"
        style={{ height: u(32), gap: u(6), fontSize: u(12) }}
      >
        <MousePointer2 style={box(12)} strokeWidth={2} />
        Pick something on this page
      </span>
      <span className="flex items-center text-fg-3" style={{ gap: u(6), fontSize: u(10.5) }}>
        Hover anything, click to save it. Shortcut
        <span className="rounded bg-elevated font-mono text-fg-2 ring-1 ring-line" style={{ paddingInline: u(5), paddingBlock: u(1.5), fontSize: u(10), borderRadius: u(4) }}>
          {SHORTCUT}
        </span>
      </span>
      <span className="font-medium text-fg-2" style={{ fontSize: u(11), marginTop: u(2) }}>
        Or save in one click
      </span>
      <span className="flex flex-col" style={{ gap: u(2), marginInline: u(-4) }}>
        {ACTIONS.map((a, i) => (
          <span key={a.title} className={cn("flex items-center", i === 0 && "bg-elevated")} style={{ gap: u(10), padding: u(5), paddingInline: u(6), borderRadius: u(9) }}>
            <span className={cn("flex shrink-0 items-center justify-center", a.tint)} style={{ ...box(26), borderRadius: u(7) }}>
              <a.Icon style={box(13)} strokeWidth={2} />
            </span>
            <span className="flex min-w-0 flex-col" style={{ gap: u(1) }}>
              <span className="font-medium text-fg" style={{ fontSize: u(11.5), lineHeight: 1.25 }}>
                {a.title}
              </span>
              <span className="text-fg-3" style={{ fontSize: u(10), lineHeight: 1.3 }}>
                {a.text}
              </span>
            </span>
          </span>
        ))}
      </span>
      <span className="flex items-center justify-between border-t border-line" style={{ paddingTop: u(10), fontSize: u(10.5) }}>
        <span className="text-fg-3">8 free saves left</span>
        <span className="flex text-blue-text" style={{ gap: u(10) }}>
          <span>How it works</span>
          <span>Open library ↗</span>
        </span>
      </span>
    </span>
  );
}

const SPACES: Array<{ name: string; count: number; tint: string }> = [
  { name: "Inspiration", count: 128, tint: "text-blue" },
  { name: "Brand, DesignCheer", count: 42, tint: "text-pink" },
  { name: "Clients", count: 8, tint: "text-green" },
  { name: "Motion", count: 21, tint: "text-orange" },
];

const MODES = ["Section", "Motion", "Image", "Icon", "Fonts", "Colours", "Page"];

/** The website: a light page with a hero, under the helper. Fixed light colours, it is not our UI. */
function Page() {
  return (
    <span className="absolute inset-x-0 bottom-0 bg-white" style={{ top: u(72) }}>
      {/* Its nav */}
      <span className="absolute flex items-center" style={{ left: u(60), top: u(22), gap: u(8) }}>
        <span className="block rounded-full bg-neutral-900" style={box(13)} />
        <span className="font-semibold text-neutral-900" style={{ fontSize: u(14) }}>
          Linear
        </span>
      </span>
      <span className="absolute flex text-neutral-500" style={{ left: u(330), top: u(24), gap: u(28), fontSize: u(11) }}>
        <span>Product</span>
        <span>Method</span>
        <span>Customers</span>
        <span>Pricing</span>
      </span>
      {/* Its hero, the part being picked */}
      <span className="absolute flex flex-col items-center text-center" style={{ left: u(130), top: u(106), width: u(500), gap: u(14) }}>
        <span className="font-bold tracking-[-0.035em] text-neutral-900" style={{ fontSize: u(42), lineHeight: 1.08 }}>
          Plan the present.
          <br />
          Build the future.
        </span>
        <span className="text-neutral-500" style={{ fontSize: u(13) }}>
          A purpose built tool for planning and building products.
        </span>
        <span className="flex" style={{ gap: u(8), marginTop: u(4) }}>
          <span className="flex items-center rounded-full bg-neutral-900 font-medium text-white" style={{ height: u(32), paddingInline: u(16), fontSize: u(12) }}>
            Get started
          </span>
          <span className="flex items-center rounded-full bg-neutral-100 font-medium text-neutral-800" style={{ height: u(32), paddingInline: u(16), fontSize: u(12) }}>
            Contact
          </span>
        </span>
      </span>
      {/* Its cards */}
      {[
        "from-sky-100 to-indigo-100",
        "from-rose-100 to-amber-50",
        "from-emerald-50 to-teal-100",
      ].map((g, i) => (
        <span
          key={g}
          className={cn("absolute flex flex-col bg-gradient-to-br ring-1 ring-black/5", g)}
          style={{ left: u(70 + i * 210), top: u(372), width: u(190), height: u(150), gap: u(8), padding: u(16), borderRadius: u(14) }}
        >
          <span className="block bg-white/80" style={{ width: u(64), height: u(46), borderRadius: u(8) }} />
          <span className="mt-auto block bg-neutral-900/80" style={{ width: u(110), height: u(8), borderRadius: u(4) }} />
          <span className="block bg-neutral-400/60" style={{ width: u(140), height: u(5), borderRadius: u(3) }} />
        </span>
      ))}
    </span>
  );
}

/** The picker on the page: the blue box around the hero, its label, and Save to, as the helper draws them. */
function Picker() {
  return (
    <>
      <span
        className="absolute border-blue bg-blue/[0.07]"
        style={{ left: u(118), top: u(72 + 94), width: u(524), height: u(208), borderWidth: u(2), borderRadius: u(12) }}
      />
      <span
        className="absolute flex items-center bg-blue font-medium text-white"
        style={{ left: u(118), top: u(72 + 64), height: u(24), paddingInline: u(9), borderRadius: u(7), fontSize: u(11) }}
      >
        Section · 1440 × 640
      </span>
      {/* Save to: the space picker that opens on click */}
      <span className="absolute flex flex-col" style={{ left: u(392), top: u(72 + 314), width: u(250), gap: u(6) }}>
        <span
          className="flex items-center bg-white text-neutral-400 ring-1 ring-neutral-200"
          style={{ height: u(34), gap: u(8), paddingInline: u(12), borderRadius: u(999), fontSize: u(12), boxShadow: `0 ${u(1)} ${u(2)} rgb(0 0 0 / 0.06)` }}
        >
          <Search style={box(13)} strokeWidth={2} />
          Save to…
        </span>
        <span
          className="flex flex-col bg-white ring-1 ring-neutral-200"
          style={{ padding: u(5), gap: u(2), borderRadius: u(14), boxShadow: `0 ${u(14)} ${u(30)} ${u(-8)} rgb(0 0 0 / 0.22)` }}
        >
          {SPACES.map((s, i) => (
            <span key={s.name} className={cn("flex items-center text-neutral-600", i === 0 && "bg-neutral-100 text-neutral-900")} style={{ height: u(30), gap: u(8), paddingInline: u(9), borderRadius: u(9), fontSize: u(12) }}>
              <Folder style={box(13)} strokeWidth={2} className={s.tint} />
              <span className="flex-1">{s.name}</span>
              <span className="font-mono text-neutral-400" style={{ fontSize: u(10.5) }}>
                {s.count}
              </span>
            </span>
          ))}
        </span>
      </span>
      {/* The capture bar: what to save */}
      <span
        className="absolute flex bg-neutral-900"
        style={{ left: u(110), top: u(72 + 560), padding: u(5), gap: u(3), borderRadius: u(999), boxShadow: `0 ${u(12)} ${u(30)} rgb(0 0 0 / 0.25)` }}
      >
        {MODES.map((m, i) => (
          <span
            key={m}
            className={cn("flex items-center font-medium", i === 0 ? "bg-white text-neutral-900" : "text-neutral-400")}
            style={{ height: u(26), paddingInline: u(12), borderRadius: u(999), fontSize: u(11) }}
          >
            {m}
          </span>
        ))}
      </span>
    </>
  );
}

/** Chrome's tab strip and toolbar, light. */
function Chrome() {
  return (
    <>
      <span className="absolute inset-x-0 top-0 bg-neutral-200" style={{ height: u(38) }}>
        <span className="absolute flex" style={{ left: u(14), top: u(14), gap: u(7) }}>
          {["bg-[var(--cv-accent-red-solid)]", "bg-[var(--cv-accent-yellow-solid)]", "bg-green"].map((c) => (
            <span key={c} className={cn("block rounded-full", c)} style={box(11)} />
          ))}
        </span>
        <span
          className="absolute flex items-center bg-white text-neutral-700"
          style={{ left: u(80), top: u(7), width: u(220), height: u(31), gap: u(7), paddingInline: u(10), borderTopLeftRadius: u(9), borderTopRightRadius: u(9), fontSize: u(11) }}
        >
          <Favicon name="linear" size={14} className="!size-[calc(var(--u)*14)] !rounded-full" />
          Linear · Plan the present
        </span>
      </span>
      <span className="absolute inset-x-0 flex items-center border-b border-neutral-200 bg-white" style={{ top: u(38), height: u(34), gap: u(10), paddingInline: u(14) }}>
        <ChevronLeft style={box(14)} strokeWidth={2} className="text-neutral-400" />
        <ChevronRight style={box(14)} strokeWidth={2} className="text-neutral-300" />
        <span className="flex flex-1 items-center bg-neutral-100 text-neutral-700" style={{ height: u(24), paddingInline: u(12), borderRadius: u(999), fontSize: u(11) }}>
          linear.app
        </span>
        <Puzzle style={box(14)} strokeWidth={2} className="text-neutral-400" />
        {/* The helper's icon, open */}
        <span className="flex items-center justify-center rounded-full bg-blue/15" style={box(26)}>
          <AppIcon size={u(16)} />
        </span>
        <span className="block rounded-full bg-gradient-to-br from-orange-400 to-rose-500" style={box(20)} />
      </span>
    </>
  );
}

const LABEL =
  "The CreativeVault helper at work on linear.app in Chrome: the hero of the page is outlined in blue with the label Section, 1440 by 640, the Save to list offers spaces like Inspiration, and the helper's popup offers Pick something on this page, the shortcut Control Shift C, and one click saves for a section, motion, fonts, colours, images, the whole page or the link.";

/** Wide screens: the browser with the helper at work. */
export function HowItWorksBrowser() {
  return (
    <Scaled width={1120} height={700} label={LABEL} innerClassName="bg-white">
      <Page />
      <Picker />
      <Chrome />
      <HelperPopup className="absolute" style={{ left: u(800), top: u(82) }} />
    </Scaled>
  );
}

/** Phones: the helper's popup alone, filling the column. */
export function HowItWorksPopup() {
  return (
    <Scaled
      width={300}
      label="The CreativeVault helper in Chrome: Pick something on this page, the shortcut Control Shift C, and one click saves for a section, motion, fonts, colours, images, the whole page or the link."
    >
      <HelperPopup />
    </Scaled>
  );
}
