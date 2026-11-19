// The bar in Motion once a part or an area is chosen: Record, Save timing
// (a part's timing alone, as before) and Cancel. While it records: a red dot
// with the time, Stop and save, and Cancel. It sits at the bottom of the
// window, or at the top when the area is down there, so it is never in the
// video.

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

export class MotionBar {
  readonly el: HTMLDivElement;
  private readonly time: HTMLSpanElement;

  constructor(private readonly actions: MotionBarActions) {
    this.el = h('div', { class: 'cv-bar cv-motion-bar', role: 'toolbar', 'aria-label': 'Motion', 'data-testid': 'cv-motion-bar' }) as HTMLDivElement;
    this.time = h('span', { class: 'cv-rec-time', role: 'timer', 'aria-live': 'off' }) as HTMLSpanElement;
    this.el.addEventListener('keydown', (e) => {
      if (!e.isTrusted || (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight')) return;
      const buttons = [...this.el.querySelectorAll('button')];
      const i = buttons.indexOf(e.composedPath()[0] as HTMLButtonElement);
      e.preventDefault();
      e.stopPropagation();
      buttons[(i + (e.key === 'ArrowRight' ? 1 : -1) + buttons.length) % buttons.length]?.focus();
    });
  }

  private button(item: string, label: string, onclick: () => void, primary = false) {
    return h('button', { type: 'button', 'data-item': item, 'aria-pressed': primary ? 'true' : null, onclick: (e: Event) => e.isTrusted && onclick() }, label);
  }

  /** A part or an area is chosen: Record, Save timing for a part, Cancel. */
  choose(part: boolean) {
    this.el.removeAttribute('data-recording');
    this.el.replaceChildren(
      this.button('record', 'Record', this.actions.record, true),
      ...(part ? [this.button('save-timing', 'Save timing', this.actions.saveTiming)] : []),
      h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' }),
      this.button('cancel', 'Cancel', this.actions.cancel),
    );
  }

  /** Recording: the red dot and the time, Stop and save, Cancel. */
  recording() {
    this.el.setAttribute('data-recording', '');
    this.time.textContent = '0:00';
    this.el.replaceChildren(
      h('span', { class: 'cv-rec' }, h('i', { class: 'cv-rec-dot', 'aria-hidden': 'true' }), this.time),
      h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' }),
      this.button('stop', 'Stop and save', this.actions.stop, true),
      this.button('cancel', 'Cancel', this.actions.cancel),
    );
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
}
