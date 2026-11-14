"use client";

import { useMotionTemplate, useMotionValue, useReducedMotion, useSpring, useTransform } from "motion/react";
import * as m from "motion/react-m";
import { CircleCheck, X } from "lucide-react";
import { useRef, type CSSProperties, type PointerEvent } from "react";
import { Picture } from "@/components/ui/picture";
import { spring } from "@/lib/motion";

/** Largest tilt in degrees, reached at the corners. */
const MAX_TILT = 8;

/**
 * The app window in the hero, with a 3D tilt that follows a mouse or pen.
 * The corner under the pointer tips towards the viewer (up to 8 degrees at the corners, perspective 1200 px),
 * a soft glare follows the pointer and the shadow deepens. It settles flat on the spring when the pointer leaves.
 * Touch and reduced motion: a still picture.
 */
export function TiltPicture() {
  const reduce = useReducedMotion();
  const ref = useRef<HTMLDivElement>(null);

  // Pointer position over the picture, 0 to 1 on each axis. 0.5 is the centre (flat).
  const px = useMotionValue(0.5);
  const py = useMotionValue(0.5);
  const active = useMotionValue(0);

  const sx = useSpring(px, spring);
  const sy = useSpring(py, spring);
  const sActive = useSpring(active, spring);

  // Right half under the pointer: the right edge comes forward (negative rotateY). Bottom half: bottom comes forward.
  const rotateY = useTransform(sx, [0, 1], [MAX_TILT, -MAX_TILT]);
  const rotateX = useTransform(sy, [0, 1], [-MAX_TILT, MAX_TILT]);
  const glareX = useTransform(sx, (v) => `${v * 100}%`);
  const glareY = useTransform(sy, (v) => `${v * 100}%`);
  const glare = useMotionTemplate`radial-gradient(circle at ${glareX} ${glareY}, rgb(255 255 255 / 0.16), rgb(255 255 255 / 0) 55%)`;

  const onMove = (e: PointerEvent<HTMLDivElement>) => {
    if (reduce || e.pointerType === "touch" || !ref.current) return;
    const r = ref.current.getBoundingClientRect();
    px.set(Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)));
    py.set(Math.min(1, Math.max(0, (e.clientY - r.top) / r.height)));
    active.set(1);
  };
  const onLeave = () => {
    px.set(0.5);
    py.set(0.5);
    active.set(0);
  };

  return (
    <div
      ref={ref}
      onPointerMove={onMove}
      onPointerLeave={onLeave}
      className="intro-lift relative mx-auto w-full max-w-[1000px] [perspective:1200px]"
      style={{ "--d": "1.1s" } as CSSProperties}
    >
      <m.div className="relative [transform-style:preserve-3d]" style={reduce ? undefined : { rotateX, rotateY }}>
        {/* Resting shadow, plus a deeper one that fades in while the window is tilted. */}
        <span
          aria-hidden="true"
          className="absolute inset-0 rounded-[10px] shadow-[0_24px_60px_-12px_rgba(0,0,0,0.6),0_2px_6px_rgba(0,0,0,0.25)] md:rounded-[14px]"
        />
        <m.span
          aria-hidden="true"
          className="absolute inset-0 rounded-[10px] shadow-[0_48px_100px_-16px_rgba(0,0,0,0.75)] md:rounded-[14px]"
          style={{ opacity: sActive }}
        />

        <div className="relative overflow-hidden rounded-[10px] ring-1 ring-line-strong md:rounded-[14px]">
          <Picture
            name="hero-library"
            alt="The CreativeVault library on a Mac: All saves, 248 saves in 5 spaces, shown as a grid of cards such as Linear hero, Card lift, Stripe mesh, Pricing table, the Geist font and the Arc palette, with spaces like Inspiration and Motion in the sidebar."
            width={1792}
            height={1120}
            hasHalf
            priority
            sizes="(min-width: 1080px) 1000px, 92vw"
          />
          <m.span aria-hidden="true" className="pointer-events-none absolute inset-0" style={{ backgroundImage: glare, opacity: sActive }} />
        </div>

        {/* Toast "Saved to Motion": drops in at 2.5 s and leaves at 6.2 s. Floats a little in front of the window. */}
        <span aria-hidden="true" className="pointer-events-none absolute left-[83%] top-[16%] hidden [transform:translateZ(40px)] lg:block">
          <span className="intro-toast flex items-center gap-3 rounded-[14px] bg-toast py-2.5 pl-3.5 pr-2.5 shadow-[0_10px_30px_rgba(0,0,0,0.35)]">
            <CircleCheck size={18} className="text-green" strokeWidth={2} />
            <span className="type-body whitespace-nowrap text-[15px] text-fg">Saved to Motion</span>
            <span className="type-body text-[15px] text-teal">Undo</span>
            <X size={16} className="text-fg-2" strokeWidth={2} />
          </span>
        </span>
      </m.div>
    </div>
  );
}
