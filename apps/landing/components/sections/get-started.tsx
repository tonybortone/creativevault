"use client";

import { useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { Reveal } from "@/components/motion/reveal";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { duration, ease, reducedFade, springs, staggers } from "@/lib/motion";

/** Get started: the app icon drops in turned and settles upright on the pop spring, then the closing line and both buttons. */
export function GetStarted() {
  const reduce = useReducedMotion();
  return (
    <section aria-labelledby="start-title" className="px-5 py-[72px] md:px-10 md:pb-32 md:pt-[136px]">
      <div className="mx-auto flex max-w-[1120px] flex-col items-center gap-7 text-center md:gap-10">
        <m.div
          initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.6, y: 16, rotate: -10 }}
          whileInView={{ opacity: 1, scale: 1, y: 0, rotate: 0 }}
          viewport={{ once: true, amount: 0.6 }}
          transition={reduce ? reducedFade : { default: springs.pop, opacity: { duration: duration.base, ease: ease.out } }}
          data-reveal=""
        >
          <span className="md:hidden">
            <AppIcon size={64} />
          </span>
          <span className="hidden md:block">
            <AppIcon size={80} />
          </span>
        </m.div>
        <Reveal variant="text" delay={staggers.group} className="flex flex-col items-center gap-7 md:gap-5">
          <h2 id="start-title" className="text-balance text-[40px] font-bold leading-[1.08] tracking-[-0.02em] text-fg md:text-[72px] md:leading-[1.05]">
            Keep what inspires you.
          </h2>
          <p className="type-lead text-fg-2">
            Free for your first 20 saves. <br className="md:hidden" />
            Then 49 €, once.
          </p>
        </Reveal>
        <Reveal className="flex w-full flex-col gap-2.5 md:w-auto md:flex-row md:gap-3" delay={staggers.group * 2}>
          <DownloadCta />
          <ChromeCta />
        </Reveal>
      </div>
    </section>
  );
}
