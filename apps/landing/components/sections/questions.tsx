"use client";

import { ChevronDown } from "lucide-react";
import { useId, useState } from "react";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { FAQ } from "@/lib/faq";

/**
 * Accordion: the first question is open. A click opens or closes one on the spring and the chevron turns.
 * Closed answers stay in the page (inert, so they are skipped by keyboard and screen readers until opened).
 */
export function Questions() {
  const base = useId();
  const [open, setOpen] = useState<ReadonlySet<number>>(() => new Set([0]));

  const toggle = (i: number) =>
    setOpen((prev) => {
      const next = new Set(prev);
      if (next.has(i)) next.delete(i);
      else next.add(i);
      return next;
    });

  return (
    <Section id="questions" labelledBy="questions-title">
      <div className="grid w-full grid-cols-1 gap-10 lg:grid-cols-[360px_1fr] lg:gap-20">
        <SectionHeader
          id="questions-title"
          eyebrow="Questions"
          title="Good to know."
          align="left"
          className="max-lg:mx-auto max-lg:items-center max-lg:text-center"
        />
        <ul className="border-b border-line">
          {FAQ.map((item, i) => {
            const isOpen = open.has(i);
            const panel = `${base}-answer-${i}`;
            const button = `${base}-question-${i}`;
            return (
              <li key={item.q} className="border-t border-line">
                <h3>
                  <button
                    id={button}
                    type="button"
                    aria-expanded={isOpen}
                    aria-controls={panel}
                    onClick={() => toggle(i)}
                    className="group flex min-h-11 w-full items-center gap-4 py-5 text-left md:py-7"
                  >
                    <span className="flex-1 text-[20px] font-semibold leading-[1.5] tracking-[-0.025em] text-fg md:type-headline">
                      {item.q}
                    </span>
                    <ChevronDown
                      size={16}
                      strokeWidth={2}
                      aria-hidden="true"
                      className={cn(
                        "shrink-0 text-fg-2 transition-transform duration-500 ease-spring group-hover:text-fg motion-reduce:transition-none",
                        isOpen && "rotate-180",
                      )}
                    />
                  </button>
                </h3>
                <div
                  id={panel}
                  role="region"
                  aria-labelledby={button}
                  inert={!isOpen}
                  className={cn(
                    "grid transition-[grid-template-rows,opacity,margin] duration-500 ease-spring motion-reduce:transition-none",
                    isOpen ? "-mt-3 grid-rows-[1fr] opacity-100 md:-mt-5" : "mt-0 grid-rows-[0fr] opacity-0",
                  )}
                >
                  <div className="overflow-hidden">
                    <p className="type-card-body pb-5 pr-8 text-fg-2 md:type-body md:pb-7">{item.a}</p>
                  </div>
                </div>
              </li>
            );
          })}
        </ul>
      </div>
    </Section>
  );
}
