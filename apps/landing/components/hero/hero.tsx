import type { CSSProperties } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta, InstallNote } from "@/components/ui/cta";
import { HeroSentence } from "./hero-sentence";
import { HeroShot } from "./hero-shot";
import { HeroProvider } from "./hero-state";

const delay = (s: number, rise?: number) => ({ "--d": `${s}s`, ...(rise ? { "--rise": `${rise}px` } : {}) }) as CSSProperties;

/**
 * Hero: the sentence with picture chips, the lead, the buttons, then the real still of the library.
 * The sentence and the still share state (HeroProvider): each new kind in the sentence rings its card in the still.
 * Intro timing is in globals.css (hero intro).
 */
export function Hero() {
  return (
    <section id="top" aria-labelledby="hero-title" className="px-5 pb-10 pt-14 md:px-10 md:pb-[88px] md:pt-[104px]">
      <HeroProvider>
        <div className="mx-auto flex max-w-[1120px] flex-col items-center gap-10 md:gap-16">
          <div className="flex w-full flex-col items-center gap-10">
            <div className="flex w-full flex-col items-center gap-[18px] md:gap-6">
              <p
                className="intro-rise inline-flex items-center gap-2.5 rounded-pill border border-line bg-card py-1.5 pl-2 pr-5"
                style={delay(0)}
              >
                <AppIcon size={22} />
                <span className="type-caption text-fg-2 md:type-label">For Mac, with a Chrome extension</span>
              </p>
              <HeroSentence />
              <p className="intro-rise-blur type-lead mx-auto max-w-[680px] text-pretty text-center text-fg-2" style={delay(0.42)}>
                Sections keep their code, animations their motion, and every save where you found it, in a private library on your Mac.
              </p>
            </div>

            <div className="flex w-full flex-col items-center gap-3 md:gap-4">
              <div className="intro-lift flex w-full flex-col items-stretch gap-3 md:w-auto md:flex-row md:items-center" style={delay(0.55, 14)}>
                <DownloadCta />
                <ChromeCta />
              </div>
              <InstallNote className="intro-rise max-w-[420px] md:max-w-none" style={delay(0.62)} />
            </div>
          </div>

          <HeroShot />
        </div>
      </HeroProvider>
    </section>
  );
}
