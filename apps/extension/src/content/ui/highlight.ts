// Blue box around the element under the cursor, its label ("Section ·
// 300 × 220") and the key hint next to it.
//
// Motion: when the target changes, the box glides to it on a soft spring
// instead of jumping, and the label and hint ride along. Once it has settled
// it tracks the element exactly, so scrolling never lags. Under reduced
// motion it moves at once.

import { rectInTop } from '../frames';
import { h, prefersReducedMotion } from '../../ui/dom';

const OUTSET = 4;
const LABEL_GAP = 28;
/** Spring: stiff enough to feel direct, damped just under critical, so it settles without a wobble. */
const STIFFNESS = 520;
const DAMPING = 42;

export interface Box {
  x: number;
  y: number;
  w: number;
  h: number;
}

/** One step of a damped spring for each side of the box. Exported for tests. */
export function springStep(current: Box, velocity: Box, target: Box, dt: number): { current: Box; velocity: Box } {
  const next = { ...current };
  const vel = { ...velocity };
  for (const k of ['x', 'y', 'w', 'h'] as const) {
    const accel = STIFFNESS * (target[k] - current[k]) - DAMPING * velocity[k];
    vel[k] = velocity[k] + accel * dt;
    next[k] = current[k] + vel[k] * dt;
  }
  return { current: next, velocity: vel };
}

/** Close enough to stop animating: under half a pixel and nearly still. */
export const settled = (a: Box, b: Box, v: Box) =>
  (['x', 'y', 'w', 'h'] as const).every((k) => Math.abs(a[k] - b[k]) < 0.5 && Math.abs(v[k]) < 8);

export class Highlight {
  readonly box = h('div', { class: 'cv-hl', 'data-testid': 'cv-highlight' });
  readonly label = h('div', { class: 'cv-label', 'data-testid': 'cv-label' });
  readonly hint = h(
    'div',
    { class: 'cv-hint', 'aria-hidden': 'true' },
    ...[
      ['Click', 'save'],
      ['↑', 'bigger'],
      ['↓', 'smaller'],
      ['Esc', 'stop'],
    ].map(([key, word]) => h('div', { class: 'cv-hint-item' }, h('span', { class: 'cv-key' }, key!), h('span', { class: 'cv-hint-word' }, word!))),
  );
  private target: Element | null = null;
  private frame = 0;
  private current: Box | null = null;
  private velocity: Box = { x: 0, y: 0, w: 0, h: 0 };
  private gliding = false;
  private last = 0;
  private flashTimer = 0;
  /** A flash message holds the hint row; the row comes back when it ends. */
  private flashing = false;
  /** Whether the row ends with ⌥ Return saves it as a section (a code block is outlined). */
  private sectionKey = false;
  private readonly hintItems: Node[] = [];

  constructor(private readonly parent: HTMLElement) {
    this.hintItems = [...this.hint.childNodes];
  }

  /** A short message where the key hint is, for `ms`; then the hint again, or nothing. */
  flash(text: string, ms = 2000) {
    const hadHint = this.hint.isConnected && this.hint.firstChild === this.hintItems[0];
    window.clearTimeout(this.flashTimer);
    this.hint.replaceChildren(h('div', { class: 'cv-hint-item' }, h('span', { class: 'cv-hint-word cv-hint-message' }, text)));
    if (!this.hint.isConnected && this.target) this.parent.append(this.hint);
    this.flashing = true;
    this.flashTimer = window.setTimeout(() => {
      this.flashing = false;
      // The row as it is now: an outline that moved onto a code block meanwhile keeps its ⌥ Return.
      this.renderHint();
      if (!hadHint) this.hint.remove();
    }, ms);
  }

  private renderHint() {
    this.hint.replaceChildren(...this.hintItems, ...(this.sectionKey ? [this.sectionHint] : []));
  }

  /** Stops following, and leaves the outline where it is for the overlay to fade out. */
  detach() {
    cancelAnimationFrame(this.frame);
    window.clearTimeout(this.flashTimer);
    this.flashing = false;
    this.target = null;
  }

  /** The hint row, with ⌥ Return saves it as a section on a code block. */
  private readonly sectionHint = h('div', { class: 'cv-hint-item', 'data-hint': 'section' }, h('span', { class: 'cv-key' }, '⌥ Return'), h('span', { class: 'cv-hint-word' }, 'saves it as a section'));

