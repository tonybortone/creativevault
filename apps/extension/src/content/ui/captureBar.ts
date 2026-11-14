// The dark bar at the bottom while picking: what a click saves.

import { h } from '../../ui/dom';
import type { PickMode } from '../../shared/messages';

export type BarItem = PickMode | 'fonts' | 'colours' | 'page';

const ITEMS: { id: BarItem; label: string }[] = [
  { id: 'section', label: 'Section' },
  { id: 'motion', label: 'Motion' },
  { id: 'image', label: 'Image' },
  { id: 'icon', label: 'Icon' },
  { id: 'fonts', label: 'Fonts' },
  { id: 'colours', label: 'Colours' },
  { id: 'page', label: 'Page' },
];

export class CaptureBar {
  readonly el: HTMLDivElement;
  private readonly buttons: HTMLButtonElement[];

  constructor(
    private readonly onChoose: (item: BarItem) => void,
    private readonly onLeave: () => void,
  ) {
    this.buttons = ITEMS.map((item, i) =>
      h(
        'button',
        {
          type: 'button',
          'data-item': item.id,
          'aria-pressed': 'false',
          'aria-keyshortcuts': String(i + 1),
          tabindex: '-1',
          onclick: (e: Event) => {
            if (!e.isTrusted) return;
            this.onChoose(item.id);
            // A mouse click on a pick mode hands the keys back to the page, so
            // ↑ ↓ and Enter pick right away. Enter or Space on the bar keeps
            // focus here. Fonts, Colours and Page open their own focused UI.
            const pickMode = item.id === 'section' || item.id === 'motion' || item.id === 'image' || item.id === 'icon';
            if (pickMode && (e as MouseEvent).detail > 0) this.onLeave();
          },
        },
        item.label,
      ),
    );
    this.el = h('div', { class: 'cv-bar', role: 'toolbar', 'aria-label': 'What to save', 'data-testid': 'cv-bar' }, ...this.buttons);
    this.el.addEventListener('keydown', (e) => this.onKey(e));
  }

  setMode(mode: PickMode) {
    for (const b of this.buttons) {
      const on = b.dataset.item === mode;
      b.setAttribute('aria-pressed', String(on));
      b.tabIndex = on ? 0 : -1;
    }
  }

  focus() {
    (this.buttons.find((b) => b.tabIndex === 0) ?? this.buttons[0])!.focus();
  }

  private onKey(e: KeyboardEvent) {
    if (!e.isTrusted) return;
    const i = this.buttons.indexOf(e.composedPath()[0] as HTMLButtonElement);
    if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
      e.preventDefault();
      e.stopPropagation();
      const next = this.buttons[(i + (e.key === 'ArrowRight' ? 1 : -1) + this.buttons.length) % this.buttons.length]!;
      for (const b of this.buttons) b.tabIndex = b === next ? 0 : -1;
      next.focus();
    } else if (e.key === 'Escape' || (e.key === 'Tab' && e.shiftKey)) {
      e.preventDefault();
      e.stopPropagation();
      this.onLeave();
    }
  }

  /** Number keys 1 to 7 while picking. */
  static itemForKey(key: string): BarItem | null {
    const n = Number(key);
    return Number.isInteger(n) && n >= 1 && n <= ITEMS.length ? ITEMS[n - 1]!.id : null;
  }
}
