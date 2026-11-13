import type { CSSProperties } from "react";
import { AppIcon } from "@/components/ui/app-icon";
import { ChromeCta, DownloadCta } from "@/components/ui/cta";
import { FilmPlayer } from "./film-player";
import { HeroSentence } from "./hero-sentence";
import { WatchFilmButton } from "./watch-film-button";

const delay = (s: number, rise?: number) => ({ "--d": `${s}s`, ...(rise ? { "--rise": `${rise}px` } : {}) }) as CSSProperties;

/** Hero: the sentence with picture chips, the lead, the buttons, then the film player and chapters. */
export function Hero() {
  return (
    <section aria-labelledby="hero-title" className="px-5 pb-10 pt-14 md:px-10 md:pb-[88px] md:pt-[104px]">
      <div className="mx-auto flex max-w-[1120px] flex-col items-center gap-10 md:gap-16">
        <div className="flex w-full flex-col items-center gap-10">
          <div className="flex w-full flex-col items-center gap-[18px] md:gap-6">
            <p
              className="intro-rise inline-flex items-center gap-2 rounded-pill border border-line bg-card py-1.5 pl-1.5 pr-3.5"
              style={delay(0, 10)}
            >
              <AppIcon size={22} />
              <span className="type-caption text-fg-2 md:type-label">For Mac, with a helper for Chrome</span>
            </p>
            <HeroSentence />
            <p className="intro-rise-blur type-lead mx-auto max-w-[680px] text-pretty text-center text-fg-2" style={delay(0.75, 16)}>
              Each save keeps its code, its motion and where you found it, in a private library on your Mac.
            </p>
          </div>

          <div className="intro-rise flex w-full flex-col items-center gap-3 md:gap-4" style={delay(0.95, 16)}>
            <div className="flex w-full flex-col items-stretch gap-3 md:w-auto md:flex-row md:items-center">
              <DownloadCta />
              <ChromeCta />
              <WatchFilmButton />
            </div>
            <p className="type-caption text-fg-3">Free for your first 20 saves. Then 49 €, once.</p>
          </div>
        </div>

        <FilmPlayer />
      </div>
    </section>
  );
}
