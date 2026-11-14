// The dark bar at the bottom while picking. On the left, what a click
// picks (Section, Motion, Image: an image or an icon); after a hairline, two
// things it saves at once (Fonts and colours, Whole page); then Done, so a
// mouse user can always get the page back. Keys 1 to 5 choose.

import { h } from '../../ui/dom';
import type { PickMode } from '../../shared/messages';

export type BarItem = PickMode | 'found' | 'page' | 'done';

const MODES: { id: BarItem; label: string }[] = [
  { id: 'section', label: 'Section' },
  { id: 'motion', label: 'Motion' },
  { id: 'image', label: 'Image' },
];
const ACTIONS: { id: BarItem; label: string }[] = [
  { id: 'found', label: 'Fonts and colours' },
  { id: 'page', label: 'Whole page' },
];
/** The items keys 1 to 5 choose, in order. */
const ITEMS = [...MODES, ...ACTIONS];
const isMode = (id: BarItem) => MODES.some((m) => m.id === id);

export class CaptureBar {
  readonly el: HTMLDivElement;
  private readonly buttons: HTMLButtonElement[];

  constructor(
    private readonly onChoose: (item: BarItem) => void,
    private readonly onLeave: () => void,
  ) {
    const button = (item: { id: BarItem; label: string }, key: string | null) =>
      h(
        'button',
        {
          type: 'button',
          'data-item': item.id,
          // Only pick modes have a pressed state; the others are commands.
          'aria-pressed': isMode(item.id) ? 'false' : null,
          'aria-keyshortcuts': key,
          tabindex: '-1',
          onclick: (e: Event) => {
            if (!e.isTrusted) return;
            this.onChoose(item.id);
            // A mouse click on a pick mode hands the keys back to the page, so
            // ↑ ↓ and Enter pick right away. Enter or Space on the bar keeps
            // focus here. The commands open their own focused UI.
            if (isMode(item.id) && (e as MouseEvent).detail > 0) this.onLeave();
          },
        },
        item.label,
      );
    const modes = MODES.map((m) => button(m, String(ITEMS.indexOf(m) + 1)));
    const actions = ACTIONS.map((a) => button(a, String(ITEMS.indexOf(a) + 1)));
    const done = button({ id: 'done', label: 'Done' }, 'Escape');
    done.classList.add('cv-bar-done');
    this.buttons = [...modes, ...actions, done];
    const rule = () => h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' });
    this.el = h('div', { class: 'cv-bar', role: 'toolbar', 'aria-label': 'What to save', 'data-testid': 'cv-bar' }, ...modes, rule(), ...actions, rule(), done);
    this.el.addEventListener('keydown', (e) => this.onKey(e));
  }

  setMode(mode: PickMode) {
    // Icon mode (from older popups) shows as Image, which picks icons too.
    const shown = mode === 'icon' ? 'image' : mode;
    for (const b of this.buttons) {
      const on = b.dataset.item === shown;
      if (b.hasAttribute('aria-pressed')) b.setAttribute('aria-pressed', String(on));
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

  /** Number keys 1 to 5 while picking. */
  static itemForKey(key: string): BarItem | null {
    const n = Number(key);
    return Number.isInteger(n) && n >= 1 && n <= ITEMS.length ? ITEMS[n - 1]!.id : null;
  }
}
