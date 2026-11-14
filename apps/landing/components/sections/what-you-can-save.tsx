import type { ReactNode } from "react";
import { LoopsPause } from "@/components/motion/loops-pause";
import { Reveal } from "@/components/motion/reveal";
import { Favicon, type FaviconName } from "@/components/ui/favicon";
import type { Kind } from "@/components/ui/kind-tag";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { staggerDelay } from "@/lib/motion";
import {
  ColoursPreview,
  FontsPreview,
  IconsPreview,
  LinksPreview,
  MotionPreview,
  PostsPreview,
  SectionsPreview,
} from "./save-previews";

/**
 * One card per kind, all built the same way: the save as the app shows it (artboard, kind chip, source), then a title and one sentence.
 * The card has 8 px of padding so the stage corners (20 px) sit concentric with the card corners (28 px).
 */
function SaveCard({
  title,
  body,
  preview,
  footer,
  wide = false,
}: {
  title: string;
  body: string;
  preview: ReactNode;
  footer?: ReactNode;
  /** Spans two columns on wide screens: the footer moves to the right of the text. */
  wide?: boolean;
}) {
  return (
    // Hover brightens the edge with a ring layer that fades in, and replays the preview's demo (see save-previews).
    <article className="group/save relative flex h-full flex-col rounded-[28px] border border-line bg-card p-2 before:pointer-events-none before:absolute before:-inset-px before:rounded-[28px] before:border before:border-line-strong before:opacity-0 before:transition-opacity before:duration-[380ms] before:ease-snappy before:content-[''] hover:before:opacity-100">
      {preview}
      <div
        className={cn(
          "flex flex-1 flex-col gap-6 px-4 pb-4 pt-5 md:px-6 md:pb-6 md:pt-6",
          wide && "lg:flex-row lg:items-end lg:justify-between lg:gap-10",
        )}
      >
        {/* The kind is on the chip in the preview, as in the app, so the text starts with the title. */}
        <div className="flex flex-col gap-2">
          <h3 className="type-headline text-balance text-fg">{title}</h3>
          <p className="type-card-body max-w-[44ch] text-pretty text-fg-2">{body}</p>
        </div>
        {footer}
      </div>
    </article>
  );
}

const POST_SOURCES: Array<{ name: FaviconName; label: string }> = [
  { name: "x", label: "X" },
  { name: "instagram", label: "Instagram" },
  { name: "linkedin", label: "LinkedIn" },
  { name: "threads", label: "Threads" },
  { name: "substack", label: "Substack" },
  { name: "youtube", label: "YouTube" },
  { name: "tiktok", label: "TikTok" },
];

function PostSources() {
  return (
    <div className="flex shrink-0 flex-col gap-3">
      <p className="type-caption text-fg-3">Some of the places you can save from</p>
      <ul className="flex flex-wrap gap-2">
        {POST_SOURCES.map((s) => (
          <li key={s.name}>
            <Favicon name={s.name} size={28} radius={8} alt={s.label} />
          </li>
        ))}
      </ul>
    </div>
  );
}

/*
 * Bento: three columns on desktop (Motion and Colours, then Sections, Fonts and Icons, then Links and Posts),
 * two on tablets (Motion runs across, Posts sits next to Links), one on phones.
 */
const CARDS: Array<{
  kind: Kind;
  title: string;
  body: string;
  preview: ReactNode;
  footer?: ReactNode;
  span?: string;
  wide?: boolean;
}> = [
  {
    kind: "animation",
    title: "Motion, with its timing",
    body: "Reads the timing of CSS animations and transitions: duration, delay and easing.",
    preview: <MotionPreview />,
    span: "md:col-span-2",
    wide: true,
  },
  {
    kind: "colour",
    title: "Colours, ready to export",
    body: "Take the whole palette of a site as CSS, Tailwind, JSON or Figma variables.",
    preview: <ColoursPreview />,
  },
  {
    kind: "section",
    title: "Sections, with their code",
    body: "Any block of a page, or the whole page, with its HTML and CSS.",
    preview: <SectionsPreview />,
  },
  {
    kind: "font",
    title: "Fonts, with their weights",
    body: "Every font a page uses, from the headings to the small print.",
    preview: <FontsPreview />,
  },
  {
    kind: "icon",
    title: "Images and icons",
    body: "Pictures as they are, and icons as SVG files.",
    preview: <IconsPreview />,
  },
  {
    kind: "link",
    title: "Links, nothing more",
    body: "Just the address, when that is all you need.",
    preview: <LinksPreview />,
  },
  {
    kind: "post",
    title: "Posts and videos, as ideas",
    body: "Keep posts from X, Instagram, LinkedIn, Threads and Substack, and videos from YouTube and TikTok. Each one keeps its link.",
    preview: <PostsPreview />,
    footer: <PostSources />,
    span: "lg:col-span-2",
    wide: true,
  },
];

/** What you can save: a bento with one card per kind of save. */
export function WhatYouCanSave() {
  return (
    <Section id="what-you-can-save" labelledBy="save-title">
      <SectionHeader
        id="save-title"
        eyebrow="What you can save"
        title="Save it with everything inside."
        lead={
          <>
            Point at anything on a page. It comes into your library
            <br className="hidden md:block" /> with its code, its motion timing and the place you found it.
          </>
        }
      />

      <div className="flex w-full flex-col items-end gap-3 md:gap-4">
        <div className="grid w-full grid-cols-1 gap-3 md:grid-cols-2 md:gap-5 lg:grid-cols-3">
          {CARDS.map((c, i) => (
            <Reveal key={c.kind} delay={staggerDelay(i % 3)} className={cn("h-full", c.span)}>
              <SaveCard title={c.title} body={c.body} preview={c.preview} footer={c.footer} wide={c.wide} />
            </Reveal>
          ))}
        </div>
        {/* Every card plays a short loop while it is on screen; this stops them all (WCAG 2.2.2). */}
        <LoopsPause />
      </div>
    </Section>
  );
}
