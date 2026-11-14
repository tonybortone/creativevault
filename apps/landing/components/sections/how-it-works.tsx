import { Reveal } from "@/components/motion/reveal";
import { Picture } from "@/components/ui/picture";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { staggerDelay } from "@/lib/motion";

const STEPS = [
  { title: "Point", body: "Open the helper on any page and hover a part of it. It lights up in blue." },
  {
    title: "Click",
    body: "Pick what to keep, like a section, its motion, its fonts or its colours, and the space it goes to.",
  },
  { title: "Use it", body: "Find it in your library with its code and its source, ready to copy for your AI." },
];

/** How it works: the real extension popup over a page, then three steps and the shortcut. */
export function HowItWorks() {
  return (
    <Section id="how-it-works" labelledBy="how-title">
      <SectionHeader
        id="how-title"
        eyebrow="How it works"
        title="Point. Click. Use it."
        lead={
          <>
            A small helper in Chrome does the saving.
            <br className="hidden md:block" /> Three steps, and it is in your library.
          </>
        }
      />

      {/* Rises from 96 percent while it tips back up from 8 degrees, on the gentle spring (media reveal). */}
      <Reveal className="w-full" variant="media">
        {/* Framed like a save in the app: the bright browser shot sits on a soft panel, so it does not glare on the dark page. */}
        <div className="hidden rounded-[28px] border border-line bg-card p-2 md:block">
          <div className="rounded-[20px] bg-elevated/55 p-5 lg:p-8">
            <div className="overflow-hidden rounded-[10.5px] shadow-[0_26px_61px_-12px_rgba(0,0,0,0.7),0_2px_6px_rgba(0,0,0,0.4)] ring-1 ring-line-strong">
              <Picture
            name="shot-extension"
            alt="The CreativeVault helper open on linear.app in Chrome: pick something on the page, or save a section, motion, fonts, colours, images, the whole page or the link in one click."
            width={2240}
            height={1400}
            hasHalf
            sizes="(min-width: 1200px) 1040px, 88vw"
              />
            </div>
          </div>
        </div>
        <div className="mx-auto max-w-[336px] md:hidden">
          <Picture
            name="popup"
            alt="The CreativeVault helper in Chrome: pick something on the page, or save a section, motion, fonts, colours, images, the whole page or the link in one click."
            width={672}
            height={1166}
          />
        </div>
      </Reveal>

      <ol className="grid w-full grid-cols-1 gap-7 md:grid-cols-3 md:gap-10">
        {STEPS.map((s, i) => (
          <li key={s.title}>
            <Reveal variant="text" delay={staggerDelay(i)} className="flex flex-col items-start gap-3.5">
              <span
                aria-hidden="true"
                className="type-caption flex size-7 items-center justify-center rounded-full bg-inverse font-semibold text-on-inverse"
              >
                {i + 1}
              </span>
              <h3 className="type-card-title text-fg">
                <span className="sr-only">Step {i + 1}: </span>
                {s.title}
              </h3>
              <p className="type-card-body text-fg-2">{s.body}</p>
            </Reveal>
          </li>
        ))}
      </ol>

      <p className="type-label hidden items-center gap-2 font-normal text-fg-2 md:flex">
        Or press
        <kbd className="type-caption rounded-[5px] border border-hairline bg-raised px-[5px] py-px font-sans text-fg">
          <span aria-hidden="true">⌃ ⇧ C</span>
          <span className="sr-only">Control Shift C</span>
        </kbd>
        on any page to start.
      </p>
    </Section>
  );
}
