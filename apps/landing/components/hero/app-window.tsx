import {
  ChevronRight,
  Clock,
  Crosshair,
  Droplet,
  Folder,
  Globe,
  LayoutGrid,
  Layers,
  List,
  MessageCircle,
  PanelsTopLeft,
  Play,
  Plus,
  Search,
  Settings,
  Star,
  Type,
} from "lucide-react";
import type { ComponentType, CSSProperties, ReactNode } from "react";
import { preload } from "react-dom";
import { Favicon, type FaviconName } from "@/components/ui/favicon";
import { cn } from "@/lib/cn";
import { SAVES, type SaveKind } from "./hero-state";

/*
 * The CreativeVault library window, drawn in HTML so it shows the app as it is now: saves as Collect UI style
 * cards (the saved thing as a framed artboard on a soft panel, a kind chip and the source at the bottom).
 *
 * It is laid out on a 1000 x 625 design grid and scales like a picture: every size is a multiple of --u, one
 * design pixel, which is 1/1000 of the window's width (a container query unit). The artwork of each save is cropped
 * from the old library picture (public/images/hero-library), so there are no new image files.
 * The picker in TiltPicture uses CARD_GRID to point at the cards.
 */

const u = (n: number) => `calc(var(--u) * ${n})`;

/** Design size of the window. */
export const WINDOW = { width: 1000, height: 625 };

/** Card layout in design pixels: the grid starts at (208, 154), cards are 245.3 x 188 with 12 px gaps. */
const CARD = { left: 208, top: 154, width: 245.33, height: 188, gap: 12 };

/** The cards as fractions of the window, for the picker: first card's box and the step to the next column and row. */
export const CARD_GRID = {
  left: CARD.left / WINDOW.width,
  top: CARD.top / WINDOW.height,
  width: CARD.width / WINDOW.width,
  height: CARD.height / WINDOW.height,
  colStep: (CARD.width + CARD.gap) / WINDOW.width,
  rowStep: (CARD.height + CARD.gap) / WINDOW.height,
};

/** Where each save's artwork sits in hero-library (1792 x 1120): the thumbnail's top left corner. Thumbnails are 417 x 260. */
const ART: Array<[number, number]> = [
  [393, 296],
  [855, 296],
  [1317, 296],
  [393, 670],
  [855, 670],
  [1317, 670],
  [393, 1044],
  [855, 1044],
  [1317, 1044],
];

const SOURCES: Array<{ domain: string; icon: FaviconName }> = [
  { domain: "linear.app", icon: "linear" },
  { domain: "framer.com", icon: "framer" },
  { domain: "stripe.com", icon: "stripe" },
  { domain: "vercel.com", icon: "vercel" },
  { domain: "vercel.com", icon: "vercel" },
  { domain: "arc.net", icon: "arc" },
];

const KIND_ICON: Record<SaveKind, { Icon: ComponentType<{ style?: CSSProperties; strokeWidth?: number }>; accent: string; label: string }> = {
  section: { Icon: PanelsTopLeft, accent: "text-blue-text", label: "Section" },
  animation: { Icon: Play, accent: "text-purple-text", label: "Animation" },
  colour: { Icon: Droplet, accent: "text-pink-text", label: "Colour" },
  font: { Icon: Type, accent: "text-indigo-text", label: "Font" },
};

const icon = (n: number): CSSProperties => ({ width: u(n), height: u(n) });

/** Artboard width inside a card (14 px inset on each side) and the scale of the 417 px thumbnail into it. */
const ART_W = CARD.width - 28;
const ART_H = 136;
const ART_SCALE = ART_W / 417;

function Artboard({ index }: { index: number }) {
  const [x, y] = ART[index];
  return (
    <span
      className="app-art block bg-elevated ring-1 ring-line-strong"
      style={{
        width: u(ART_W),
        height: u(ART_H),
        borderRadius: u(8),
        backgroundSize: `${u(1792 * ART_SCALE)} ${u(1120 * ART_SCALE)}`,
        backgroundPosition: `${u(-x * ART_SCALE)} ${u(-y * ART_SCALE)}`,
        boxShadow: `0 ${u(8)} ${u(18)} ${u(-8)} rgb(0 0 0 / 0.7), 0 ${u(1)} ${u(3)} rgb(0 0 0 / 0.4)`,
      }}
    />
  );
}

function Chip({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <span
      className={cn("flex items-center bg-card text-fg-2 ring-1 ring-line", className)}
      style={{ height: u(20), gap: u(5), paddingInline: u(6), borderRadius: u(5), fontSize: u(9.5), lineHeight: 1 }}
    >
      {children}
    </span>
  );
}

