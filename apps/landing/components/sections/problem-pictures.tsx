import { Bookmark, ChevronRight, Folder, Globe, Heart, ImageIcon, MessageCircle, Search } from "lucide-react";
import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

/*
 * Small pictures of where good finds end up today, one per problem card. Drawn in HTML with the landing tokens,
 * so they follow the theme and stay sharp; decorative (the card text says it in words).
 * Each sits as a framed artboard on a soft panel, like a save in the app, so the page speaks one visual language.
 */

/** The panel and artboard frame shared by the problem cards. */
export function ProblemArtboard({ children }: { children: ReactNode }) {
  return (
    <div aria-hidden="true" className="rounded-[18px] bg-elevated/55 p-3.5">
      <div
        className={cn(
          "relative h-44 overflow-hidden rounded-[10px] bg-canvas text-[12px] leading-4 ring-1 ring-line-strong",
          "shadow-[0_16px_32px_-14px_rgba(0,0,0,0.75),0_2px_6px_-2px_rgba(0,0,0,0.45)]",
          "transition-[translate] duration-[510ms] ease-spring group-hover/problem:-translate-y-1 motion-reduce:transition-none motion-reduce:group-hover/problem:translate-y-0",
        )}
      >
        {children}
      </div>
    </div>
  );
}

/** A small window title bar: traffic lights or an icon, a title and a quiet detail on the right. */
function TitleBar({ icon, title, detail }: { icon: ReactNode; title: string; detail: string }) {
  return (
    <div className="flex h-8 items-center gap-2 border-b border-line bg-card px-3">
      {icon}
      <span className="font-medium text-fg">{title}</span>
      <span className="ml-auto whitespace-nowrap text-fg-3">{detail}</span>
    </div>
  );
}

/* Screenshots: a folder of files nobody named, newest on top, all alike. */
const SHOTS = [
  "Screenshot 2026-03-14 at 10.42.18",
  "Screenshot 2026-03-14 at 10.42.31",
  "Screen Shot 2025-11-02 at 22.07.55",
  "IMG_4021",
  "Screenshot 2025-09-30 at 18.11.04",
  "Screenshot 2025-09-30 at 18.11.09",
];

export function ScreenshotsPicture() {
  return (
    <>
      <TitleBar icon={<Folder size={13} strokeWidth={2} className="shrink-0 text-blue" />} title="Screenshots" detail="1,284 items" />
      <ul className="flex flex-col px-1.5 py-1">
        {SHOTS.map((name, i) => (
          <li key={name} className={cn("flex h-[22px] items-center gap-2 rounded-[5px] px-1.5", i === 2 && "bg-elevated")}>
            <span className="h-3 w-[18px] shrink-0 rounded-[2px] bg-gradient-to-br from-line-strong to-elevated ring-1 ring-line" />
            <span className="truncate text-fg-2">{name}.png</span>
          </li>
        ))}
      </ul>
    </>
  );
}

/* Bookmarks: a long list where half the links are dead. */
const MARKS: Array<{ title: string; status: "ok" | "404" | "gone" }> = [
  { title: "Nice hover on pricing cards", status: "404" },
  { title: "That gradient hero", status: "ok" },
  { title: "Card stack animation", status: "gone" },
  { title: "Type pairing, serif", status: "404" },
  { title: "Footer idea", status: "ok" },
  { title: "Onboarding flow", status: "404" },
];

export function BookmarksPicture() {
  return (
    <>
      <TitleBar icon={<Bookmark size={13} strokeWidth={2} className="shrink-0 text-orange" />} title="Bookmarks" detail="Inspiration, 312" />
      <ul className="flex flex-col px-1.5 py-1">
        {MARKS.map((m) => (
          <li key={m.title} className="flex h-[22px] items-center gap-2 px-1.5">
            <Globe size={12} strokeWidth={2} className="shrink-0 text-fg-3" />
            <span className={cn("truncate", m.status === "ok" ? "text-fg-2" : "text-fg-3 line-through decoration-line-strong")}>{m.title}</span>
            {m.status !== "ok" ? (
              <span className="ml-auto shrink-0 rounded-[4px] bg-[var(--cv-accent-red-tint)] px-1 font-mono text-[var(--cv-accent-red-text)]">
                {m.status === "404" ? "404" : "Gone"}
              </span>
            ) : null}
          </li>
        ))}
      </ul>
    </>
  );
}

/* Saved posts: a grid of look alike posts and a search that finds nothing. */
const TILES = [
  "from-purple-tint to-blue-tint",
  "from-pink-tint to-orange-tint",
  "from-teal-tint to-green-tint",
  "from-yellow-tint to-orange-tint",
  "from-blue-tint to-indigo-tint",
  "from-pink-tint to-purple-tint",
];

export function SavedPostsPicture() {
  return (
    <>
      <div className="flex h-8 items-center gap-2 border-b border-line bg-card px-3">
        <Search size={12} strokeWidth={2} className="shrink-0 text-fg-3" />
        <span className="truncate text-fg">that blue button</span>
        <span className="ml-auto whitespace-nowrap text-fg-3">No results</span>
      </div>
      <div className="grid grid-cols-3 gap-1.5 p-2">
        {TILES.map((g, i) => (
          <div key={g + i} className={cn("flex h-[58px] flex-col justify-end gap-1 rounded-[6px] bg-gradient-to-br p-1.5 opacity-80", g)}>
            {i % 3 === 1 ? <ImageIcon size={12} strokeWidth={2} className="text-fg-3" /> : null}
            <span className="h-1 w-3/4 rounded-full bg-fg-3/40" />
            <span className="flex items-center gap-1 text-fg-3">
              {i % 2 ? <Heart size={10} strokeWidth={2} /> : <MessageCircle size={10} strokeWidth={2} />}
            </span>
          </div>
        ))}
      </div>
    </>
  );
}

/* Dev tools: the Styles pane, the timing lost in a pile of CSS. */
const CSS: Array<[string, string] | string> = [
  ".card:hover {",
  ["transform", "translateY(-4px)"],
  ["box-shadow", "0 12px 24px rgb(0 0 0/.2)"],
  ["transition", "all .3s cubic-bezier(.2,.8,.2,1)"],
  "}",
  ".card {",
  ["border-radius", "16px"],
  ["will-change", "transform"],
];

export function DevToolsPicture() {
  return (
    <>
      <div className="flex h-8 items-center gap-3 border-b border-line bg-card px-3 text-fg-3">
        <span>Elements</span>
        <span className="border-b-2 border-blue pb-[7px] pt-[9px] font-medium text-fg">Styles</span>
        <span>Computed</span>
        <ChevronRight size={12} strokeWidth={2} className="ml-auto" />
      </div>
      <pre className="whitespace-pre px-3 py-2 font-mono text-[12px] leading-[18px] text-fg-2">
        {CSS.map((line, i) =>
          typeof line === "string" ? (
            <span key={i} className="block text-fg">
              {line}
            </span>
          ) : (
            <span key={i} className={cn("block pl-3", i === 3 && "bg-yellow-tint")}>
              <span className="text-pink-text">{line[0]}</span>
              <span className="text-fg-3">: </span>
              <span className="text-fg">{line[1]}</span>
              <span className="text-fg-3">;</span>
            </span>
          ),
        )}
      </pre>
    </>
  );
}
