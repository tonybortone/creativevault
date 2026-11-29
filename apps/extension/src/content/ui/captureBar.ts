// The dark bar at the bottom while picking, which holds every kind of
// capture. On the left, what a click or a drag picks (Section, Area, Motion,
// Image: an image or an icon), a segmented group whose one light pill slides
// to the chosen mode; after a hairline, what it saves at once, quieter (Fonts
// and colours, Whole page, Link); then Done, set apart, so a mouse user can
// always get the page back. Every item has its Phosphor icon and its label;
// keys 1 to 7 choose, and a tip above the bar names the key on hover and
// keyboard focus. When the window is too narrow, the labels go in steps:
// first those of the instant actions, then all of them (icons only, the tip
// still names each one); when even that does not fit, the second group
// folds into More.

import { h, svg } from '../../ui/dom';
import { phosphor, type PhosphorName } from '../../ui/icons';
import type { PickMode } from '../../shared/messages';

export type BarItem = PickMode | 'found' | 'page' | 'link' | 'done';

interface Item {
  id: BarItem;
  label: string;
  icon: PhosphorName;
}

const MODES: Item[] = [
  { id: 'section', label: 'Section', icon: 'layout' },
  { id: 'area', label: 'Area', icon: 'scan' },
  { id: 'motion', label: 'Motion', icon: 'play' },
  { id: 'image', label: 'Image', icon: 'image' },
];
const ACTIONS: Item[] = [
  { id: 'found', label: 'Fonts and colours', icon: 'text-aa' },
  { id: 'page', label: 'Whole page', icon: 'file-text' },
  { id: 'link', label: 'Link', icon: 'link' },
];
const DONE: Item = { id: 'done', label: 'Done', icon: 'check' };
/** The items number keys choose, in order. */
const ITEMS = [...MODES, ...ACTIONS];
const isMode = (id: BarItem) => MODES.some((m) => m.id === id);
/** Room kept free on each side of the bar before it gets smaller. */
const MARGIN = 16;

/**
 * How the bar fits a window: everything; the instant actions as icons
 * (short); icons only (compact); or icons only with the second group in More.
 */
export type BarFit = 'full' | 'short' | 'compact' | 'folded';

/**
 * Where the pill sits for a mode: its place in the segmented group, or null
 * when no pick mode is chosen (the pill hides). Exported for tests.
 */
export function pillIndex(mode: BarItem | null): number | null {
  const shown = mode === 'icon' ? 'image' : mode;
  const i = MODES.findIndex((m) => m.id === shown);
  return i < 0 ? null : i;
}

export class CaptureBar {
  readonly el: HTMLDivElement;
  private readonly modes: HTMLButtonElement[];
  private readonly actions: HTMLButtonElement[];
  private readonly done: HTMLButtonElement;
  private readonly segment: HTMLSpanElement;
  private readonly group: HTMLSpanElement;
  private readonly more: HTMLButtonElement;
  private readonly menu: HTMLDivElement;
  private readonly tip: HTMLDivElement;
  private readonly tipLabel: HTMLSpanElement;
  private readonly tipKey: HTMLElement;
  private folded = false;
  private tipFor: HTMLButtonElement | null = null;

