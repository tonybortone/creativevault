import { KindTabs } from "@/components/kinds/kind-tabs";
import { Reveal } from "@/components/motion/reveal";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";

/**
 * What you can save: the kinds browser (specs/landing-bento.md 4). One calm component instead of seven busy cards:
 * pick a kind, see one real save of it.
 */
export function WhatYouCanSave() {
  return (
    <Section id="what-you-can-save" labelledBy="save-title">
      <SectionHeader id="save-title" title="Save any part of a page." subtitle="With everything inside." />
      <Reveal variant="card" className="w-full">
        <KindTabs />
      </Reveal>
    </Section>
  );
}
