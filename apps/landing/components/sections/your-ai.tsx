"use client";

import { AnimatePresence, useInView, useReducedMotion, type Transition } from "motion/react";
import * as m from "motion/react-m";
import { ArrowUp, Check, CodeXml, Pause, Play } from "lucide-react";
import { useEffect, useId, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { Reveal } from "@/components/motion/reveal";
import { Swap } from "@/components/motion/swap";
import { Favicon, type FaviconName } from "@/components/ui/favicon";
import { Picture } from "@/components/ui/picture";
import { ComingTag } from "@/components/ui/coming-tag";
import { Section } from "@/components/ui/section";
import { SectionHeader } from "@/components/ui/section-header";
import { cn } from "@/lib/cn";
import { comingLabel, type FeatureId } from "@/lib/features";
import { blur, duration, ease, springs, staggerDelay, staggers } from "@/lib/motion";
import { useHoverFocusPause, useRotation } from "@/lib/use-rotation";

/** Each step plays for 6 s (spec section 4). The bar's CSS animation is the timer, so pausing it pauses both. */
const STEP_SECONDS = 6;

/** `feature` links a step to the feature status list: a step whose feature is not out yet wears a "Coming in" tag. */
const STEPS: Array<{ tab: string; sentence: string; picture: (paused: boolean) => ReactNode; feature?: FeatureId }> = [
  {
    tab: "Copy for AI",
    sentence: "Click Copy for AI on any save. Paste it into any chat, code included.",
    picture: () => <CopyForAiPicture />,
    feature: "copyForAi",
  },
  {
    tab: "Connect your AI",
    sentence: "Or connect Claude, ChatGPT, Gemini or Cursor once. They open your library by themselves.",
    picture: (paused) => <ConnectPicture paused={paused} />,
    feature: "connectAi",
  },
  {
    tab: "Build in your style",
    sentence: "Ask for a page, and your AI builds it with the things you saved.",
    picture: () => <BuildPicture />,
  },
];

/** A part of a step's picture arriving `at` seconds after the step starts. Reduced motion: no travel. */
function useArrive() {
  const reduce = useReducedMotion();
  return (at: number, { y = 10, scale = 1 }: { y?: number; scale?: number } = {}) => ({
    initial: reduce ? { opacity: 0 } : { opacity: 0, y, scale },
    animate: { opacity: 1, y: 0, scale: 1 },
    transition: (reduce
      ? { duration: duration.instant }
      : { default: { ...springs.smooth, delay: at }, opacity: { duration: duration.base, ease: ease.out, delay: at } }) as Transition,
  });
}

/**
 * Your AI: three title only tabs with 6 s progress bars, one picture and one sentence per step.
 * A Pause and Play button next to the tabs stops the steps and the bar (WCAG 2.2.2); under reduced motion the
 * steps start paused and Play starts them. Hover or keyboard focus on the stage also pauses.
 * Steps overlap as they change: the old one lifts and blurs away while the new one rises, so the stage is never empty.
 */
export function YourAi() {
  const reduce = useReducedMotion();
  const [step, setStep] = useState(0);
  const [run, setRun] = useState(0); // bumps to restart the bar when a tab is chosen
  const [userPaused, setUserPaused] = useState<boolean | null>(null);
  const { paused: stagePaused, bind: stagePause } = useHoverFocusPause();
  const stage = useRef<HTMLDivElement>(null);
  const tablist = useRef<HTMLDivElement>(null);
  const inView = useInView(stage, { amount: 0.4 });
  const base = useId();

  // Paused by the visitor, or by default under reduced motion until they press Play.
  const paused = userPaused ?? Boolean(reduce);
  // The bar animates unless reduced motion is on and the visitor never asked for Play.
  const animated = !reduce || userPaused === false;
  const running = animated && !paused && inView && !stagePaused;

  const choose = (i: number, focus = false) => {
    setStep(i);
    setRun((r) => r + 1);
    if (focus) document.getElementById(`${base}-tab-${i}`)?.focus();
  };

  // On narrow screens the tab row scrolls sideways: keep the active tab in view without moving the page.
  useEffect(() => {
    const list = tablist.current;
    const tab = document.getElementById(`${base}-tab-${step}`);
    if (!list || !tab || list.scrollWidth <= list.clientWidth) return;
    const left = tab.offsetLeft - (list.clientWidth - tab.clientWidth) / 2;
    list.scrollTo({ left, behavior: reduce ? "auto" : "smooth" });
  }, [step, base, reduce]);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const keys: Record<string, number> = {
      ArrowRight: (step + 1) % STEPS.length,
      ArrowLeft: (step + STEPS.length - 1) % STEPS.length,
      Home: 0,
      End: STEPS.length - 1,
    };
    if (e.key in keys) {
      e.preventDefault();
      choose(keys[e.key], true);
    }
  };

  const current = STEPS[step];

  return (
    <Section id="your-ai" labelledBy="ai-title">
      <SectionHeader
        id="ai-title"
        eyebrow="Your AI"
        title={
          <>
            Your taste, in the AI <br className="hidden md:block" />
            you already use.
          </>
        }
        lead={
          <>
            No AI inside. CreativeVault hands your saves <br className="hidden md:block" />
            to the AI you already use.
          </>
        }
      />

      <div className="flex w-full flex-col gap-5 md:gap-9">
        <Reveal delay={staggers.group} className="flex items-end gap-2 md:justify-center md:gap-6">
          <div
            ref={tablist}
            role="tablist"
            aria-label="How CreativeVault works with your AI"
            onKeyDown={onKeyDown}
            className="no-scrollbar -ml-5 flex min-w-0 flex-1 gap-4 overflow-x-auto pl-5 md:ml-0 md:w-fit md:flex-none md:gap-6 md:pl-0 lg:overflow-visible"
          >
            {STEPS.map((s, i) => {
              const active = i === step;
              return (
                <button
                  key={s.tab}
                  id={`${base}-tab-${i}`}
                  type="button"
                  role="tab"
                  aria-selected={active}
                  aria-controls={`${base}-panel`}
                  tabIndex={active ? 0 : -1}
                  onClick={() => choose(i)}
                  className="group flex w-[170px] shrink-0 flex-col gap-3 pb-1 text-left md:w-[200px] md:gap-4 lg:w-[260px]"
                >
                  <span aria-hidden="true" className="relative block h-0.5 w-full overflow-hidden rounded-[1px] bg-line-strong">
                    {active && animated ? (
                      <span
                        key={`${step}-${run}`}
                        className="ai-bar absolute inset-0 origin-left bg-fg"
                        style={{
                          animationDuration: `${STEP_SECONDS}s`,
                          animationPlayState: running ? "running" : "paused",
                        }}
                        onAnimationEnd={() => setStep((n) => (n + 1) % STEPS.length)}
                      />
                    ) : active ? (
                      <span className="absolute inset-0 bg-fg" />
                    ) : null}
                  </span>
                  <span className="flex min-h-11 items-center gap-2.5">
                    <span
                      aria-hidden="true"
                      className={cn(
                        "flex size-6 shrink-0 items-center justify-center rounded-full text-[13px] font-medium transition-colors duration-[380ms] ease-snappy",
                        active ? "bg-inverse text-on-inverse" : "border border-line-strong text-fg-3 group-hover:text-fg-2 group-focus-visible:text-fg-2",
                      )}
                    >
                      {i + 1}
                    </span>
                    <span
                      className={cn(
                        "type-label whitespace-nowrap transition-colors duration-[380ms] ease-snappy md:type-card-title",
                        active ? "text-fg" : "text-fg-3 group-hover:text-fg-2 group-focus-visible:text-fg-2",
                      )}
                    >
                      {s.tab}
                      {s.feature && comingLabel(s.feature) ? <span className="sr-only">, {comingLabel(s.feature)}</span> : null}
                    </span>
                  </span>
                </button>
              );
            })}
          </div>
          <button
            type="button"
            onClick={() => setUserPaused(!paused)}
            aria-label={paused ? "Play" : "Pause"}
            aria-controls={`${base}-panel`}
            className="mb-1 flex size-11 shrink-0 items-center justify-center rounded-full border border-line text-fg-2 transition-[background-color,color,scale] duration-[380ms] ease-snappy hover:bg-elevated hover:text-fg focus-visible:bg-elevated focus-visible:text-fg active:scale-[0.92] md:size-9"
          >
            {paused ? (
              <Play size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
            ) : (
              <Pause size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
            )}
          </button>
        </Reveal>

        <Reveal delay={staggers.group * 2} variant="media">
          <div
            ref={stage}
            id={`${base}-panel`}
            role="tabpanel"
            aria-labelledby={`${base}-tab-${step}`}
            tabIndex={0}
            {...stagePause}
            className="relative flex min-h-[440px] flex-col items-center justify-center overflow-hidden rounded-[28px] border border-line bg-card px-4 py-10 md:min-h-[480px] md:rounded-[32px] md:px-12 md:py-12"
          >
            <AnimatePresence mode="popLayout" initial={false}>
              <m.div
                key={step}
                className="flex w-full flex-col items-center gap-7 md:gap-10"
                initial={reduce ? { opacity: 0 } : { opacity: 0, y: 14, filter: `blur(${blur.small}px)` }}
                animate={{
                  opacity: 1,
                  y: 0,
                  filter: "blur(0px)",
                  transition: reduce
                    ? { duration: duration.instant }
                    : {
                        default: { ...springs.smooth, delay: 0.06 },
                        opacity: { duration: duration.base, ease: ease.out, delay: 0.06 },
                        filter: { duration: duration.base, ease: ease.out, delay: 0.06 },
                      },
                }}
                exit={
                  reduce
                    ? { opacity: 0, transition: { duration: duration.instant } }
                    : { opacity: 0, y: -10, filter: `blur(${blur.small}px)`, transition: { duration: duration.fast, ease: ease.in } }
                }
              >
                <m.div
                  className="flex w-full justify-center"
                  initial={{ scale: reduce ? 1 : 0.96 }}
                  animate={{ scale: 1 }}
                  transition={springs.gentle}
                >
                  {current.picture(stagePaused || paused)}
                </m.div>
                <div className="flex flex-col items-center gap-3">
                  <ComingTag feature={current.feature} />
                  <p className="type-lead max-w-[620px] text-pretty text-center text-fg-2">{current.sentence}</p>
                </div>
              </m.div>
            </AnimatePresence>
          </div>
        </Reveal>
      </div>
    </Section>
  );
}

