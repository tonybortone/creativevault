// Blue box around the element under the cursor, its label ("Section ·
// 300 × 220") and the key hint next to it.

import { h } from '../../ui/dom';

const OUTSET = 6;
const LABEL_GAP = 30;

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

  constructor(private readonly parent: HTMLElement) {}

  show(target: Element, text: string, options: { hint?: boolean } = {}) {
    this.target = target;
    this.label.textContent = text;
    this.box.removeAttribute('data-state');
    this.label.removeAttribute('data-state');
    if (!this.box.isConnected) this.parent.append(this.box, this.label);
    if (options.hint !== false) {
      if (!this.hint.isConnected) this.parent.append(this.hint);
    } else this.hint.remove();
    this.place();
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
    this.target = null;
    this.box.remove();
    this.label.remove();
    this.hint.remove();
  }

  /** Keeps the box on the element while the page scrolls or animates. */
  private follow() {
    cancelAnimationFrame(this.frame);
    const tick = () => {
      if (!this.target) return;
      this.place();
      this.frame = requestAnimationFrame(tick);
    };
    this.frame = requestAnimationFrame(tick);
  }

  rect(): DOMRect | null {
    return this.target?.getBoundingClientRect() ?? null;
  }

  private place() {
    if (!this.target) return;
    const r = this.target.getBoundingClientRect();
    const radius = parseFloat(getComputedStyle(this.target).borderTopLeftRadius) || 0;
    Object.assign(this.box.style, {
      left: `${r.left - OUTSET}px`,
      top: `${r.top - OUTSET}px`,
      width: `${r.width + OUTSET * 2}px`,
      height: `${r.height + OUTSET * 2}px`,
      borderRadius: `${Math.min(radius + OUTSET, 28)}px`,
    });
    // Label above the box, or inside it when there is no room above.
    const above = r.top - OUTSET - LABEL_GAP >= 4;
    const top = above ? r.top - OUTSET - LABEL_GAP : r.top - OUTSET + 8;
    const left = Math.max(4, Math.min(r.left - OUTSET + (above ? 0 : 8), window.innerWidth - 160));
    Object.assign(this.label.style, { left: `${left}px`, top: `${top}px` });
    if (this.hint.isConnected) {
      const labelWidth = this.label.offsetWidth || 140;
      const hintLeft = left + labelWidth + 8;
      const fits = hintLeft + (this.hint.offsetWidth || 334) < window.innerWidth - 4;
      Object.assign(this.hint.style, {
        left: `${fits ? hintLeft : left}px`,
        top: `${fits ? top - 5.5 : top + 32}px`,
      });
    }
  }
}
