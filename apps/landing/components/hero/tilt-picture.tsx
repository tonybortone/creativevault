"use client";

import { AnimatePresence, useMotionValue, useReducedMotion, useSpring, useTransform } from "motion/react";
import * as m from "motion/react-m";
import { CircleCheck, Droplet, PanelsTopLeft, Play, Type, X } from "lucide-react";
import { useRef, type CSSProperties, type PointerEvent } from "react";
import { Picture } from "@/components/ui/picture";
import { duration, ease, springs } from "@/lib/motion";
import { SAVES, useHero, type SaveKind } from "./hero-state";

/** Largest tilt in degrees, reached at the corners. */
const MAX_TILT = 6;

/**
 * Where the saves sit in the app picture (public/images/hero-library, 1792 x 1120), as fractions of it.
 * The first save's box (card plus its name and source, with a little room), and the step to the next column and row.
 */
const GRID = { left: 385 / 1792, top: 288 / 1120, width: 433 / 1792, height: 350 / 1120, colStep: 462 / 1792, rowStep: 374 / 1120 };

const TAGS: Record<SaveKind, { label: string; Icon: typeof Play }> = {
  section: { label: "Section", Icon: PanelsTopLeft },
  animation: { label: "Animation", Icon: Play },
  colour: { label: "Colour", Icon: Droplet },
  font: { label: "Font", Icon: Type },
};

/** The save under a point of the picture (fractions), or null outside the grid of saves. */
function saveAt(x: number, y: number): number | null {
  const right = GRID.left + 2 * GRID.colStep + GRID.width;
  if (x < GRID.left || x > right || y < GRID.top) return null;
  const gap = GRID.colStep - GRID.width;
  const col = Math.min(2, Math.max(0, Math.floor((x - GRID.left + gap / 2) / GRID.colStep)));
  const row = Math.min(1, Math.max(0, Math.floor((y - GRID.top + gap / 2) / GRID.rowStep)));
  return row * 3 + col;
}

/**
 * The signature moment: the helper's blue picker, on the app window.
 * It points at the save that matches the kind in the sentence and glides to the next one on the gentle
 * spring each time the kind changes; on arrival a soft ring pulses once, as when the helper captures something.
 * A mouse on the window moves it to the save under the pointer (on the float spring), with that save's kind tag.
 * Moves with transforms only: every save box has the same size, so the outline only translates.
 */
function Picker() {
  const { target, pointing } = useHero();
  const col = target % 3;
  const row = Math.floor(target / 3);
  const tag = TAGS[SAVES[target].kind];

  return (
    <m.span
      aria-hidden="true"
      className="pointer-events-none absolute block motion-reduce:hidden"
      style={{
        left: `${GRID.left * 100}%`,
        top: `${GRID.top * 100}%`,
        width: `${GRID.width * 100}%`,
        height: `${GRID.height * 100}%`,
      }}
      initial={false}
      animate={{ x: `${(col * GRID.colStep * 100) / GRID.width}%`, y: `${(row * GRID.rowStep * 100) / GRID.height}%` }}
      transition={pointing ? springs.float : springs.gentle}
    >
      <span className="intro-appear absolute inset-0 block" style={{ "--d": "1.7s" } as CSSProperties}>
        <span className="absolute inset-0 rounded-[5px] border-[1.5px] border-blue bg-blue/10 md:rounded-[11px] md:border-2" />
        {/* The capture ring: plays once each time the picker settles on a save. */}
        <m.span
          key={target}
          className="absolute -inset-px rounded-[6px] border-2 border-blue md:rounded-[12px]"
          initial={{ opacity: 0, scale: 1 }}
          animate={{ opacity: [0, 0.7, 0], scale: [1, 1, 1.08] }}
          transition={{ duration: 0.7, delay: 0.38, ease: ease.out, times: [0, 0.15, 1] }}
        />
        {/* The kind tag sits inside the outline's top corner, so it never covers the save above. */}
        <span className="absolute left-2 top-2 hidden md:block">
          <AnimatePresence initial={false} mode="popLayout">
            <m.span
              key={tag.label}
              className="type-caption flex items-center gap-1.5 whitespace-nowrap rounded-[7px] bg-blue py-1 pl-1.5 pr-2 font-semibold text-on-inverse shadow-[0_6px_16px_rgba(0,0,0,0.35)]"
              initial={{ opacity: 0, y: 6, filter: "blur(4px)" }}
              animate={{ opacity: 1, y: 0, filter: "blur(0px)", transition: { ...springs.smooth, opacity: { duration: duration.base, ease: ease.out } } }}
              exit={{ opacity: 0, y: -4, filter: "blur(4px)", transition: { duration: duration.fast, ease: ease.in } }}
            >
              <tag.Icon size={13} strokeWidth={2.25} />
              {tag.label}
            </m.span>
          </AnimatePresence>
        </span>
      </span>
    </m.span>
  );
}

