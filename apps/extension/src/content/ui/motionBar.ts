// The bar in Motion once a part or an area is chosen: Record, Save timing
// (a part's timing alone, as before) and Cancel. While it records: a red dot
// with the time, Stop and save, and Cancel. It sits at the bottom of the
// window, or at the top when the area is down there, so it is never in the
// video. A tip names each button's keys on hover and keyboard focus; it sits
// beside the bar, in the bar's own band, so it is never in the video either.

import { h } from '../../ui/dom';
import type { Rect } from '../../shared/messages';

export interface MotionBarActions {
  record: () => void;
  saveTiming: () => void;
  stop: () => void;
  cancel: () => void;
}

/** The bar's band at the window's bottom edge, in CSS pixels, its shadow too: an area reaching into it sends the bar to the top. */
export const BAND = 88;
/** And at the top: 24 px down, 40 tall, and its shadow 44 px below it. */
export const TOP_BAND = 108;
/** How far the bar's shadow reaches past it: each side, above, below (box-shadow 0 12px 32px). */
export const SHADOW = { side: 32, above: 20, below: 44 };

/** How a key named in aria-keyshortcuts shows in the tip. */
const SHOWN: Record<string, string> = { Enter: '↵', Escape: 'Esc' };

export class MotionBar {
  readonly el: HTMLDivElement;
  private readonly time: HTMLSpanElement;
  private readonly tip: HTMLDivElement;
  private readonly tipLabel: HTMLSpanElement;
  private tipFor: HTMLButtonElement | null = null;

  constructor(
    private readonly actions: MotionBarActions,
    /** The tip showed or went: a recording tells the recorder what of the area it covers. */
    private readonly onTip?: () => void,
  ) {
    this.el = h('div', { class: 'cv-bar cv-motion-bar', role: 'toolbar', 'aria-label': 'Motion', 'data-testid': 'cv-motion-bar' }) as HTMLDivElement;
    this.time = h('span', { class: 'cv-rec-time', role: 'timer', 'aria-live': 'off' }) as HTMLSpanElement;
    this.tipLabel = h('span', {}) as HTMLSpanElement;
    this.tip = h('div', { class: 'cv-bar-tip', 'aria-hidden': 'true', hidden: true }, this.tipLabel) as HTMLDivElement;
    this.el.addEventListener('pointerover', (e) => this.showTip(this.buttonFrom(e)));
    this.el.addEventListener('pointerleave', () => this.hideTip());
    this.el.addEventListener('focusin', (e) => {
      const b = this.buttonFrom(e);
      if (b && focusVisible(b)) this.showTip(b);
    });
    this.el.addEventListener('focusout', (e) => {
      if (!this.el.contains(e.relatedTarget as Node | null)) this.hideTip();
    });
    this.el.addEventListener('keydown', (e) => {
      if (!e.isTrusted || (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight')) return;
      const buttons = [...this.el.querySelectorAll('button')];
      const i = buttons.indexOf(e.composedPath()[0] as HTMLButtonElement);
      e.preventDefault();
      e.stopPropagation();
      buttons[(i + (e.key === 'ArrowRight' ? 1 : -1) + buttons.length) % buttons.length]?.focus();
    });
  }

  /** `keys` as aria-keyshortcuts says them: R Enter. */
  private button(item: string, label: string, onclick: () => void, keys: string | null, primary = false) {
    return h('button', { type: 'button', 'data-item': item, 'aria-pressed': primary ? 'true' : null, 'aria-keyshortcuts': keys, onclick: (e: Event) => e.isTrusted && onclick() }, label);
  }

  /** A part or an area is chosen: Record (R or Return), Save timing for a part (T), Cancel (Esc goes back too). */
  choose(part: boolean) {
    this.el.removeAttribute('data-recording');
    this.hideTip();
    this.el.replaceChildren(
      this.button('record', 'Record', this.actions.record, 'R Enter', true),
      ...(part ? [this.button('save-timing', 'Save timing', this.actions.saveTiming, 'T')] : []),
      h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' }),
      this.button('cancel', 'Cancel', this.actions.cancel, 'Escape'),
      this.tip,
    );
  }

  /** Recording: the red dot and the time, Stop and save (S, Return or Esc), Cancel (its button only: it keeps nothing). */
  recording() {
    this.el.setAttribute('data-recording', '');
    this.time.textContent = '0:00';
    this.hideTip();
    this.el.replaceChildren(
      h('span', { class: 'cv-rec' }, h('i', { class: 'cv-rec-dot', 'aria-hidden': 'true' }), this.time),
      h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' }),
      this.button('stop', 'Stop and save', this.actions.stop, 'S Enter Escape', true),
      this.button('cancel', 'Cancel', this.actions.cancel, null),
      this.tip,
    );
  }

  /** Where the tip is in the window while it shows, else null. */
  tipBox(): DOMRect | null {
    if (this.tip.hidden || !this.tip.isConnected) return null;
    const r = this.tip.getBoundingClientRect();
    return r.width > 0 ? r : null;
  }

  private buttonFrom(e: Event): HTMLButtonElement | null {
    const start = e.composedPath()[0] as Element | null;
    const b = start?.closest?.('button');
    return b && this.el.contains(b) ? (b as HTMLButtonElement) : null;
  }

  /** The tip beside the bar: the button's name and its keys. */
  private showTip(b: HTMLButtonElement | null) {
    if (!b) return this.hideTip();
    if (b === this.tipFor && !this.tip.hidden) return;
    const keys = (b.getAttribute('aria-keyshortcuts') ?? '').split(' ').filter(Boolean);
    this.tipLabel.textContent = b.textContent ?? '';
    this.tip.replaceChildren(this.tipLabel, ...keys.map((k) => h('kbd', {}, SHOWN[k] ?? k)));
    this.tip.toggleAttribute('data-keyless', !keys.length);
    const was = this.tip.hidden;
    this.tip.hidden = false;
    this.tipFor = b;
    if (was) this.onTip?.();
  }

  private hideTip() {
    const was = !this.tip.hidden;
    this.tip.hidden = true;
    this.tipFor = null;
    if (was) this.onTip?.();
  }

  setTime(text: string) {
    this.time.textContent = text;
  }

  /**
   * At the bottom, or at the top when the area reaches into the bottom band.
   * An area that reaches into both (a part taller than the window, scrolled)
   * gets the bar where it covers less of it; the recorder keeps the last
   * picture of what it covers. True when it moved.
   */
  placeAway(area: Rect, viewportHeight = window.innerHeight): boolean {
    const bottom = area.y + area.height - (viewportHeight - BAND);
    const top = bottom > 0 && TOP_BAND - area.y < bottom;
    if (top === this.el.hasAttribute('data-place')) return false;
    if (top) this.el.setAttribute('data-place', 'top');
    else this.el.removeAttribute('data-place');
    return true;
  }

  focus() {
    this.el.querySelector<HTMLButtonElement>('button')?.focus();
  }

  /** While it records: the focus on Stop and save, where S and Return stop. Never a scroll for it. */
  focusStop() {
    this.el.querySelector<HTMLButtonElement>('[data-item="stop"]')?.focus({ preventScroll: true });
  }
}

/** :focus-visible, where the engine knows it (happy-dom in tests may not). */
function focusVisible(el: Element): boolean {
  try {
    return el.matches(':focus-visible');
  } catch {
    return false;
  }
}