function Card({ index }: { index: number }) {
  const save = SAVES[index];
  const kind = save ? KIND_ICON[save.kind] : null;
  const source = SOURCES[index];
  const col = index % 3;
  const row = Math.floor(index / 3);
  return (
    <span
      className="absolute flex flex-col bg-elevated/55"
      style={{
        left: u(CARD.left - 184 + col * (CARD.width + CARD.gap)),
        top: u(CARD.top - 8 + row * (CARD.height + CARD.gap)),
        width: u(CARD.width),
        height: u(CARD.height),
        borderRadius: u(10),
      }}
    >
      <span className="flex justify-center" style={{ padding: u(14), paddingBottom: u(10) }}>
        <Artboard index={index} />
      </span>
      {kind && source ? (
        <span className="mt-auto flex items-center justify-between" style={{ padding: u(6) }}>
          <Chip className="font-mono font-medium uppercase">
            <span className={cn("flex", kind.accent)}>
              <kind.Icon style={icon(9)} strokeWidth={2.4} />
            </span>
            {kind.label}
          </Chip>
          <Chip>
            <span className="text-fg-3">From</span>
            <Favicon name={source.icon} size={12} className="!size-[calc(var(--u)*11)] !rounded-[calc(var(--u)*3)]" />
            {source.domain}
          </Chip>
        </span>
      ) : null}
    </span>
  );
}

const LIBRARY: Array<{ label: string; count: number; Icon: ComponentType<{ style?: CSSProperties; strokeWidth?: number; className?: string }>; tint: string }> = [
  { label: "All saves", count: 248, Icon: LayoutGrid, tint: "text-blue" },
  { label: "Recent", count: 12, Icon: Clock, tint: "text-blue" },
  { label: "Starred", count: 9, Icon: Star, tint: "text-yellow" },
  { label: "Content", count: 105, Icon: MessageCircle, tint: "text-blue" },
  { label: "Websites", count: 37, Icon: Globe, tint: "text-blue" },
];

const SPACES: Array<{ label: string; count: number; tint: string }> = [
  { label: "Inspiration", count: 128, tint: "text-blue" },
  { label: "Brand, DesignCheer", count: 42, tint: "text-pink" },
  { label: "Clients", count: 8, tint: "text-green" },
  { label: "Motion", count: 21, tint: "text-orange" },
  { label: "Type studies", count: 17, tint: "text-purple" },
];

const FILTERS = ["All", "Sections", "Animations", "Images", "Icons", "Fonts", "Colours"];

function Row({ children, selected = false }: { children: ReactNode; selected?: boolean }) {
  return (
    <span
      className={cn("flex items-center text-fg-2", selected && "bg-elevated text-fg")}
      style={{ height: u(24), gap: u(8), paddingInline: u(8), borderRadius: u(6), fontSize: u(11.5) }}
    >
      {children}
    </span>
  );
}

function Sidebar() {
  return (
    <span className="absolute inset-y-0 left-0 flex flex-col" style={{ width: u(176), padding: u(10), paddingTop: u(12) }}>
      <span className="flex" style={{ gap: u(6), paddingLeft: u(4) }}>
        {["bg-[var(--cv-accent-red-solid)]", "bg-[var(--cv-accent-yellow-solid)]", "bg-green"].map((c) => (
          <span key={c} className={cn("block rounded-full", c)} style={icon(9)} />
        ))}
      </span>
      <span
        className="flex items-center bg-elevated/70 text-fg-3 ring-1 ring-line"
        style={{ marginTop: u(14), height: u(26), gap: u(6), paddingInline: u(8), borderRadius: u(7), fontSize: u(11) }}
      >
        <Search style={icon(11)} strokeWidth={2} />
        <span className="flex-1">Search</span>
        <span className="text-fg-3" style={{ fontSize: u(9.5) }}>
          ⌘K
        </span>
      </span>
      <span className="font-medium text-fg-3" style={{ marginTop: u(18), marginBottom: u(4), paddingLeft: u(8), fontSize: u(10.5) }}>
        Library
      </span>
      {LIBRARY.map((l, i) => (
        <Row key={l.label} selected={i === 0}>
          <l.Icon style={icon(12)} strokeWidth={2} className={l.tint} />
          <span className="flex-1">{l.label}</span>
          <span className="tabular-nums text-fg-3" style={{ fontSize: u(10) }}>
            {l.count}
          </span>
        </Row>
      ))}
      <span className="flex items-center justify-between font-medium text-fg-3" style={{ marginTop: u(16), marginBottom: u(4), paddingInline: u(8), fontSize: u(10.5) }}>
        Spaces
        <Plus style={icon(11)} strokeWidth={2} />
      </span>
      {SPACES.map((s) => (
        <Row key={s.label}>
          <ChevronRight style={{ ...icon(9), marginLeft: u(-4), marginRight: u(-4) }} strokeWidth={2} className="text-fg-3" />
          <Folder style={icon(12)} strokeWidth={2} className={s.tint} />
          <span className="flex-1 truncate">{s.label}</span>
          <span className="tabular-nums text-fg-3" style={{ fontSize: u(10) }}>
            {s.count}
          </span>
        </Row>
      ))}
      <span className="mt-auto flex flex-col bg-card ring-1 ring-line" style={{ gap: u(8), padding: u(10), borderRadius: u(10) }}>
        <span className="font-medium text-fg" style={{ fontSize: u(11) }}>
          8 free saves left
        </span>
        <span className="flex items-center justify-center rounded-full bg-inverse font-medium text-on-inverse" style={{ height: u(24), fontSize: u(10.5) }}>
          Unlock for 49 €
        </span>
      </span>
      <span className="flex items-center text-fg-2" style={{ marginTop: u(10), gap: u(8), paddingInline: u(8), fontSize: u(11) }}>
        <Settings style={icon(12)} strokeWidth={2} />
        Settings
      </span>
    </span>
  );
}

