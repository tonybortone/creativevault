import { ArrivalsCard } from "@/components/bento/arrivals";
import { BentoCard } from "@/components/bento/bento-card";
import { CopyForAi } from "@/components/bento/copy-for-ai";
import { Keyboard } from "@/components/bento/keyboard";
import { SearchCard } from "@/components/bento/search-spotlight";
import { YourMacs } from "@/components/bento/your-macs";
import { LoopsPause } from "@/components/motion/loops-pause";
import { Reveal } from "@/components/motion/reveal";
import { ComingTag } from "@/components/ui/coming-tag";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { staggerDelay } from "@/lib/motion";

/*
 * How it works: the bento, on marked.dev's split (specs/landing-bento.md 3). Two rows, each its own grid with the same
 * gaps: the two wide cards that carry the motion (finding and saving), side by side from 1024 px and stacked below;
 * then three calm small ones (Copy for AI, plain files, the keyboard), three across from 1024 px, two from 768 px,
 * one below. Every picture in a card is a real capture or a value for value copy of a real screen; until the capture
 * runs, the moving cards keep their stage empty.
 */
const SPAN = {
  wide: "h-full",
  small: "h-full",
  smallLast: "h-full md:col-span-2 lg:col-span-1",
};

export function HowItWorks() {
  return (
    <Section id="how-it-works" labelledBy="how-title">
      <SectionHeader id="how-title" title="Keep the real thing." subtitle="Find it in a second." />

      <div className="flex w-full flex-col items-end gap-3 md:gap-4">
        <div className="grid w-full grid-cols-1 gap-3 md:gap-4 lg:grid-cols-2">
          <Reveal delay={staggerDelay(0)} className={SPAN.wide}>
            <SearchCard
              title="Find it by colour, font or words"
              line="Type a hex code, a font or words from a picture. The saves that match light up."
              tag={<ComingTag feature="search" />}
            />
          </Reveal>
          <Reveal delay={staggerDelay(1)} className={SPAN.wide}>
            <ArrivalsCard
              title="Save from any page"
              line="Point at part of a page in Chrome and click. It lands in your library with its code, fonts and colours."
            />
          </Reveal>
        </div>
        {/*
         * The two wide cards loop while they are on screen; this one Pause stops both (WCAG 2.2.2). Below 1024 px it
         * sits right under the wide cards, so it is on screen while they move on a phone; from 1024 px it moves
         * under the whole bento.
         */}
        <LoopsPause className="lg:order-last" />
        <div className="grid w-full grid-cols-1 gap-3 md:grid-cols-2 md:gap-4 lg:grid-cols-3">
          <Reveal delay={staggerDelay(0)} className={SPAN.small}>
            <BentoCard
              size="small"
              title="Copy for AI"
              line="A section pastes with its code and colours, an animation as its video, a post as its link and picture. Paste it into any AI chat."
              visual={<CopyForAi />}
            />
          </Reveal>
          <Reveal delay={staggerDelay(1)} className={SPAN.small}>
            <BentoCard
              size="small"
              title="Yours to keep"
              line="Plain files in a folder you own, in iCloud Drive if you like."
              visual={<YourMacs />}
            />
          </Reveal>
          <Reveal delay={staggerDelay(2)} className={SPAN.smallLast}>
            <BentoCard size="small" title="Keyboard first" line="⌘K opens search. Space opens Quick Look." visual={<Keyboard />} />
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
