// The frame of an Area: a dashed rectangle just outside the area, with four
// corner and four edge handles, and its label above it ("Area · 520 × 150")
// with a small Save button. While Motion records the area, the same frame
// turns red ("Recording this area · 0:03"). The frame sits outside the area,
// so it is never in the picture or the video.

import { h } from '../../ui/dom';
import type { Rect } from '../../shared/messages';

const HANDLES = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w'] as const;
/** The frame's line sits this far outside the area. */
const OUTSIDE = 3;
/** The room above an area (or below it, while recording) that the label needs to sit outside it, as show() places it. */
export const LABEL_ROOM = OUTSIDE + 32 + 4;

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
  show(area: Rect, words: string, options: { save?: boolean; recording?: boolean } = {}) {
    if (!this.box.isConnected) this.passive.append(this.box);
    if (!this.label.isConnected) this.layer.append(this.label);
    const b = this.box.style;
    b.transform = `translate(${area.x - OUTSIDE}px, ${area.y - OUTSIDE}px)`;
    b.width = `${area.width + OUTSIDE * 2}px`;
    b.height = `${area.height + OUTSIDE * 2}px`;
    this.text.textContent = words;
    this.save.hidden = options.save === false;
    for (const el of [this.box, this.label]) el.toggleAttribute('data-recording', Boolean(options.recording));
    // Above the frame; else below it while recording, so the label stays out of the video; else inside its top edge.
    const above = area.y - OUTSIDE - 32;
    const below = area.y + area.height + OUTSIDE + 8;
    const y = above >= 4 ? above : options.recording && below + 28 <= window.innerHeight ? below : area.y + 4;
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
