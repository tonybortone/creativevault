"use client";

import { ChevronDown } from "lucide-react";
import { useId, useState } from "react";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { FAQ } from "@/lib/faq";
import { LINKS } from "@/lib/site";

/**
 * Accordion: the first question is open. Opening makes room on the brand spring and the answer arrives into it
 * (fades in and settles down 6 px, 75 ms behind the room), the chevron turns on the pop spring. Closing is quicker:
 * the answer fades first, then the room closes. Reduced motion: the answer fades over 120 ms, nothing moves.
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
          title="Good to know."
          lead={
            <>
              Something else? Write to{" "}
              <a
                href={LINKS.contact}
                className="text-fg underline decoration-line-strong underline-offset-4 transition-colors duration-[380ms] ease-snappy hover:decoration-fg focus-visible:decoration-fg"
              >
                {LINKS.contact.replace("mailto:", "")}
              </a>
              .
            </>
          }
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
                        "shrink-0 text-fg-2 transition-[rotate,color] duration-[550ms] ease-pop group-hover:text-fg group-focus-visible:text-fg motion-reduce:transition-none",
                        isOpen && "rotate-180",
                      )}
                    />
                  </button>
                </h3>
                <div
                  id={panel}
                  inert={!isOpen}
                  className={cn(
                    "grid transition-[grid-template-rows,margin] motion-reduce:transition-none",
                    isOpen
                      ? "-mt-3 grid-rows-[1fr] duration-[510ms] ease-spring md:-mt-5"
                      : "mt-0 grid-rows-[0fr] delay-[60ms] duration-[260ms] ease-in",
                  )}
                >
                  <div className="overflow-hidden">
                    <p
                      className={cn(
                        "type-card-body pb-5 pr-8 text-fg-2 transition-[opacity,translate] md:type-body md:pb-7 motion-reduce:translate-y-0 motion-reduce:duration-[120ms]",
                        isOpen
                          ? "translate-y-0 opacity-100 delay-75 duration-[420ms] ease-out"
                          : "-translate-y-1.5 opacity-0 duration-[140ms] ease-in",
                      )}
                    >
                      {item.a}
                    </p>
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
