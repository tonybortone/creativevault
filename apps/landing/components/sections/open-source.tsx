"use client";

import { useInView } from "motion/react";
import * as m from "motion/react-m";
import { CircleCheck } from "lucide-react";
import { useRef } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { InstallCommand } from "@/components/ui/install-command";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { duration, ease, reducedFade, springs } from "@/lib/motion";
import { LINKS } from "@/lib/site";
import { useReducedMotionLive } from "@/lib/use-reduced-motion";

const INCLUDED = ["No save limit", "No account, no analytics", "Install it on every Mac you use", "Open code under the GNU GPL"];

/**
 * Open source: CreativeVault is free, and its code is open under the GNU GPL, version 3 or later. This is the page's
 * closing call (it absorbs Get started). The card rises from 98 percent on the gentle spring (a big surface moves
 * slower); the app icon drops in turned and settles upright on the pop spring, as it did in Get started; then the
 * checks pop in 50 ms apart. Reduced motion: everything fades in 120 ms.
 * Download for Mac opens the latest GitHub release and Get the Chrome extension the install steps. Under them the install
 * box (InstallCommand, id "install", which the hero's note links to) gives the one line installer, then a link to the source.
 */
export function OpenSource() {
  const card = useRef<HTMLDivElement>(null);
  const inView = useInView(card, { once: true, amount: 0.3 });
  // Read live, so hydration matches the server; MotionConfig reducedMotion="user" makes every move instant.
  const reduce = useReducedMotionLive();

  return (
    <Section id="open-source" labelledBy="open-source-title">
      <SectionHeader
        id="open-source-title"
        title="Free and open source."
        subtitle="Keep it for good."
        lead="The whole app is open source under the GNU GPL. Download it, read the code, or help build it."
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
            data-reveal-item=""
            className="flex"
            initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.6, y: 16, rotate: -10 }}
            animate={inView ? { opacity: 1, scale: 1, y: 0, rotate: 0 } : undefined}
            transition={reduce ? reducedFade : { default: springs.pop, opacity: { duration: duration.base, ease: ease.out } }}
          >
            <AppIcon size={44} />
          </m.span>
          <div className="flex flex-col gap-0.5">
            <h3 className="type-headline text-fg">CreativeVault</h3>
            <p className="type-caption text-fg-2">For Mac, with the Chrome extension</p>
          </div>
        </div>

        <p className="flex items-baseline gap-3">
          <span className="text-[52px] font-bold leading-[1.08] tracking-[-0.02em] text-fg md:text-[72px] md:leading-[1.05]">Free</span>
          <span className="type-lead text-fg-2">and open source</span>
        </p>

        <hr className="h-px w-full border-0 bg-line-strong" />

        <ul className="flex flex-col gap-3.5 md:gap-4" aria-label="What you get">
          {INCLUDED.map((item, i) => (
            <li key={item} className="flex items-center gap-3">
              <m.span
                data-reveal-item=""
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

        {/* The two buttons share the card's width exactly, so their edges line up with the install box under them. */}
        <div className="flex flex-col gap-2.5 md:flex-row md:gap-3">
          <DownloadCta className="md:flex-1" />
          <ChromeCta className="md:flex-1" label="Chrome extension" />
        </div>
        <InstallCommand />

        <a
          href={LINKS.source}
          className="type-caption inline-flex min-h-11 items-center self-center text-fg-2 underline underline-offset-4 transition-colors duration-200 hover:text-fg focus-visible:text-fg md:min-h-0"
        >
          Read the code on GitHub
        </a>
      </m.div>
    </Section>
  );
}
