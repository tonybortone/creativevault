"use client";

import { Pause, Play } from "lucide-react";
import { useEffect, useRef, useState, type RefObject } from "react";
import { Favicon, type FaviconName } from "@/components/ui/favicon";

const SITES: Array<{ domain: string; icon: FaviconName }> = [
  { domain: "linear.app", icon: "linear" },
  { domain: "stripe.com", icon: "stripe" },
  { domain: "framer.com", icon: "framer" },
  { domain: "vercel.com", icon: "vercel" },
  { domain: "arc.net", icon: "arc" },
  { domain: "raycast.com", icon: "raycast" },
  { domain: "are.na", icon: "arena" },
  { domain: "substack.com", icon: "substack" },
  { domain: "x.com", icon: "x" },
  { domain: "instagram.com", icon: "instagram" },
  { domain: "youtube.com", icon: "youtube" },
  { domain: "threads.net", icon: "threads" },
  { domain: "linkedin.com", icon: "linkedin" },
  { domain: "tiktok.com", icon: "tiktok" },
];

function Pill({ domain, icon }: { domain: string; icon: FaviconName }) {
  return (
    <li className="flex shrink-0 items-center gap-2 rounded-pill border border-line bg-card py-1.5 pl-1.5 pr-3.5">
      <Favicon name={icon} size={24} radius={6} />
      <span className="type-label font-normal text-fg-2 md:type-body md:text-[15px]">{domain}</span>
    </li>
  );
}

/** Eases the marquee's speed towards `target` (0 stops it, 1 is full speed), starting from where it is. */
function useMarqueeSpeed(track: RefObject<HTMLDivElement | null>, target: number) {
  useEffect(() => {
    const anim = track.current?.getAnimations()[0];
    if (!anim) return; // reduced motion: no animation to steer
    const from = anim.playbackRate;
    const span = target === 0 ? 520 : 700;
    const start = performance.now();
    let raf = 0;
    const tick = (now: number) => {
      const p = Math.min(1, (now - start) / span);
      anim.playbackRate = from + (target - from) * (1 - (1 - p) ** 3); // ease out
      if (p < 1) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [track, target]);
}

/**
 * Sources marquee: sites people save from (sources, never customers).
 * Two copies of the pills move by half the track width in 24 s, then loop. Under a mouse it glides to a stop
 * and picks up speed again when the mouse leaves, instead of freezing. A quiet Pause and Play control next to the
 * label stops it for good (WCAG 2.2.2): invisible until the section is hovered or the control has keyboard focus,
 * and visible while paused. Without JavaScript, CSS still pauses it on hover.
 * Reduced motion: a static row and no control. The second copy is hidden from assistive technology.
 */
export function Sources() {
  const track = useRef<HTMLDivElement>(null);
  const [paused, setPaused] = useState(false);
  const [hover, setHover] = useState(false);
  const marquee = useRef<HTMLDivElement>(null);
  // Tells the CSS that JavaScript steers the speed now, so its hover pause steps aside.
  useEffect(() => marquee.current?.setAttribute("data-ready", ""), []);
  useMarqueeSpeed(track, paused || hover ? 0 : 1);

  return (
    <section aria-labelledby="sources-title" className="group/sources flex flex-col items-center gap-3.5 pb-3 pt-7 md:gap-[22px] md:pb-6 md:pt-14">
      <div className="relative px-5">
        <h2 id="sources-title" className="type-caption text-center text-fg-3 md:type-label md:font-normal">
          Save from any site you visit, like these
        </h2>
        <button
          type="button"
          onClick={() => setPaused(!paused)}
          aria-label={paused ? "Play the list of sites" : "Pause the list of sites"}
          data-paused={paused}
          className="absolute left-full top-1/2 flex size-7 -translate-x-3 -translate-y-1/2 items-center justify-center rounded-full border border-line bg-card text-fg-2 opacity-0 transition-[opacity,scale] duration-[380ms] ease-snappy hover:text-fg focus-visible:opacity-100 active:scale-[0.92] group-hover/sources:opacity-100 data-[paused=true]:opacity-100 motion-reduce:hidden"
        >
          {paused ? <Play size={12} strokeWidth={2.25} fill="currentColor" aria-hidden="true" /> : <Pause size={12} strokeWidth={2.25} fill="currentColor" aria-hidden="true" />}
        </button>
      </div>
      <div
        ref={marquee}
        onPointerEnter={(e) => e.pointerType === "mouse" && setHover(true)}
        onPointerLeave={() => setHover(false)}
        className="marquee marquee-mask w-full overflow-hidden rounded-[8px] py-0.5"
      >
        <div ref={track} className="marquee-track flex w-max">
          <ul className="flex shrink-0 gap-3 pr-3">
            {SITES.map((s) => (
              <Pill key={s.domain} {...s} />
            ))}
          </ul>
          <ul aria-hidden="true" className="flex shrink-0 gap-3 pr-3">
            {SITES.map((s) => (
              <Pill key={s.domain} {...s} />
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
