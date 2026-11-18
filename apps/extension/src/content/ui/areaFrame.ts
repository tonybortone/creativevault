// The frame of an Area: a dashed rectangle just outside the area, with four
// corner and four edge handles, and its label above it ("Area · 520 × 150")
// with a small Save button. The frame sits outside the area, and all of it
// is hidden while the area is captured, so it is never in the picture.

import { h } from '../../ui/dom';
import type { Rect } from '../../shared/messages';

const HANDLES = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w'] as const;
/** The frame's line sits this far outside the area. */
const OUTSIDE = 3;

export class AreaFrame {
  readonly box: HTMLDivElement;
  readonly label: HTMLDivElement;
  private readonly text: HTMLSpanElement;
  private readonly save: HTMLButtonElement;

  constructor(
    private readonly passive: HTMLElement,
    private readonly layer: HTMLElement,
    onSave: () => void,
  ) {
    this.box = h('div', { class: 'cv-area', 'data-testid': 'cv-area' }, ...HANDLES.map((at) => h('i', { class: 'cv-area-handle', 'data-at': at }))) as HTMLDivElement;
    this.text = h('span', {}) as HTMLSpanElement;
    this.save = h('button', { type: 'button', class: 'cv-area-save', 'data-testid': 'cv-area-save', onclick: (e: Event) => e.isTrusted && onSave() }, 'Save') as HTMLButtonElement;
    this.label = h('div', { class: 'cv-area-label', 'data-testid': 'cv-area-label' }, this.text, this.save) as HTMLDivElement;
  }

  /**
   * Places the frame around `area` (window coordinates). The label goes above
   * it, or inside its top when there is no room above. `save` false hides the
   * Save button (while drawing).
   */
  show(area: Rect, words: string, options: { save?: boolean } = {}) {
    if (!this.box.isConnected) this.passive.append(this.box);
    if (!this.label.isConnected) this.layer.append(this.label);
    const b = this.box.style;
    b.transform = `translate(${area.x - OUTSIDE}px, ${area.y - OUTSIDE}px)`;
    b.width = `${area.width + OUTSIDE * 2}px`;
    b.height = `${area.height + OUTSIDE * 2}px`;
    this.text.textContent = words;
    this.save.hidden = options.save === false;
    // Above the frame, or inside its top edge near the window's top.
    const above = area.y - OUTSIDE - 32;
    const y = above >= 4 ? above : area.y + 4;
    this.label.style.transform = `translate(${Math.max(4, area.x - OUTSIDE)}px, ${y}px)`;
  }

  hide() {
    this.box.remove();
    this.label.remove();
  }

  get shown(): boolean {
    return this.box.isConnected;
  }
}