/**
 * Step 1: a "Copy for AI" button above a chat box that holds the Card lift save.
 * The button is pressed, the save drops into the chat as if pasted, then the message and the send button follow.
 */
function CopyForAiPicture() {
  const arrive = useArrive();
  const reduce = useReducedMotion();
  return (
    <div className="flex w-full max-w-[600px] flex-col items-center gap-4 md:gap-[18px]" aria-hidden="true">
      <m.span
        className="flex items-center gap-2 rounded-pill bg-inverse py-[9px] pl-3.5 pr-[18px] text-on-inverse shadow-[0_10px_24px_-8px_rgba(0,0,0,0.35)]"
        initial={{ scale: 1 }}
        animate={reduce ? { scale: 1 } : { scale: [1, 0.94, 1] }}
        transition={{ duration: 0.36, times: [0, 0.3, 1], ease: ease.out, delay: 0.25 }}
      >
        <CodeXml size={16} strokeWidth={2} />
        <span className="type-label text-[15px]">Copy for AI</span>
      </m.span>
      <div className="flex w-full flex-col gap-3.5 rounded-[20px] border border-line-strong bg-canvas p-3 shadow-[0_24px_48px_-8px_rgba(0,0,0,0.45)] md:gap-[18px] md:rounded-[24px] md:p-4">
        <m.div className="flex w-fit max-w-full items-center gap-3.5 rounded-[16px] bg-elevated py-2 pl-2 pr-4" {...arrive(0.45, { y: -18, scale: 0.96 })}>
          <Picture name="card-lift" alt="" width={224} height={140} className="w-16 shrink-0 overflow-hidden rounded-[10px] md:w-28" />
          <span className="flex min-w-0 flex-col gap-0.5">
            <span className="type-label text-[15px] text-fg">Card lift</span>
            <span className="type-caption truncate text-fg-3 md:text-[14px]">
              <span className="hidden md:inline">framer.com · HTML, CSS and timing</span>
              <span className="md:hidden">Code and timing</span>
            </span>
          </span>
        </m.div>
        <m.p className="type-label font-normal text-fg md:type-body" {...arrive(0.7, { y: 6 })}>
          Make my pricing cards lift like this.
        </m.p>
        <span className="flex justify-end">
          <m.span
            className="flex size-8 items-center justify-center rounded-full bg-inverse text-on-inverse md:size-9"
            {...arrive(0.9, { y: 0, scale: 0.6 })}
          >
            <ArrowUp size={16} strokeWidth={2} />
          </m.span>
        </span>
      </div>
    </div>
  );
}

