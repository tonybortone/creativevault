import { CodeXml, Image as ImageIcon, Link, MessageCircle } from "lucide-react";
import type { ReactNode } from "react";
import { Reveal } from "@/components/motion/reveal";
import { Feature, type Tint } from "@/components/ui/feature";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { staggerDelay } from "@/lib/motion";

const WHERE_IT_ENDS_UP: Array<{ tint: Tint; icon: ReactNode; title: string; body: string }> = [
  {
    tint: "blue",
    icon: <ImageIcon size={20} strokeWidth={2} />,
    title: "Screenshots",
    body: "A picture of a button has no code, no source and no motion.",
  },
  {
    tint: "orange",
    icon: <Link size={20} strokeWidth={2} />,
    title: "Bookmarks",
    body: "Sites change and links break. The part you loved is gone.",
  },
  {
    tint: "pink",
    icon: <MessageCircle size={20} strokeWidth={2} />,
    title: "Saved posts",
    body: "Ideas sit in five different apps, and you never find them again.",
  },
  {
    tint: "purple",
    icon: <CodeXml size={20} strokeWidth={2} />,
    title: "Dev tools",
    body: "Copying CSS by hand is slow, and the timing never comes with it.",
  },
];

/** The problem: great finds get lost. Four cards reveal 60 ms apart, then the bridge line. */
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
              <Feature {...f} />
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
