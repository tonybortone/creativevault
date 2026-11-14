import type { ReactNode } from "react";
import { Reveal } from "@/components/motion/reveal";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { staggerDelay } from "@/lib/motion";
import { BookmarksPicture, DevToolsPicture, ProblemArtboard, SavedPostsPicture, ScreenshotsPicture } from "./problem-pictures";

const WHERE_IT_ENDS_UP: Array<{ picture: ReactNode; title: string; body: string }> = [
  {
    picture: <ScreenshotsPicture />,
    title: "Screenshots",
    body: "A picture of a button has no code, no source and no motion.",
  },
  {
    picture: <BookmarksPicture />,
    title: "Bookmarks",
    body: "Sites change and links break. The part you loved is gone.",
  },
  {
    picture: <SavedPostsPicture />,
    title: "Saved posts",
    body: "Ideas sit in five different apps, and you never find them again.",
  },
  {
    picture: <DevToolsPicture />,
    title: "Dev tools",
    body: "Copying CSS by hand is slow, and the timing never comes with it.",
  },
];

/** One place good finds end up today: a small picture of it, framed like a save, then the title and one line. */
function ProblemCard({ picture, title, body }: { picture: ReactNode; title: string; body: string }) {
  return (
    <article className="group/problem flex h-full flex-col rounded-[24px] border border-line bg-card p-2">
      <ProblemArtboard>{picture}</ProblemArtboard>
      <div className="flex flex-col gap-1.5 px-4 pb-5 pt-4">
        <h3 className="type-card-title text-fg">{title}</h3>
        <p className="type-card-body text-pretty text-fg-2">{body}</p>
      </div>
    </article>
  );
}

/**
 * The problem: great finds get lost. Four cards, each with a small picture of the mess (a folder of unnamed
 * screenshots, dead bookmarks, a search that finds nothing, a pile of CSS), reveal 60 ms apart, then the bridge line.
 */
export function Problem() {
  return (
    <Section labelledBy="problem-title">
      <SectionHeader
        id="problem-title"
        eyebrow="The problem"
        title="Great finds get lost."
        lead={
          <>
            You see something you love on the web.
            <br className="hidden md:block" /> A week later it is a flat screenshot, a dead link, or gone.
          </>
        }
      />
      <ul className="grid w-full grid-cols-1 gap-3 sm:grid-cols-2 md:gap-5 lg:grid-cols-4">
        {WHERE_IT_ENDS_UP.map((f, i) => (
          <li key={f.title}>
            <Reveal delay={staggerDelay(i)} className="h-full">
              <ProblemCard {...f} />
            </Reveal>
          </li>
        ))}
      </ul>
      <Reveal variant="text" delay={0.1}>
        <p className="type-headline text-balance text-center text-fg">
          CreativeVault keeps the real thing, in one library on your Mac.
        </p>
      </Reveal>
    </Section>
  );
}
