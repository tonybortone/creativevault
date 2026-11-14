"use client";

import { CircleCheck, Pause, Play, X } from "lucide-react";
import { useInView, useReducedMotion } from "motion/react";
import { useCallback, useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { Picture } from "@/components/ui/picture";
import { cn } from "@/lib/cn";
import { FILM, PLAY_FILM_EVENT, PREVIEW_DELAY_MS } from "@/lib/film";

/**
 * The film player in the hero with its five chapters (spec sections 3 and 6).
 *
 * 1. Poster: the library window, the "Saved to Motion" toast and the controls bar.
 * 2. Preview: once the intro is over and the player is in view, a muted 8 s loop plays over the poster.
 *    It has its own Pause button and stops when the player leaves the screen. Never with reduced motion.
 * 3. Film: a click on the player, on "Watch the film" or on a chapter swaps in a <video> with native
 *    controls, muted with captions on, so keyboard, captions and sound work the way the browser does them.
 */
export function FilmPlayer() {
  const reduce = useReducedMotion();
  const [film, setFilm] = useState(false);
  const [introDone, setIntroDone] = useState(false);
  const [userPaused, setUserPaused] = useState(false);
  const startAt = useRef(0);
  const filmRef = useRef<HTMLVideoElement>(null);
  const previewRef = useRef<HTMLVideoElement>(null);
  const frameRef = useRef<HTMLDivElement>(null);

  // Load the preview only when the player is within 600 px, play it only while it is half in view.
  const near = useInView(frameRef, { margin: "600px 0px" });
  const visible = useInView(frameRef, { amount: 0.5 });

  useEffect(() => {
    const id = window.setTimeout(() => setIntroDone(true), PREVIEW_DELAY_MS);
    return () => window.clearTimeout(id);
  }, []);

  const showPreview = !film && !reduce && introDone && near;
  const previewPlaying = showPreview && visible && !userPaused;

  useEffect(() => {
    const video = previewRef.current;
    if (!video) return;
    if (previewPlaying) void video.play().catch(() => undefined);
    else video.pause();
  }, [previewPlaying, showPreview]);

  const play = useCallback((time = 0) => {
    startAt.current = time;
    const video = filmRef.current;
    if (video) {
      seek(video, time);
      void video.play().catch(() => undefined);
      video.focus({ preventScroll: true });
    } else {
      setFilm(true);
    }
  }, []);

  // "Watch the film" scrolls to the player and starts the film.
  useEffect(() => {
    const onPlayFilm = () => {
      const smooth = !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      frameRef.current?.scrollIntoView({ behavior: smooth ? "smooth" : "auto", block: "center" });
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
        {film ? (
          <video
            ref={(node) => {
              filmRef.current = node;
              if (node && node.dataset.ready !== "true") {
                node.dataset.ready = "true";
                node.focus({ preventScroll: true });
              }
            }}
            className="absolute inset-0 h-full w-full bg-card object-contain"
            controls
            autoPlay
            muted
            playsInline
            preload="auto"
            aria-label="CreativeVault film, 40 seconds"
            onLoadedMetadata={(e) => seek(e.currentTarget, startAt.current)}
          >
            {FILM.sources.map((s) => (
              <source key={s.src} src={s.src} type={s.type} />
            ))}
            <track kind="captions" src={FILM.captions} srcLang="en" label="English" default />
            <track kind="chapters" src={FILM.chapterTrack} srcLang="en" label="Chapters" />
          </video>
        ) : (
          <>
            <Poster
              onPlay={() => play(0)}
              preview={
                showPreview ? (
                  <video
                    ref={previewRef}
                    className="preview-in absolute inset-0 h-full w-full object-cover"
                    muted
                    loop
                    playsInline
                    preload="auto"
                    aria-hidden="true"
                    tabIndex={-1}
                  >
                    <source src={FILM.preview.src} type={FILM.preview.type} />
                  </video>
                ) : null
              }
              live={showPreview && !userPaused}
            />
            {showPreview ? (
              <button
                type="button"
                onClick={() => setUserPaused((p) => !p)}
                aria-label={userPaused ? "Play the preview" : "Pause the preview"}
                aria-pressed={userPaused}
                className="absolute bottom-0 left-0 z-10 flex size-11 items-center justify-center rounded-full text-fg md:bottom-1.5 md:left-3"
              >
                {userPaused ? (
                  <Play className="size-3.5 fill-current md:size-4" strokeWidth={2} aria-hidden="true" />
                ) : (
                  <Pause className="size-3.5 fill-current md:size-4" strokeWidth={2} aria-hidden="true" />
                )}
              </button>
            ) : null}
          </>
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
            >
              <span className="block overflow-hidden rounded-[10px] border border-line transition-[border-color,transform] duration-500 ease-spring group-hover:-translate-y-1 group-hover:border-fg-2 group-focus-visible:border-fg-2 motion-reduce:transition-none motion-reduce:group-hover:translate-y-0 md:rounded-[12px]">
                <Picture name={c.image} alt="" width={422} height={264} />
              </span>
              <span className="flex flex-col gap-0.5">
                <span className="type-caption text-fg-3">
                  <span className="sr-only">Play the film from </span>
                  {c.label}
                </span>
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
  video.currentTime = Math.min(time, Math.max(0, video.duration - 0.5));
}

/**
 * The poster: library window and play button as one button. The toast and the controls bar are drawn
 * on top as a separate, non interactive layer, so the button's name is only its label.
 */
function Poster({ onPlay, preview, live }: { onPlay: () => void; preview: ReactNode; live: boolean }) {
  return (
    <>
      <button
        type="button"
        onClick={onPlay}
        className="group absolute inset-0 block h-full w-full cursor-pointer text-left"
        aria-label="Play the film, 40 seconds, muted with captions"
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
              priority
              sizes="(min-width: 1180px) 896px, 80vw"
            />
          </span>

          {preview}

          {/* Scrim and big play button. */}
          <span className="absolute inset-x-0 bottom-0 h-[32%] bg-gradient-to-b from-transparent to-black/70" />
          <span className="absolute left-1/2 top-1/2 flex size-12 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full bg-inverse text-on-inverse shadow-[0_12px_32px_rgba(0,0,0,0.35)] transition-transform duration-500 ease-spring group-hover:scale-105 group-active:scale-[0.97] motion-reduce:transition-none md:size-[88px]">
            <Play className="ml-0.5 size-5 fill-current md:ml-1 md:size-8" strokeWidth={2} />
          </span>
        </span>
      </button>

      <span aria-hidden="true" className="pointer-events-none absolute inset-0">
        {/* Toast "Saved to Motion": drops in at 2.5 s and leaves at 6.2 s. */}
        <span className="intro-toast absolute left-[76.6%] top-[22.2%] hidden items-center gap-3 rounded-[14px] bg-toast py-2.5 pl-3.5 pr-2.5 shadow-[0_10px_30px_rgba(0,0,0,0.25)] lg:flex">
          <CircleCheck size={18} className="text-green" strokeWidth={2} />
          <span className="type-body text-[15px] text-fg">Saved to Motion</span>
          <span className="type-body text-[15px] text-teal">Undo</span>
          <X size={16} className="text-fg-2" strokeWidth={2} />
        </span>

        {/* Controls bar. */}
        <span className="absolute inset-x-0 bottom-0 flex h-11 items-center gap-2.5 pl-11 pr-3 md:h-14 md:gap-3.5 md:pl-14 md:pr-6">
          <span className="type-caption tabular-nums text-fg">0:00</span>
          <span className="relative h-[3px] flex-1 overflow-hidden rounded-full bg-fg/30 md:h-1">
            <span className={cn("preview-bar absolute inset-y-0 left-0 w-1/5 rounded-full bg-fg", live && "preview-progress")} />
          </span>
          <span className="type-caption tabular-nums text-fg-2">{FILM.durationLabel}</span>
          <span className="hidden rounded-[4px] border border-fg-2 px-[5px] py-px text-[13px] font-semibold leading-[18px] text-fg md:inline-block">
            CC
          </span>
        </span>
      </span>
    </>
  );
}