const APPS: Array<{ name: FaviconName; label: string }> = [
  { name: "claude", label: "Claude" },
  { name: "chatgpt", label: "ChatGPT" },
  { name: "gemini", label: "Gemini" },
  { name: "cursor", label: "Cursor" },
];

/**
 * Step 2: one AI app at a time, each with a green check. The four apps take 1.5 s each,
 * so all of them show within the 6 s step. Reduced motion: all four tiles, 2 by 2 on phones.
 */
function ConnectPicture({ paused }: { paused: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const { index } = useRotation({ count: APPS.length, interval: (STEP_SECONDS * 1000) / APPS.length, ref, paused });
  const app = APPS[index];

  return (
    <div ref={ref} className="flex w-full justify-center">
      <p className="sr-only">Claude, ChatGPT, Gemini and Cursor, each connected.</p>

      <div aria-hidden="true" className="flex flex-col items-center gap-4 motion-reduce:hidden">
        <span className="relative flex size-[124px] items-center justify-center rounded-[34px] border border-line-strong bg-elevated shadow-[0_16px_32px_-8px_rgba(0,0,0,0.35)] md:size-[148px] md:rounded-[40px]">
          <Swap id={app.name} className="size-14 md:size-16" distance="30%">
            <Favicon name={app.name} size={64} radius={14} className="size-14 md:size-16" />
          </Swap>
          {/* The check pops each time an app connects. */}
          <m.span
            key={app.name}
            className="absolute -bottom-1.5 -right-1.5 flex size-8 items-center justify-center rounded-full border-[3px] border-card bg-green text-on-inverse"
            initial={{ scale: 0.4, opacity: 0 }}
            animate={{ scale: 1, opacity: 1 }}
            transition={{ scale: { ...springs.pop, delay: 0.18 }, opacity: { duration: 0.16, delay: 0.18 } }}
          >
            <Check size={16} strokeWidth={3} />
          </m.span>
        </span>
        <Swap id={app.name} className="h-6 w-40" distance="60%">
          <span className="type-label text-[15px] text-fg">{app.label}</span>
        </Swap>
        <span className="flex gap-1.5">
          {APPS.map((a, i) => (
            <span
              key={a.name}
              className={cn("size-1.5 rounded-full transition-colors duration-[380ms] ease-snappy", i === index ? "bg-fg" : "bg-line-strong")}
            />
          ))}
        </span>
      </div>

      <ul aria-hidden="true" className="hidden grid-cols-2 gap-x-8 gap-y-6 motion-reduce:grid md:grid-cols-4 md:gap-11">
        {APPS.map((a) => (
          <li key={a.name} className="flex flex-col items-center gap-3.5">
            <span className="relative flex size-24 items-center justify-center rounded-[28px] border border-line-strong bg-elevated shadow-[0_16px_32px_-8px_rgba(0,0,0,0.35)] md:size-[124px] md:rounded-[34px]">
              <Favicon name={a.name} size={48} radius={10.5} />
              <span className="absolute -bottom-1.5 -right-1.5 flex size-7 items-center justify-center rounded-full border-[3px] border-card bg-green text-on-inverse">
                <Check size={14} strokeWidth={3} />
              </span>
            </span>
            <span className="type-label text-[15px] text-fg">{a.label}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

/** The Arc palette in the "Made with" pill (sample content). */
const ARC = ["#0a0a0a", "#5856d6", "#ff2d55", "#ffd60a", "#f2f2f7"];

/**
 * Step 3: "Made with your Arc palette and Card lift" above a page built in that palette.
 * The palette dots drop into the pill one by one, then the built page rises into place.
 */
function BuildPicture() {
  const arrive = useArrive();
  const reduce = useReducedMotion();
  return (
    <div className="flex w-full max-w-[600px] flex-col items-center gap-[18px]">
      <span className="flex items-center gap-2.5 rounded-pill border border-line-strong bg-elevated py-[7px] pl-2 pr-4" aria-hidden="true">
        <span className="flex">
          {ARC.map((c, i) => (
            <m.span
              key={c}
              className="block size-[18px] rounded-full border-2 border-elevated"
              style={{ backgroundColor: c, marginLeft: i === 0 ? 0 : -5 }}
              initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.3, y: -6 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              transition={
                reduce
                  ? { duration: duration.instant }
                  : { default: { ...springs.pop, delay: 0.2 + staggerDelay(i, 0.05) }, opacity: { duration: 0.16, delay: 0.2 + staggerDelay(i, 0.05) } }
              }
            />
          ))}
        </span>
        <span className="type-caption text-fg md:type-label md:text-[15px]">Made with your Arc palette and Card lift</span>
      </span>
      <m.div
        className="w-full overflow-hidden rounded-[14px] border border-line-strong shadow-[0_24px_48px_-8px_rgba(0,0,0,0.45)] md:rounded-[18px]"
        {...arrive(0.45, { y: 24, scale: 0.97 })}
      >
        <Picture
          name="ai-result"
          alt="A pricing page built by an AI with the saved Arc palette and the Card lift motion."
          width={1200}
          height={544}
        />
      </m.div>
    </div>
  );
}
