"use client";

import { Pause, Play } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/cn";
import { prefersReducedMotion } from "@/lib/motion";

/**
 * A short silent loop of the real product (specs/landing-bento.md 4.3). One element: the poster is the loop's first
 * frame, which is also its last, so nothing swaps when playback starts. The sources attach only once the video is
 * within a viewport of the screen; it plays while 60 percent of it is visible and the tab is visible, and pauses
 * otherwise. It never starts by itself under reduced motion or Save Data: the poster shows with Play.
 * The control is always visible (WCAG 2.2.2): the same quiet round button as the card loops, 44 px on phones.
 * Decorative (aria-hidden); the panel around it says the same thing in words.
 */
export function LoopVideo({ name, width, height, className }: { name: string; width: number; height: number; className?: string }) {
  const ref = useRef<HTMLVideoElement>(null);
  const [near, setNear] = useState(false);
  const [userPaused, setUserPaused] = useState<boolean | null>(null);
  const [playing, setPlaying] = useState(false);
  const state = useRef({ visible: false, paused: false });

  // Attach the sources once the video is within one viewport.
  useEffect(() => {
    const video = ref.current;
    if (!video) return;
    const io = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) {
          setNear(true);
          io.disconnect();
        }
      },
      { rootMargin: "100% 0px" },
    );
    io.observe(video);
    return () => io.disconnect();
  }, []);

  useEffect(() => {
    if (near) ref.current?.load();
  }, [near]);

  // Play while mostly visible, the tab is visible and nothing asks it to wait.
  useEffect(() => {
    const video = ref.current;
    if (!video || !near) return;
    const saveData = Boolean((navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData);
    state.current.paused = userPaused ?? (prefersReducedMotion() || saveData);
    const update = () => {
      if (state.current.visible && !state.current.paused && !document.hidden) {
        video.play().catch(() => undefined);
      } else {
        video.pause();
      }
    };
    const io = new IntersectionObserver(
      ([entry]) => {
        state.current.visible = entry.intersectionRatio >= 0.59;
        update();
      },
      { threshold: [0, 0.6] },
    );
    io.observe(video);
    const onPlay = () => setPlaying(true);
    const onPause = () => setPlaying(false);
    video.addEventListener("play", onPlay);
    video.addEventListener("pause", onPause);
    document.addEventListener("visibilitychange", update);
    update();
    return () => {
      io.disconnect();
      video.removeEventListener("play", onPlay);
      video.removeEventListener("pause", onPause);
      document.removeEventListener("visibilitychange", update);
    };
  }, [near, userPaused]);

  return (
    <span className={cn("relative block", className)}>
      <video
        ref={ref}
        muted
        playsInline
        loop
        preload="none"
        width={width}
        height={height}
        poster={`/media/${name}-poster.webp`}
        aria-hidden="true"
        className="block h-auto w-full"
      >
        {near ? (
          <>
            <source src={`/media/${name}.webm`} type='video/webm; codecs="vp9"' />
            <source src={`/media/${name}.mp4`} type='video/mp4; codecs="avc1.640028"' />
          </>
        ) : null}
      </video>
      <button
        type="button"
        onClick={() => setUserPaused(playing)}
        aria-label={playing ? "Pause the video" : "Play the video"}
        className="absolute bottom-3 right-3 flex size-11 items-center justify-center rounded-full border border-line bg-card text-fg-2 transition-[background-color,color,scale] duration-[380ms] ease-snappy hover:bg-elevated hover:text-fg focus-visible:bg-elevated focus-visible:text-fg active:scale-[0.92] md:size-9"
      >
        {playing ? (
          <Pause size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
        ) : (
          <Play size={14} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />
        )}
      </button>
    </span>
  );
}
