// The dark bar at the bottom while picking, which holds every kind of
// capture. On the left, what a click or a drag picks (Section, Area, Motion,
// Image: an image or an icon); after a hairline, what it saves at once (Fonts
// and colours, Whole page, Link); then Done, so a mouse user can always get
// the page back. Keys 1 to 7 choose. When the window is too narrow for it all, the second
// group folds into More.

import { h } from '../../ui/dom';
import type { PickMode } from '../../shared/messages';

export type BarItem = PickMode | 'found' | 'page' | 'link' | 'done';

const MODES: { id: BarItem; label: string }[] = [
  { id: 'section', label: 'Section' },
  { id: 'area', label: 'Area' },
  { id: 'motion', label: 'Motion' },
  { id: 'image', label: 'Image' },
];
const ACTIONS: { id: BarItem; label: string }[] = [
  { id: 'found', label: 'Fonts and colours' },
  { id: 'page', label: 'Whole page' },
  { id: 'link', label: 'Link' },
];
/** The items number keys choose, in order. */
const ITEMS = [...MODES, ...ACTIONS];
const isMode = (id: BarItem) => MODES.some((m) => m.id === id);
/** Room kept free on each side of the bar before the second group folds. */
const MARGIN = 16;

export class CaptureBar {
  readonly el: HTMLDivElement;
  private readonly modes: HTMLButtonElement[];
  private readonly actions: HTMLButtonElement[];
  private readonly done: HTMLButtonElement;
  private readonly group: HTMLSpanElement;
  private readonly more: HTMLButtonElement;
  private readonly menu: HTMLDivElement;
  private folded = false;

  constructor(
    private readonly onChoose: (item: BarItem) => void,
    private readonly onLeave: () => void,
    /** Esc on the bar: what Esc does on the page. Without it, Esc only leaves the bar. */
    private readonly onEscape?: () => void,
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
            this.closeMenu();
            this.onChoose(item.id);
            // A mouse click on a pick mode hands the keys back to the page, so
            // ↑ ↓ and Enter pick right away. Enter or Space on the bar keeps
            // focus here. The commands open their own focused UI.
            if (isMode(item.id) && (e as MouseEvent).detail > 0) this.onLeave();
          },
        },
        item.label,
      ) as HTMLButtonElement;
    this.modes = MODES.map((m) => button(m, String(ITEMS.indexOf(m) + 1)));
    this.actions = ACTIONS.map((a) => button(a, String(ITEMS.indexOf(a) + 1)));
    this.done = button({ id: 'done', label: 'Done' }, 'Escape');
    this.done.classList.add('cv-bar-done');
    this.group = h('span', { class: 'cv-bar-group', role: 'group', 'aria-label': 'Save at once' }, ...this.actions) as HTMLSpanElement;
    this.menu = h('div', { class: 'cv-bar-menu', role: 'menu', 'aria-label': 'More', hidden: true }) as HTMLDivElement;
    this.more = h(
      'button',
      {
        type: 'button',
        class: 'cv-bar-more',
        'data-item': 'more',
        'aria-haspopup': 'menu',
        'aria-expanded': 'false',
        tabindex: '-1',
        hidden: true,
        onclick: (e: Event) => e.isTrusted && this.toggleMenu(),
      },
      'More',
    ) as HTMLButtonElement;
    const rule = () => h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' });
    this.el = h(
      'div',
      { class: 'cv-bar', role: 'toolbar', 'aria-label': 'What to save', 'data-testid': 'cv-bar' },
      ...this.modes,
      rule(),
      this.group,
      h('span', { class: 'cv-bar-more-wrap' }, this.more, this.menu),
      rule(),
      this.done,
    ) as HTMLDivElement;
    this.el.addEventListener('keydown', (e) => this.onKey(e));
  }

  /** The buttons in the bar's own row, in order: the folded ones are in More instead. */
  private get row(): HTMLButtonElement[] {
    return [...this.modes, ...(this.folded ? [this.more] : this.actions), this.done];
  }

  setMode(mode: PickMode) {
    // Icon mode (from older popups) shows as Image, which picks icons too.
    const shown = mode === 'icon' ? 'image' : mode;
    for (const b of [...this.modes, ...this.actions, this.done]) {
      const on = b.dataset.item === shown;
      if (b.hasAttribute('aria-pressed')) b.setAttribute('aria-pressed', String(on));
      b.tabIndex = on ? 0 : -1;
    }
  }

  focus() {
    (this.row.find((b) => b.tabIndex === 0) ?? this.row[0])!.focus();
  }

  /**
   * Folds the second group into More when the bar would not fit the window,
   * and unfolds it when it would. Call once the bar is on the page, and when
   * the window changes size.
   */
  fit(windowWidth = window.innerWidth) {
    this.unfold();
    if (this.el.getBoundingClientRect().width + MARGIN * 2 <= windowWidth) return;
    this.folded = true;
    this.el.setAttribute('data-folded', '');
    this.group.hidden = true;
    this.more.hidden = false;
    for (const a of this.actions) a.setAttribute('role', 'menuitem');
    this.menu.append(...this.actions);
  }

  private unfold() {
    this.closeMenu();
    this.folded = false;
    this.el.removeAttribute('data-folded');
    this.more.hidden = true;
    this.group.hidden = false;
    for (const a of this.actions) a.removeAttribute('role');
    this.group.append(...this.actions);
  }

  private toggleMenu() {
    if (this.menu.hidden) {
      this.menu.hidden = false;
      this.more.setAttribute('aria-expanded', 'true');
      this.actions[0]?.focus();
    } else this.closeMenu(true);
  }

  private closeMenu(refocus = false) {
    if (this.menu.hidden) return;
    this.menu.hidden = true;
    this.more.setAttribute('aria-expanded', 'false');
    if (refocus) this.more.focus();
  }

  private onKey(e: KeyboardEvent) {
    if (!e.isTrusted) return;
    const target = e.composedPath()[0] as HTMLButtonElement;
    // Inside More: ↑ ↓ move, Esc closes it and stays in the bar.
    if (!this.menu.hidden && this.actions.includes(target)) {
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        e.stopPropagation();
        const i = this.actions.indexOf(target);
        this.actions[(i + (e.key === 'ArrowDown' ? 1 : -1) + this.actions.length) % this.actions.length]!.focus();
        return;
      }
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        this.closeMenu(true);
        return;
      }
    }
    const row = this.row;
    const i = row.indexOf(target);
    if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
      e.preventDefault();
      e.stopPropagation();
      this.closeMenu();
      const next = row[(Math.max(i, 0) + (e.key === 'ArrowRight' ? 1 : -1) + row.length) % row.length]!;
      for (const b of [...row, ...this.actions]) b.tabIndex = b === next ? 0 : -1;
      next.focus();
    } else if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      this.closeMenu();
      if (this.onEscape) this.onEscape();
      else this.onLeave();
    } else if (e.key === 'Tab' && e.shiftKey) {
      e.preventDefault();
      e.stopPropagation();
      this.closeMenu();
      this.onLeave();
    }
  }

  /** Number keys 1 to 7 while picking. */
  static itemForKey(key: string): BarItem | null {
    const n = Number(key);
    return Number.isInteger(n) && n >= 1 && n <= ITEMS.length ? ITEMS[n - 1]!.id : null;
  }
}