  show(target: Element, text: string, options: { hint?: boolean; sectionKey?: boolean } = {}) {
    const changed = target !== this.target;
    this.target = target;
    this.label.textContent = text;
    this.box.removeAttribute('data-state');
    this.label.removeAttribute('data-state');
    const fresh = !this.box.isConnected;
    if (fresh) {
      this.parent.append(this.box, this.label);
      this.current = null;
    }
    if (options.hint !== false) {
      if (!this.hint.isConnected) this.parent.append(this.hint);
      this.sectionKey = Boolean(options.sectionKey);
      // While a message shows, the row waits for it to end.
      if (!this.flashing) this.renderHint();
    } else {
      this.sectionKey = false;
      this.hint.remove();
    }
    // A new target glides from where the box is; the first one appears in place.
    if (changed && !fresh && this.current && !prefersReducedMotion()) {
      this.gliding = true;
      this.last = performance.now();
    }
    // The label's new words fade in as it rides along (a fade alone under reduced motion).
    if (changed && !fresh) {
      const still = prefersReducedMotion();
      this.label.animate?.(still ? [{ opacity: 0.4 }, { opacity: 1 }] : [{ opacity: 0.4, translate: '0 3px' }, { opacity: 1, translate: '0 0' }], { duration: 160, easing: 'cubic-bezier(0.22, 1, 0.36, 1)' });
    }
    this.place(performance.now());
    this.follow();
  }

  setState(state: 'saved' | null, text?: string) {
    if (state) {
      this.box.setAttribute('data-state', state);
      this.label.setAttribute('data-state', state);
    } else {
      this.box.removeAttribute('data-state');
      this.label.removeAttribute('data-state');
    }
    if (text) this.label.textContent = text;
    this.hint.remove();
  }

  hide() {
    cancelAnimationFrame(this.frame);
    window.clearTimeout(this.flashTimer);
    this.target = null;
    this.current = null;
    this.gliding = false;
    this.box.remove();
    this.label.remove();
    this.hint.remove();
  }

  /** Keeps the box on the element while the page scrolls or animates. */
  private follow() {
    cancelAnimationFrame(this.frame);
    const tick = (now: number) => {
      if (!this.target) return;
      this.place(now);
      this.frame = requestAnimationFrame(tick);
    };
    this.frame = requestAnimationFrame(tick);
  }

  rect(): DOMRect | null {
    return this.target ? rectInTop(this.target) : null;
  }

  private place(now: number) {
    if (!this.target) return;
    const r = rectInTop(this.target);
    const goal: Box = { x: r.left - OUTSET, y: r.top - OUTSET, w: r.width + OUTSET * 2, h: r.height + OUTSET * 2 };
    if (this.gliding && this.current) {
      // Fixed steps of at most 1/60 s keep the spring stable after a slow frame.
      let dt = Math.min(0.05, Math.max(0, (now - this.last) / 1000));
      while (dt > 0) {
        const step = Math.min(dt, 1 / 60);
        ({ current: this.current, velocity: this.velocity } = springStep(this.current, this.velocity, goal, step));
        dt -= step;
      }
      if (settled(this.current, goal, this.velocity)) this.gliding = false;
    }
    if (!this.gliding) {
      this.current = goal;
      this.velocity = { x: 0, y: 0, w: 0, h: 0 };
    }
    this.last = now;
    const b = this.current!;
    const radius = parseFloat(getComputedStyle(this.target).borderTopLeftRadius) || 0;
    // Position by transform; the size is set on a box with nothing inside it.
    this.box.style.transform = `translate3d(${b.x}px, ${b.y}px, 0)`;
    this.box.style.width = `${Math.max(0, b.w)}px`;
    this.box.style.height = `${Math.max(0, b.h)}px`;
    this.box.style.borderRadius = `${Math.min(radius + OUTSET, 28)}px`;

    // Label above the box, or inside it when there is no room above.
    const labelWidth = this.label.offsetWidth || 140;
    const labelHeight = this.label.offsetHeight || 24;
    const above = b.y - LABEL_GAP >= 4;
    const top = above ? b.y - LABEL_GAP : b.y + 8;
    const left = Math.max(4, Math.min(b.x + (above ? 0 : 8), window.innerWidth - labelWidth - 4));
    this.label.style.transform = `translate3d(${left}px, ${top}px, 0)`;
    if (this.hint.isConnected) {
      const hintLeft = left + labelWidth + 8;
      const hintHeight = this.hint.offsetHeight || 32;
      const fits = hintLeft + (this.hint.offsetWidth || 334) < window.innerWidth - 4;
      const hintTop = fits ? top - (hintHeight - labelHeight) / 2 : top + labelHeight + 8;
      this.hint.style.transform = `translate3d(${fits ? hintLeft : left}px, ${hintTop}px, 0)`;
    }
  }
}
