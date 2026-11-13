"use client";

import { CircleCheck, Play, X } from "lucide-react";
import { useCallback, useEffect, useRef, useState, type CSSProperties } from "react";
import { Picture } from "@/components/ui/picture";
import { FILM, PLAY_FILM_EVENT } from "@/lib/film";

/**
 * The film player in the hero with its five chapters.
 *
 * Poster state: the library window, a "Saved to Motion" toast and the controls bar, drawn as one big
 * play button. A click (or "Watch the film", or a chapter) swaps in a <video> with native controls,
 * so keyboard, captions and sound work the way the browser does them. The film starts muted with
 * captions on; the person can turn sound on.
 */
export function FilmPlayer() {
  const [playing, setPlaying] = useState(false);
  const startAt = useRef(0);
  const videoRef = useRef<HTMLVideoElement>(null);
  const frameRef = useRef<HTMLDivElement>(null);

  const play = useCallback((time = 0) => {
    startAt.current = time;
    const video = videoRef.current;
    if (video) {
      seek(video, time);
      void video.play().catch(() => undefined);
      video.focus({ preventScroll: true });
    } else {
      setPlaying(true);
    }
  }, []);

  // "Watch the film" scrolls to the player and starts the film.
  useEffect(() => {
    const onPlayFilm = () => {
      const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      frameRef.current?.scrollIntoView({ behavior: reduce ? "auto" : "smooth", block: "center" });
      play(0);
    };
    window.addEventListener(PLAY_FILM_EVENT, onPlayFilm);
    return () => window.removeEventListener(PLAY_FILM_EVENT, onPlayFilm);
  }, [play]);

  return (
    <div className="intro-lift flex w-full flex-col gap-3.5 md:gap-5" style={{ "--d": "1.1s" } as CSSProperties}>
      <div
        ref={frameRef}
        className="relative aspect-video w-full overflow-hidden rounded-[16px] border border-line-strong bg-card shadow-[0_40px_90px_-20px_rgba(0,0,0,0.55)] md:rounded-[24px]"
      >
        {playing ? (
          <video
            ref={(node) => {
              videoRef.current = node;
              if (node && node.dataset.ready !== "true") {
                node.dataset.ready = "true";
                node.focus({ preventScroll: true });
              }
            }}
            className="absolute inset-0 h-full w-full bg-raised object-contain"
            controls
            autoPlay
            muted
            playsInline
            preload="auto"
            aria-label="CreativeVault film"
            onLoadedMetadata={(e) => seek(e.currentTarget, startAt.current)}
          >
            {FILM.sources.map((s) => (
              <source key={s.src} src={s.src} type={s.type} />
            ))}
            <track kind="captions" src={FILM.captions} srcLang="en" label="English" default />
            <track kind="chapters" src={FILM.chapterTrack} srcLang="en" label="Chapters" />
          </video>
        ) : (
          <Poster onPlay={() => play(0)} />
        )}
      </div>

      <ol
        aria-label="Chapters of the film"
        className="no-scrollbar -mx-5 flex snap-x snap-mandatory gap-3 overflow-x-auto px-5 md:mx-0 md:grid md:grid-cols-5 md:gap-4 md:overflow-visible md:px-0"
      >
        {FILM.chapters.map((c, i) => (
          <li
            key={c.time}
            className="intro-rise w-[150px] shrink-0 snap-start md:w-auto"
            style={{ "--d": `${(1.8 + i * 0.06).toFixed(2)}s`, "--rise": "12px" } as CSSProperties}
          >
            <button
              type="button"
              onClick={() => play(c.time)}
              className="group flex w-full flex-col gap-2.5 rounded-[12px] text-left md:gap-3"
              aria-label={`Play the film from ${c.label}, ${c.title}`}
            >
              <span className="block overflow-hidden rounded-[10px] transition-transform duration-500 ease-spring group-hover:-translate-y-1 group-focus-visible:-translate-y-1 motion-reduce:transition-none motion-reduce:group-hover:translate-y-0 md:rounded-[12px]">
                <Picture name={c.image} alt="" width={422} height={264} />
              </span>
              <span className="flex flex-col gap-0.5">
                <span className="type-caption text-fg-3">{c.label}</span>
                <span className="type-label text-fg">{c.title}</span>
              </span>
            </button>
          </li>
        ))}
      </ol>
    </div>
  );
}

function seek(video: HTMLVideoElement, time: number) {
  if (!Number.isFinite(video.duration) || video.duration === 0) return;
  // The stand-in film is shorter than the real one: clamp so late chapters still play something.
  video.currentTime = Math.min(time, Math.max(0, video.duration - 0.5));
}

/** The poster: library window, toast and controls bar, all one button. */
function Poster({ onPlay }: { onPlay: () => void }) {
  return (
    <button
      type="button"
      onClick={onPlay}
      className="group absolute inset-0 block h-full w-full cursor-pointer text-left"
      aria-label="Play the film, muted with captions"
    >
      <span aria-hidden="true" className="absolute inset-0">
        {/* Library window, 896 x 560 at 112, 48 in a 1120 x 630 player. */}
        <span className="absolute left-[10%] top-[7.62%] w-[80%] overflow-hidden rounded-[4px] shadow-[0_21px_49px_rgba(0,0,0,0.2),0_1.4px_4.2px_rgba(0,0,0,0.08)] ring-[0.7px] ring-hairline md:rounded-[8.4px]">
          <Picture
            name="hero-library"
            alt=""
            width={1792}
            height={1120}
            hasHalf
            sizes="(min-width: 1180px) 896px, 80vw"
          />
        </span>

        {/* Toast "Saved to Motion": drops in at 2.5 s and leaves at 6.2 s. */}
        <span className="intro-toast absolute left-[76.6%] top-[22.2%] hidden items-center gap-3 rounded-[14px] bg-toast py-2.5 pl-3.5 pr-2.5 shadow-[0_10px_30px_rgba(0,0,0,0.25)] lg:flex">
          <CircleCheck size={18} className="text-green" strokeWidth={2} />
          <span className="type-body text-[15px] text-fg">Saved to Motion</span>
          <span className="type-body text-[15px] text-teal">Undo</span>
          <X size={16} className="text-fg-2" strokeWidth={2} />
        </span>

        {/* Scrim and controls bar. */}
        <span className="absolute inset-x-0 bottom-0 h-[32%] bg-gradient-to-b from-transparent to-black/70" />
        <span className="absolute left-1/2 top-1/2 flex size-12 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full bg-inverse text-on-inverse shadow-[0_12px_32px_rgba(0,0,0,0.35)] transition-transform duration-500 ease-spring group-hover:scale-105 group-active:scale-[0.97] motion-reduce:transition-none md:size-[88px]">
          <Play className="ml-0.5 size-5 fill-current md:ml-1 md:size-8" strokeWidth={2} />
        </span>
        <span className="absolute inset-x-0 bottom-0 flex h-9 items-center gap-2.5 px-3 md:h-14 md:gap-3.5 md:px-6">
          <Play className="size-3 fill-current text-fg md:size-4" strokeWidth={2} />
          <span className="type-caption tabular-nums text-fg">0:00</span>
          <span className="h-[3px] flex-1 rounded-full bg-fg/90 md:h-1" />
          <span className="type-caption tabular-nums text-fg-2">{FILM.durationLabel}</span>
          <span className="hidden rounded-[4px] border border-fg-2 px-[5px] py-px text-[13px] font-semibold leading-[18px] text-fg md:inline-block">
            CC
          </span>
        </span>
      </span>
    </button>
  );
}
