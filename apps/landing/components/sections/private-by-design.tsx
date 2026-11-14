"use client";

import { useInView, useReducedMotion } from "motion/react";
import * as m from "motion/react-m";
import { Cloud, Folder, FolderOpen, HardDrive, Lock, User } from "lucide-react";
import { useRef, type ReactNode } from "react";
import { Reveal } from "@/components/motion/reveal";
import { Feature, type Tint } from "@/components/ui/feature";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { duration, ease, reducedFade, springs, staggerDelay } from "@/lib/motion";

const POINTS: Array<{ tint: Tint; icon: ReactNode; title: string; body: string }> = [
  { tint: "blue", icon: <HardDrive size={20} strokeWidth={2} />, title: "A folder on your Mac", body: "Every save is a file in a folder you choose." },
  { tint: "teal", icon: <Cloud size={20} strokeWidth={2} />, title: "iCloud Drive, if you like", body: "Optional. Keep the folder there and Apple syncs it to your other Macs." },
  { tint: "orange", icon: <User size={20} strokeWidth={2} />, title: "No account", body: "Nothing to sign up for. Open it and save." },
  { tint: "green", icon: <Lock size={20} strokeWidth={2} />, title: "No cloud of ours", body: "We have no server for your saves, so we never see them." },
];

const SPACES: Array<{ name: string; count: number; colour: string }> = [
  { name: "Inspiration", count: 128, colour: "text-blue" },
  { name: "Brand, DesignCheer", count: 42, colour: "text-pink" },
  { name: "Clients", count: 8, colour: "text-green" },
  { name: "Motion", count: 21, colour: "text-orange" },
  { name: "Type studies", count: 17, colour: "text-purple" },
];

/** Private by design: the text and four points, next to the library folder as Finder shows it. */
export function PrivateByDesign() {
  return (
    <Section id="private-by-design" labelledBy="private-title">
      {/* Desktop: text and points on the left, the folder on the right. Phones: text, folder, points. */}
      <div className="grid w-full grid-cols-1 gap-10 lg:grid-cols-[500px_1fr] lg:gap-x-20 lg:gap-y-12">
        <SectionHeader
          id="private-title"
          align="left"
          className="max-lg:mx-auto max-lg:items-center max-lg:text-center lg:col-start-1 lg:row-start-1"
          eyebrow="Private by design"
          title={
            <>
              Your library lives <br className="hidden lg:block" />
              on your Mac.
            </>
          }
          lead="We never receive your saves. No account, no analytics. Your library is a folder of files you own."
        />
        <div className="lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:self-center">
          <FolderWindow />
        </div>
        <ul className="grid grid-cols-1 gap-7 sm:grid-cols-2 sm:gap-x-8 sm:gap-y-9 lg:col-start-1 lg:row-start-2">
          {POINTS.map((p, i) => (
            <li key={p.title}>
              <Reveal variant="text" delay={staggerDelay(i)}>
                <Feature variant="plain" {...p} />
              </Reveal>
            </li>
          ))}
        </ul>
      </div>
    </Section>
  );
}

/** The library folder: five spaces slide in 40 ms apart, the sync dot pulses once. */
function FolderWindow() {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { once: true, amount: 0.4 });
  const reduce = useReducedMotion();

  return (
    <Reveal>
      <div
        ref={ref}
        className="rounded-[28px] border border-line bg-card px-4 py-6 md:px-12 md:py-14"
        role="img"
        aria-label="The CreativeVault folder with five spaces: Inspiration, 128 saves. Brand, DesignCheer, 42. Clients, 8. Motion, 21. Type studies, 17. Synced with iCloud, up to date."
      >
        <div aria-hidden="true" className="overflow-hidden rounded-[16px] bg-elevated shadow-[0_1px_2px_rgba(0,0,0,0.04),0_0_0_1px_rgba(0,0,0,0.05)]">
          <div className="flex items-center gap-4 border-b border-line px-4 py-3.5">
            <span className="flex gap-2">
              <span className="size-3 rounded-full bg-[var(--cv-accent-red-solid)]" />
              <span className="size-3 rounded-full bg-[var(--cv-accent-yellow-solid)]" />
              <span className="size-3 rounded-full bg-green" />
            </span>
            <FolderOpen size={16} strokeWidth={2} className="text-fg-2" />
            <span className="type-label flex-1 text-[15px] text-fg">CreativeVault</span>
            <span className="type-caption hidden text-fg-2 sm:inline">5 spaces</span>
          </div>
          <div className="hidden items-center justify-between px-5 pb-1.5 pt-3 sm:flex">
            <span className="type-caption text-fg-2">Name</span>
            <span className="type-caption text-fg-2">Saves</span>
          </div>
          <ul>
            {SPACES.map((s, i) => (
              <m.li
                key={s.name}
                className="flex items-center gap-2.5 border-t border-line px-4 py-[11px] first:border-t-0 sm:px-5 sm:first:border-t"
                initial={{ opacity: 0, x: reduce ? 0 : -12 }}
                animate={inView ? { opacity: 1, x: 0 } : undefined}
                transition={
                  reduce
                    ? reducedFade
                    : {
                        default: { ...springs.smooth, delay: 0.2 + i * 0.04 },
                        opacity: { duration: duration.base, ease: ease.out, delay: 0.2 + i * 0.04 },
                      }
                }
              >
                <Folder size={16} strokeWidth={2} className={cn("shrink-0", s.colour)} />
                <span className="type-label flex-1 font-normal text-fg">{s.name}</span>
                <span className="type-caption tabular-nums text-fg-2">{s.count}</span>
              </m.li>
            ))}
          </ul>
          <div className="flex items-center gap-2 bg-card px-4 py-3 sm:px-5">
            <Cloud size={16} strokeWidth={2} className="shrink-0 text-teal" />
            <span className="type-caption flex-1 text-fg-2">Synced with iCloud</span>
            <span className={cn("size-2 rounded-full bg-green", inView && "pulse-once")} />
            <span className="type-caption text-fg-2">Up to date</span>
          </div>
        </div>
      </div>
    </Reveal>
  );
}
