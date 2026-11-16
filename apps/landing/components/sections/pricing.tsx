"use client";

import { useInView } from "motion/react";
import * as m from "motion/react-m";
import { CircleCheck } from "lucide-react";
import { useRef } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { duration, ease, reducedFade, springs } from "@/lib/motion";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

const INCLUDED = ["Free for your first 20 saves", "Use it on up to 3 Macs", "Every 1.x update included", "No subscription"];

/**
 * Pricing: 49 € once, and the page's closing call (it absorbs Get started). The card rises from 98 percent on the
 * gentle spring (a big surface moves slower); the app icon drops in turned and settles upright on the pop spring,
 * as it did in Get started; then the checks pop in 50 ms apart. Reduced motion: everything fades in 120 ms.
 * Payments are not set up: both buttons point at this section until lib/site.ts has real links, and a production
 * build fails while they do (test/launch.test.mjs). No Unlock or Buy button on the page.
 */
export function Pricing() {
  const card = useRef<HTMLDivElement>(null);
  const inView = useInView(card, { once: true, amount: 0.3 });
  // Read live, so hydration matches the server; MotionConfig reducedMotion="user" makes every move instant.
  const reduce = useReducedMotionLive();

  return (
    <Section id="pricing" labelledBy="pricing-title">
      <SectionHeader
        id="pricing-title"
        title="Pay once."
        subtitle="Keep it for good."
        lead="Try it free. When it earns its place, unlock it for good."
      />
      <m.div
        ref={card}
        className="flex w-full max-w-[560px] flex-col gap-6 rounded-[24px] border border-line bg-card p-6 md:gap-8 md:rounded-[32px] md:p-12"
        initial={reduce ? { opacity: 0 } : { opacity: 0, y: 32, scale: 0.98 }}
        animate={inView ? { opacity: 1, y: 0, scale: 1 } : undefined}
        transition={reduce ? reducedFade : { default: springs.gentle, opacity: { duration: duration.slow, ease: ease.out } }}
        data-reveal=""
      >
        <div className="flex items-center gap-3.5">
          <m.span
            className="flex"
            initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.6, y: 16, rotate: -10 }}
            animate={inView ? { opacity: 1, scale: 1, y: 0, rotate: 0 } : undefined}
            transition={reduce ? reducedFade : { default: springs.pop, opacity: { duration: duration.base, ease: ease.out } }}
          >
            <AppIcon size={44} />
          </m.span>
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
                initial={{ opacity: 0, scale: reduce ? 1 : 0.4, rotate: reduce ? 0 : -30 }}
                animate={inView ? { opacity: 1, scale: 1, rotate: 0 } : undefined}
                transition={
                  reduce
                    ? reducedFade
                    : { default: { ...springs.pop, delay: 0.12 + i * 0.05 }, opacity: { duration: 0.16, delay: 0.12 + i * 0.05 } }
                }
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
