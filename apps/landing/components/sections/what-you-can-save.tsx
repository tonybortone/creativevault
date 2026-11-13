import { Reveal } from "@/components/motion/reveal";
import { Favicon, type FaviconName } from "@/components/ui/favicon";
import { KindTag, type Kind } from "@/components/ui/kind-tag";
import { Picture } from "@/components/ui/picture";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { stagger } from "@/lib/motion";

function BigCard({
  kind,
  title,
  body,
  shot,
  alt,
}: {
  kind: Kind;
  title: string;
  body: string;
  shot: string;
  alt: string;
}) {
  return (
    <article className="flex h-full flex-col gap-6 overflow-hidden rounded-[28px] border border-line bg-card pt-6 md:gap-8 md:pt-9">
      <div className="flex flex-col gap-3 px-6 md:px-9">
        <KindTag kind={kind} size="lg" />
        <div className="flex flex-col gap-2">
          <h3 className="type-headline text-fg">{title}</h3>
          <p className="type-body text-fg-2">{body}</p>
        </div>
      </div>
      {/* The shot is cropped by the card: it starts 36 px in and runs off the right edge (Figma). */}
      <div className="mt-auto pl-6 md:pl-0">
        <Picture name={shot} alt={alt} width={1096} height={760} />
      </div>
    </article>
  );
}

const TILES: Array<{ kind: Kind; image: string; title: string; body: string }> = [
  { kind: "section", image: "tile-section", title: "Sections", body: "Any block of a page, or the whole page, with its HTML and CSS." },
  { kind: "font", image: "tile-font", title: "Fonts", body: "Every font a page uses, with its weights." },
  { kind: "icon", image: "tile-icon", title: "Images and icons", body: "Pictures, and icons as SVG files." },
  { kind: "link", image: "tile-link", title: "Links", body: "Just the address, when that is all you need." },
];

const POST_SOURCES: Array<{ name: FaviconName; label: string }> = [
  { name: "x", label: "X" },
  { name: "instagram", label: "Instagram" },
  { name: "linkedin", label: "LinkedIn" },
  { name: "threads", label: "Threads" },
  { name: "substack", label: "Substack" },
  { name: "youtube", label: "YouTube" },
  { name: "tiktok", label: "TikTok" },
];

/** What you can save: a bento of real app shots. */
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
            <br className="hidden md:block" /> with its code, its motion and the place you found it.
          </>
        }
      />

      <div className="flex w-full flex-col gap-3 md:gap-5">
        <div className="grid grid-cols-1 gap-3 md:gap-5 lg:grid-cols-2">
          <Reveal className="h-full">
            <BigCard
              kind="animation"
              title="Motion, with its timing"
              body="Record any animation. Duration, delay and easing come with it."
              shot="shot-motion"
              alt="The Stripe mesh animation saved in the CreativeVault library, with its timeline and keyframes."
            />
          </Reveal>
          <Reveal className="h-full" delay={stagger}>
            <BigCard
              kind="colour"
              title="Colours, ready to export"
              body="Take the whole palette of a site as CSS, Tailwind, JSON or Figma variables."
              shot="shot-colours"
              alt="The eight colours of arc.net saved in CreativeVault, each ready to copy."
            />
          </Reveal>
        </div>

        {/* Four more kinds: tiles with a preview on wide screens, one list card on phones (Figma). */}
        <ul className="grid grid-cols-1 overflow-hidden rounded-[28px] border border-line bg-card px-6 py-2 sm:grid-cols-2 sm:gap-3 sm:overflow-visible sm:rounded-none sm:border-0 sm:bg-transparent sm:p-0 md:gap-5 lg:grid-cols-4">
          {TILES.map((t, i) => (
            <li key={t.kind} className="border-line not-last:border-b sm:border-0">
              <Reveal delay={(i + 2) * stagger} className="h-full">
                <article
                  className={cn(
                    "flex h-full flex-col py-6 sm:rounded-[24px] sm:border sm:border-line sm:bg-card sm:p-2",
                    "sm:transition-[background-color,border-color,transform,box-shadow] sm:duration-500 sm:ease-spring sm:hover:-translate-y-1 sm:hover:border-line-strong sm:hover:bg-elevated sm:hover:shadow-[0_16px_32px_-12px_rgba(0,0,0,0.45)] motion-reduce:sm:hover:translate-y-0",
                  )}
                >
                  <div className="hidden overflow-hidden rounded-[16px] sm:block">
                    <Picture name={t.image} alt="" width={494} height={312} />
                  </div>
                  <div className="flex flex-col gap-2.5 sm:px-3.5 sm:pb-3.5 sm:pt-[18px]">
                    <KindTag kind={t.kind} />
                    <div className="flex flex-col gap-1">
                      <h3 className="type-card-title text-fg">{t.title}</h3>
                      <p className="type-card-body text-fg-2">{t.body}</p>
                    </div>
                  </div>
                </article>
              </Reveal>
            </li>
          ))}
        </ul>

        <Reveal>
          <article className="grid grid-cols-1 overflow-hidden rounded-[28px] border border-line bg-card lg:grid-cols-[440px_1fr]">
            <div className="flex flex-col gap-3 p-6 md:p-10">
              <KindTag kind="post" size="lg" />
              <div className="flex flex-col gap-2">
                <h3 className="type-headline text-fg">Posts and videos, as ideas</h3>
                <p className="type-body text-fg-2">
                  Keep posts from X, Instagram, LinkedIn, Threads and Substack, and videos from YouTube and TikTok. Each one
                  keeps its link.
                </p>
              </div>
              <div className="flex flex-col gap-2.5 pt-4">
                <p className="type-label text-fg">Some of the places you can save from</p>
                <ul className="flex flex-wrap gap-2.5">
                  {POST_SOURCES.map((s) => (
                    <li key={s.name}>
                      <Favicon name={s.name} size={32} radius={7} alt={s.label} />
                    </li>
                  ))}
                </ul>
              </div>
            </div>
            <div className="relative min-h-[220px] overflow-hidden pl-6 md:pl-0 lg:min-h-[420px]">
              <div className="lg:absolute lg:left-0 lg:top-[19px] lg:w-[678px]">
                <Picture
                  name="shot-content"
                  alt="The Content page of CreativeVault: saved posts from X, Substack and LinkedIn, grouped by platform."
                  width={1356}
                  height={802}
                />
              </div>
            </div>
          </article>
        </Reveal>
      </div>
    </Section>
  );
}