  constructor(
    private readonly onChoose: (item: BarItem) => void,
    private readonly onLeave: () => void,
    /** Esc on the bar: what Esc does on the page. Without it, Esc only leaves the bar. */
    private readonly onEscape?: () => void,
  ) {
    const button = (item: Item, key: string | null) =>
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
            this.hideTip();
            this.onChoose(item.id);
            // A mouse click on a pick mode hands the keys back to the page, so
            // ↑ ↓ and Enter pick right away. Enter or Space on the bar keeps
            // focus here. The commands open their own focused UI.
            if (isMode(item.id) && (e as MouseEvent).detail > 0) this.onLeave();
          },
        },
        svg(phosphor(item.icon, 16), 'cv-icon cv-bar-icon'),
        h('span', { class: 'cv-bar-label' }, item.label),
      ) as HTMLButtonElement;
    this.modes = MODES.map((m) => button(m, String(ITEMS.indexOf(m) + 1)));
    this.actions = ACTIONS.map((a) => button(a, String(ITEMS.indexOf(a) + 1)));
    this.done = button(DONE, 'Escape');
    this.done.classList.add('cv-bar-done');
    // One pill under the mode buttons, which slides to the chosen one by transform.
    const pill = h('span', { class: 'cv-bar-pill', 'aria-hidden': 'true' });
    this.segment = h('span', { class: 'cv-bar-modes', role: 'group', 'aria-label': 'Pick' }, pill, ...this.modes) as HTMLSpanElement;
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
      svg(phosphor('dots-three', 16), 'cv-icon cv-bar-icon'),
      h('span', { class: 'cv-bar-label' }, 'More'),
    ) as HTMLButtonElement;
    this.tipLabel = h('span', {}) as HTMLSpanElement;
    this.tipKey = h('kbd', {});
    this.tip = h('div', { class: 'cv-bar-tip', 'aria-hidden': 'true', hidden: true }, this.tipLabel, this.tipKey) as HTMLDivElement;
    const rule = () => h('span', { class: 'cv-bar-rule', 'aria-hidden': 'true' });
    this.el = h(
      'div',
      { class: 'cv-bar cv-capture-bar', role: 'toolbar', 'aria-label': 'What to save', 'data-testid': 'cv-bar' },
      this.segment,
      rule(),
      this.group,
      h('span', { class: 'cv-bar-more-wrap' }, this.more, this.menu),
      rule(),
      this.done,
      this.tip,
    ) as HTMLDivElement;
    this.el.addEventListener('keydown', (e) => this.onKey(e));
    // The tip shows on hover, and on focus from the keyboard.
    this.el.addEventListener('pointerover', (e) => this.showTip(this.buttonFrom(e)));
    this.el.addEventListener('pointerleave', () => this.hideTip());
    this.el.addEventListener('focusin', (e) => {
      const b = this.buttonFrom(e);
      if (b && matchesFocusVisible(b)) this.showTip(b);
    });
    this.el.addEventListener('focusout', (e) => {
      if (!this.el.contains(e.relatedTarget as Node | null)) this.hideTip();
    });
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
    const i = pillIndex(mode);
    if (i === null) this.segment.removeAttribute('data-pill');
    else {
      this.segment.setAttribute('data-pill', String(i));
      this.segment.style.setProperty('--cv-pill', String(i));
    }
  }

  focus() {
    (this.row.find((b) => b.tabIndex === 0) ?? this.row[0])!.focus();
  }

  /** How the bar fits now. */
  get fitted(): BarFit {
    if (this.folded) return 'folded';
    return this.el.hasAttribute('data-compact') ? 'compact' : this.el.hasAttribute('data-short') ? 'short' : 'full';
  }

  /**
   * Fits the bar to the window: labels and icons when there is room; then
   * the instant actions as icons, keeping the pick modes' words; then icons
   * only; and the second group folded into More when even that is too wide.
   * The bar's width is rounded up to an even number of pixels, so centred
   * it sits on whole pixels and its icons stay sharp. Call once the bar is
   * on the page, and when the window changes size.
   */
  fit(windowWidth = window.innerWidth): BarFit {
    this.unfold();
    this.el.style.removeProperty('width');
    this.el.removeAttribute('data-compact');
    this.el.removeAttribute('data-short');
    const fits = () => this.el.getBoundingClientRect().width + MARGIN * 2 <= windowWidth;
    const fitted = (how: BarFit): BarFit => {
      const w = this.el.getBoundingClientRect().width;
      if (w > 0) this.el.style.width = `${Math.ceil(w / 2) * 2}px`;
      return how;
    };
    if (fits()) return fitted('full');
    this.el.setAttribute('data-short', '');
    if (fits()) return fitted('short');
    this.el.removeAttribute('data-short');
    this.el.setAttribute('data-compact', '');
    if (fits()) return fitted('compact');
    this.folded = true;
    this.el.setAttribute('data-folded', '');
    this.group.hidden = true;
    this.more.hidden = false;
    for (const a of this.actions) a.setAttribute('role', 'menuitem');
    this.menu.append(...this.actions);
    return fitted('folded');
  }

  private unfold() {
    this.closeMenu();
    this.hideTip();
    this.folded = false;
    this.el.removeAttribute('data-folded');
    this.more.hidden = true;
    this.group.hidden = false;
    for (const a of this.actions) a.removeAttribute('role');
    this.group.append(...this.actions);
  }

  private buttonFrom(e: Event): HTMLButtonElement | null {
    const start = e.composedPath()[0] as Element | null;
    const b = start?.closest?.('button');
    return b && this.el.contains(b) ? (b as HTMLButtonElement) : null;
  }

  /** The tip above a button: its name and its key. Never over the open menu. */
  private showTip(b: HTMLButtonElement | null) {
    if (!b || !this.menu.hidden || b.closest('.cv-bar-menu')) return this.hideTip();
    if (b === this.tipFor && !this.tip.hidden) return;
    const key = b.getAttribute('aria-keyshortcuts');
    this.tipLabel.textContent = b.querySelector('.cv-bar-label')?.textContent ?? '';
    this.tipKey.textContent = key === 'Escape' ? 'Esc' : (key ?? '');
    this.tipKey.hidden = !key;
    // Centred over the button. A tip that is showing glides to the next one; a new one appears in place.
    // Any hidden value but false (hidden until found too) means the tip is not showing yet.
    this.tip.toggleAttribute('data-instant', this.tip.hidden !== false);
    this.tip.style.setProperty('--cv-tip-x', `${Math.round(centreOf(b, this.el))}px`);
    this.tip.hidden = false;
    this.tipFor = b;
  }

  private hideTip() {
    this.tip.hidden = true;
    this.tipFor = null;
  }

  private toggleMenu() {
    if (this.menu.hidden) {
      this.hideTip();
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
      this.showTip(next);
    } else if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      this.closeMenu();
      this.hideTip();
      if (this.onEscape) this.onEscape();
      else this.onLeave();
    } else if (e.key === 'Tab' && e.shiftKey) {
      e.preventDefault();
      e.stopPropagation();
      this.closeMenu();
      this.hideTip();
      this.onLeave();
    }
  }

  /** Number keys 1 to 7 while picking. */
  static itemForKey(key: string): BarItem | null {
    const n = Number(key);
    return Number.isInteger(n) && n >= 1 && n <= ITEMS.length ? ITEMS[n - 1]!.id : null;
  }
}

/** The middle of a button, from the bar's left edge, through any positioned group it sits in. */
function centreOf(b: HTMLElement, bar: HTMLElement): number {
  let x = b.offsetLeft + b.offsetWidth / 2;
  for (let p = b.offsetParent as HTMLElement | null; p && p !== bar; p = p.offsetParent as HTMLElement | null) x += p.offsetLeft;
  return x;
}

/** :focus-visible, where the engine knows it (happy-dom in tests may not). */
function matchesFocusVisible(el: Element): boolean {
  try {
    return el.matches(':focus-visible');
  } catch {
    return false;
  }
}