/**
 * The app window in the hero, with a 3D tilt that follows a mouse or pen.
 * It sets down on load (CSS, tipped back and low, landing flat on a heavy spring). Under a pointer the near corner
 * tips towards the viewer on the float spring (up to 6 degrees, perspective 1200 px) and the window lifts a little.
 * A soft light follows the pointer (a large gradient moved with transforms, never repainted), and the deep shadow
 * falls away from it. Everything settles back flat on the spring when the pointer leaves.
 * Touch and reduced motion: a still picture.
 */
export function TiltPicture() {
  const reduce = useReducedMotion();
  const ref = useRef<HTMLDivElement>(null);
  const { setPointed } = useHero();

  // Pointer position over the picture, 0 to 1 on each axis. 0.5 is the centre (flat).
  const px = useMotionValue(0.5);
  const py = useMotionValue(0.5);
  const active = useMotionValue(0);

  const sx = useSpring(px, springs.float);
  const sy = useSpring(py, springs.float);
  const sActive = useSpring(active, springs.float);

  // Right half under the pointer: the right edge comes forward (negative rotateY). Bottom half: bottom comes forward.
  const rotateY = useTransform(sx, [0, 1], [MAX_TILT, -MAX_TILT]);
  const rotateX = useTransform(sy, [0, 1], [-MAX_TILT, MAX_TILT]);
  const lift = useTransform(sActive, [0, 1], [1, 1.012]);
  // The light is twice the window's size, so moving it by half its width spans the whole window.
  const lightX = useTransform(sx, (v) => `${(v - 0.5) * 50}%`);
  const lightY = useTransform(sy, (v) => `${(v - 0.5) * 50}%`);
  const shadowX = useTransform(sx, [0, 1], [18, -18]);
  const shadowY = useTransform(sy, [0, 1], [26, -6]);

  const onMove = (e: PointerEvent<HTMLDivElement>) => {
    if (reduce || e.pointerType === "touch" || !ref.current) return;
    const r = ref.current.getBoundingClientRect();
    const x = Math.min(1, Math.max(0, (e.clientX - r.left) / r.width));
    const y = Math.min(1, Math.max(0, (e.clientY - r.top) / r.height));
    px.set(x);
    py.set(y);
    active.set(1);
    setPointed(saveAt(x, y));
  };
  const onLeave = () => {
    px.set(0.5);
    py.set(0.5);
    active.set(0);
    setPointed(null);
  };

  return (
    <div
      ref={ref}
      onPointerMove={onMove}
      onPointerLeave={onLeave}
      className="intro-set relative mx-auto w-full max-w-[1000px] [perspective:1200px]"
      style={{ "--d": "0.7s" } as CSSProperties}
    >
      <m.div className="relative [transform-style:preserve-3d]" style={reduce ? undefined : { rotateX, rotateY, scale: lift }}>
        {/* Resting shadow, plus a deeper one that fades in while the window is tilted and falls away from the light. */}
        <span
          aria-hidden="true"
          className="absolute inset-0 rounded-[10px] shadow-[0_24px_60px_-12px_rgba(0,0,0,0.6),0_2px_6px_rgba(0,0,0,0.25)] md:rounded-[14px]"
        />
        <m.span
          aria-hidden="true"
          className="absolute inset-0 rounded-[10px] shadow-[0_48px_100px_-16px_rgba(0,0,0,0.75)] md:rounded-[14px]"
          style={{ opacity: sActive, x: shadowX, y: shadowY }}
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
          <m.span
            aria-hidden="true"
            className="pointer-events-none absolute -left-1/2 -top-1/2 size-[200%] bg-[radial-gradient(circle_at_center,rgb(255_255_255/0.14),rgb(255_255_255/0)_30%)]"
            style={{ x: lightX, y: lightY, opacity: sActive }}
          />
        </div>

        {/* The picker floats a little in front of the window, so it moves with depth while the window tilts. */}
        <span aria-hidden="true" className="pointer-events-none absolute inset-0 [transform:translateZ(14px)]">
          <Picker />
        </span>

        {/* Toast "Saved to Motion": drops in at 2.5 s and leaves at 6.2 s. Floats further in front of the window. */}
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
