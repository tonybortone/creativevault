"use client";

import { Component, createRef, type ReactNode } from "react";
import { animateSafely, prefersReducedMotion, springTiming, type SpringName } from "@/lib/motion";

type Box = { lx: number; ly: number; vx: number; vy: number };
type Width = { layout: number; visual: number };
type Snapshot = { boxes: Map<HTMLElement, Box>; widths: Map<HTMLElement, Width> };

/** Current x and y offset of a running transform animation on the element (0 when none). */
function liveOffset(el: HTMLElement) {
  const t = getComputedStyle(el).transform;
  if (!t || t === "none") return { x: 0, y: 0 };
  const m = new DOMMatrixReadOnly(t);
  return { x: m.m41, y: m.m42 };
}

/**
 * Layout position of `el` in the page, ignoring transforms and scrolling. Measured in the page, not in the group,
 * because the group itself may re-centre when its content changes width (a shrink wrapped heading does).
 */
function layoutOf(el: HTMLElement) {
  let x = 0;
  let y = 0;
  let node: HTMLElement | null = el;
  while (node) {
    x += node.offsetLeft;
    y += node.offsetTop;
    node = node.offsetParent as HTMLElement | null;
  }
  return { x, y };
}

/**
 * FLIP for a line of text and pills, with transforms only (no layout animation, no layout shift).
 *
 * Children mark what may move with `data-flip`, and morphing pills with `data-pill` (holding a
 * `data-pill-mid` bar and a `data-pill-cap` right end, see the hero Pill). Right before React changes the DOM,
 * the group records where everything is; right after, anything whose layout moved is put back where it was
 * with a transform and released on a spring. A pill whose width changed stretches the same way: its right end
 * slides and its middle bar scales, so the rounded ends never distort.
 * A change in the middle of a move starts from where things are on screen, so moves blend instead of jumping.
 * Reduced motion: things simply snap to their new place.
 */
export class FlipGroup extends Component<{ children: ReactNode; className?: string; spring?: SpringName }> {
  private root = createRef<HTMLSpanElement>();
  private running = new WeakMap<HTMLElement, Animation[]>();

  getSnapshotBeforeUpdate(): Snapshot | null {
    const root = this.root.current;
    if (!root) return null;
    const boxes = new Map<HTMLElement, Box>();
    root.querySelectorAll<HTMLElement>("[data-flip]").forEach((el) => {
      const l = layoutOf(el);
      const v = liveOffset(el);
      boxes.set(el, { lx: l.x, ly: l.y, vx: l.x + v.x, vy: l.y + v.y });
    });
    const widths = new Map<HTMLElement, Width>();
    root.querySelectorAll<HTMLElement>("[data-pill]").forEach((pill) => {
      const cap = pill.querySelector<HTMLElement>("[data-pill-cap]");
      const layout = pill.offsetWidth;
      widths.set(pill, { layout, visual: layout + (cap ? liveOffset(cap).x : 0) });
    });
    return { boxes, widths };
  }

  componentDidUpdate(_: unknown, __: unknown, snap: Snapshot | null) {
    const root = this.root.current;
    if (!root || !snap || prefersReducedMotion()) return;
    const timing: KeyframeAnimationOptions = springTiming(this.props.spring ?? "smooth");

    snap.boxes.forEach((before, el) => {
      if (!el.isConnected) return;
      const now = layoutOf(el);
      // Only a real layout move starts an animation; a re-render mid move leaves it running.
      if (Math.abs(now.x - before.lx) < 0.5 && Math.abs(now.y - before.ly) < 0.5) return;
      this.play(el, [{ transform: `translate(${before.vx - now.x}px, ${before.vy - now.y}px)` }, { transform: "none" }], timing);
    });

    snap.widths.forEach((before, pill) => {
      if (!pill.isConnected) return;
      const width = pill.offsetWidth;
      const height = pill.offsetHeight;
      if (Math.abs(width - before.layout) < 0.5) return;
      // A pill may stack more than one shape (its hover layer): move every right end and bar alike.
      pill.querySelectorAll<HTMLElement>("[data-pill-cap]").forEach((cap) => {
        this.play(cap, [{ transform: `translateX(${before.visual - width}px)` }, { transform: "none" }], timing);
      });
      if (width > height) {
        const from = Math.max(0, (before.visual - height) / (width - height));
        pill.querySelectorAll<HTMLElement>("[data-pill-mid]").forEach((mid) => {
          this.play(mid, [{ transform: `scaleX(${from})` }, { transform: "none" }], timing);
        });
      }
    });
  }

  componentWillUnmount() {
    this.root.current?.querySelectorAll<HTMLElement>("[data-flip], [data-pill-cap], [data-pill-mid]").forEach((el) => {
      this.running.get(el)?.forEach((a) => a.cancel());
    });
  }

  /** Runs in componentDidUpdate, so it must never throw: a refused animation only snaps the element into place. */
  private play(el: HTMLElement, keyframes: Keyframe[], timing: KeyframeAnimationOptions) {
    this.running.get(el)?.forEach((a) => a.cancel());
    const a = animateSafely(el, keyframes, timing);
    if (a) this.running.set(el, [a]);
    else this.running.delete(el);
  }

  render() {
    return (
      <span ref={this.root} className={this.props.className}>
        {this.props.children}
      </span>
    );
  }
}
