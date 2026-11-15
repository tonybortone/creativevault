import type { CSSProperties } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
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
                <span className="type-caption text-fg-2 md:type-label">For Mac, with a helper for Chrome</span>
              </p>
              <HeroSentence />
              <p className="intro-rise-blur type-lead mx-auto max-w-[680px] text-pretty text-center text-fg-2" style={delay(0.42)}>
                Each save keeps its code, its motion timing and where you found it, in a private library on your Mac.
              </p>
            </div>

            <div className="flex w-full flex-col items-center gap-3 md:gap-4">
              <div className="intro-rise flex w-full flex-col items-stretch gap-3 md:w-auto md:flex-row md:items-center" style={delay(0.55, 14)}>
                <DownloadCta />
                <ChromeCta />
              </div>
              <p className="intro-rise type-caption text-fg-3" style={delay(0.62)}>
                Free for your first 20 saves. Then 49 €, once.
              </p>
            </div>
          </div>

          <HeroShot />
        </div>
      </HeroProvider>
    </section>
  );
}
