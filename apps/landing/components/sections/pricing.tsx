"use client";

import { useInView, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { CircleCheck } from "lucide-react";
import { useRef } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { spring, stagger } from "@/lib/motion";

const INCLUDED = ["Free for your first 20 saves", "Use it on up to 3 Macs", "Every 1.x update included", "No subscription"];

/** Pricing: 49 € once. The card rises on the spring, the checks tick in 60 ms apart. */
export function Pricing() {
  const card = useRef<HTMLDivElement>(null);
  const inView = useInView(card, { once: true, amount: 0.3 });
  const reduce = useReducedMotion();

  return (
    <Section id="pricing" labelledBy="pricing-title">
      <SectionHeader id="pricing-title" eyebrow="Pricing" title="Pay once. Keep it." lead="Try it free. When it earns its place, unlock it for good." />
      <m.div
        ref={card}
        className="flex w-full max-w-[560px] flex-col gap-6 rounded-[24px] border border-line bg-card p-6 md:gap-8 md:rounded-[32px] md:p-12"
        initial={{ opacity: 0, y: reduce ? 0 : 40 }}
        animate={inView ? { opacity: 1, y: 0 } : undefined}
        transition={reduce ? { duration: 0.15 } : { y: spring, opacity: { duration: 0.24 } }}
        data-reveal=""
      >
        <div className="flex items-center gap-3.5">
          <AppIcon size={44} />
          <div className="flex flex-col gap-0.5">
            <h3 className="type-headline text-fg">CreativeVault</h3>
            <p className="type-caption text-fg-2">For Mac, with the helper for Chrome</p>
          </div>
        </div>

        <p className="flex items-baseline gap-3">
          <span className="text-[52px] font-bold leading-[1.08] tracking-[-0.02em] text-fg md:text-[72px] md:leading-[1.05]">49 €</span>
          <span className="type-lead text-fg-2">once</span>
        </p>

        <hr className="h-px w-full border-0 bg-line-strong" />

        <ul className="flex flex-col gap-3.5 md:gap-4" aria-label="What you get">
          {INCLUDED.map((item, i) => (
            <li key={item} className="flex items-center gap-3">
              <m.span
                className="flex text-green"
                initial={{ opacity: 0, scale: reduce ? 1 : 0.6 }}
                animate={inView ? { opacity: 1, scale: 1 } : undefined}
                transition={reduce ? { duration: 0.15 } : { ...spring, delay: 0.25 + i * stagger }}
                aria-hidden="true"
              >
                <CircleCheck size={20} strokeWidth={2} />
              </m.span>
              <span className="type-body text-fg">{item}</span>
            </li>
          ))}
        </ul>

        <div className="flex flex-col gap-2.5 md:flex-row md:gap-3">
          <DownloadCta />
          <ChromeCta />
        </div>
      </m.div>
    </Section>
  );
}