function Content() {
  return (
    <span
      className="absolute overflow-hidden bg-card ring-1 ring-line"
      style={{ left: u(184), top: u(8), right: u(8), bottom: u(8), borderRadius: u(10) }}
    >
      {/* Toolbar */}
      <span className="absolute flex items-center justify-between" style={{ left: u(16), right: u(12), top: u(10), height: u(28) }}>
        <span className="font-semibold text-fg" style={{ fontSize: u(11.5) }}>
          All saves
        </span>
        <span className="flex items-center" style={{ gap: u(8) }}>
          <span className="flex items-center bg-canvas/70 ring-1 ring-line" style={{ padding: u(2), gap: u(2), borderRadius: u(999) }}>
            {[
              { label: "List", Icon: List },
              { label: "Grid", Icon: LayoutGrid },
              { label: "Stack", Icon: Layers },
            ].map((v) => (
              <span
                key={v.label}
                className={cn("flex items-center", v.label === "Grid" ? "bg-elevated text-fg" : "text-fg-2")}
                style={{ height: u(22), gap: u(5), paddingInline: u(9), borderRadius: u(999), fontSize: u(10.5) }}
              >
                <v.Icon style={icon(11)} strokeWidth={2} />
                {v.label}
              </span>
            ))}
          </span>
          <span className="flex items-center bg-inverse font-medium text-on-inverse" style={{ height: u(26), gap: u(5), paddingInline: u(11), borderRadius: u(999), fontSize: u(10.5) }}>
            <Crosshair style={icon(11)} strokeWidth={2} />
            Capture
          </span>
        </span>
      </span>
      {/* Header */}
      <span className="absolute flex flex-col" style={{ left: u(24), top: u(50), gap: u(3) }}>
        <span className="font-bold tracking-[-0.02em] text-fg" style={{ fontSize: u(25), lineHeight: 1.1 }}>
          All saves
        </span>
        <span className="text-fg-3" style={{ fontSize: u(11.5) }}>
          248 saves in 5 spaces
        </span>
      </span>
      {/* Filters */}
      <span className="absolute flex" style={{ left: u(24), top: u(110), gap: u(6) }}>
        {FILTERS.map((f, i) => (
          <span
            key={f}
            className={cn("flex items-center rounded-full", i === 0 ? "bg-inverse text-on-inverse" : "text-fg-2 ring-1 ring-line")}
            style={{ height: u(22), paddingInline: u(10), fontSize: u(10.5) }}
          >
            {f}
          </span>
        ))}
      </span>
      {/* Saves: two rows, and the top of a third that runs under the window's edge. */}
      {ART.map((_, i) => (
        <Card key={i} index={i} />
      ))}
      <span
        className="pointer-events-none absolute inset-x-0 bottom-0 bg-gradient-to-t from-card to-transparent"
        style={{ height: u(56) }}
      />
    </span>
  );
}

/**
 * The window. Decorative as a whole picture: it carries one description for assistive technology
 * (role="img" and `label`), and its parts are not read out.
 */
export function AppWindow({ label, className }: { label: string; className?: string }) {
  // The cards' artwork is the first thing worth loading in the hero.
  preload("/images/hero-library.avif", { as: "image", type: "image/avif", fetchPriority: "high" });
  return (
    <div role="img" aria-label={label} className={cn("@container/window relative w-full", className)}>
      <div
        className="relative w-full select-none overflow-hidden bg-black/45 font-sans in-data-[theme=light]:bg-elevated"
        style={{ "--u": "calc(100cqw / 1000)", aspectRatio: `${WINDOW.width} / ${WINDOW.height}` } as CSSProperties}
      >
        <Sidebar />
        <Content />
      </div>
    </div>
  );
}
