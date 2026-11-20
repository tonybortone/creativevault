// @vitest-environment happy-dom
// The bar holds every kind (extension-popup-area-recording 2): its order, its keys, and More on narrow windows.

import { CaptureBar, pillIndex, type BarItem } from '../../src/content/ui/captureBar';
import { OVERLAY_CSS } from '../../src/content/ui/styles';

/** A trusted key, as the browser sends it. */
function press(target: Element, key: string, shiftKey = false) {
  const e = new KeyboardEvent('keydown', { key, shiftKey, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

function setup(width: number) {
  const chosen: BarItem[] = [];
  let left = 0;
  const bar = new CaptureBar((item) => chosen.push(item), () => left++);
  document.body.replaceChildren(bar.el);
  // happy-dom lays nothing out: the bar says how wide it is.
  bar.el.getBoundingClientRect = () => ({ width, height: 40, x: 0, y: 0, top: 0, left: 0, right: width, bottom: 40, toJSON: () => ({}) }) as DOMRect;
  bar.setMode('section');
  return { bar, chosen, left: () => left };
}
const labels = (root: Element, selector: string) => [...root.querySelectorAll<HTMLElement>(selector)].filter((b) => !b.closest('[hidden]') && !b.hidden).map((b) => b.textContent);
const css = OVERLAY_CSS.replace(/\s+/g, ' ');

/** A bar whose width depends on how it fits: full, the instant actions as icons, icons only. */
function sized(full: number, compact: number, short = full) {
  const chosen: BarItem[] = [];
  const bar = new CaptureBar((item) => chosen.push(item), () => undefined);
  document.body.replaceChildren(bar.el);
  bar.el.getBoundingClientRect = () => {
    const width = bar.el.hasAttribute('data-compact') ? compact : bar.el.hasAttribute('data-short') ? short : full;
    return { width, height: 44, x: 0, y: 0, top: 0, left: 0, right: width, bottom: 44, toJSON: () => ({}) } as DOMRect;
  };
  bar.setMode('section');
  return { bar, chosen };
}
const click = (el: Element) => {
  const e = new MouseEvent('click', { bubbles: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  el.dispatchEvent(e);
};

describe('CaptureBar', () => {
  it('holds every kind in order: Section · Area · Motion · Image | Fonts and colours · Whole page · Link | Done', () => {
    const { bar } = setup(700);
    bar.fit(1440);
    expect(labels(bar.el, 'button')).toEqual(['Section', 'Area', 'Motion', 'Image', 'Fonts and colours', 'Whole page', 'Link', 'Done']);
  });

  it('number keys 1 to 7 choose the kinds, Area and Link included', () => {
    expect(['1', '2', '3', '4', '5', '6', '7', '8'].map((k) => CaptureBar.itemForKey(k))).toEqual(['section', 'area', 'motion', 'image', 'found', 'page', 'link', null]);
  });

  it('folds the second group into More when the window is narrower than the bar, and back', () => {
    const { bar, chosen } = setup(700);
    bar.fit(600);
    expect(bar.el.hasAttribute('data-folded')).toBe(true);
    expect(labels(bar.el, ':scope > button, :scope > span > button')).toEqual(['Section', 'Area', 'Motion', 'Image', 'More', 'Done']);
    // More opens a menu with the three; choosing one closes it.
    const more = bar.el.querySelector<HTMLButtonElement>('[data-item="more"]')!;
    const click = (el: Element) => {
      const e = new MouseEvent('click', { bubbles: true });
      Object.defineProperty(e, 'isTrusted', { value: true });
      el.dispatchEvent(e);
    };
    click(more);
    expect(more.getAttribute('aria-expanded')).toBe('true');
    expect(labels(bar.el, '[role="menu"] [role="menuitem"]')).toEqual(['Fonts and colours', 'Whole page', 'Link']);
    click(bar.el.querySelector('[role="menu"] [data-item="link"]')!);
    expect(chosen).toEqual(['link']);
    expect(more.getAttribute('aria-expanded')).toBe('false');
    // A wide window again: the group is back in the row.
    bar.fit(1440);
    expect(bar.el.hasAttribute('data-folded')).toBe(false);
    expect(labels(bar.el, 'button')).toEqual(['Section', 'Area', 'Motion', 'Image', 'Fonts and colours', 'Whole page', 'Link', 'Done']);
  });

  it('arrow keys move through the row, More standing in for the folded group; Esc in More closes it', () => {
    const { bar, left } = setup(700);
    bar.fit(600);
    bar.focus();
    const path: string[] = [];
    for (let i = 0; i < 6; i++) {
      path.push((document.activeElement as HTMLElement).dataset.item!);
      press(document.activeElement!, 'ArrowRight');
    }
    expect(path).toEqual(['section', 'area', 'motion', 'image', 'more', 'done']);
    // Into More: ↓ moves, Esc closes the menu and stays in the bar.
    const more = bar.el.querySelector<HTMLButtonElement>('[data-item="more"]')!;
    more.focus();
    const e = new MouseEvent('click', { bubbles: true });
    Object.defineProperty(e, 'isTrusted', { value: true });
    more.dispatchEvent(e);
    expect((document.activeElement as HTMLElement).dataset.item).toBe('found');
    press(document.activeElement!, 'ArrowDown');
    expect((document.activeElement as HTMLElement).dataset.item).toBe('page');
    press(document.activeElement!, 'Escape');
    expect(more.getAttribute('aria-expanded')).toBe('false');
    expect(document.activeElement).toBe(more);
    expect(left()).toBe(0);
    // Esc on the bar itself ends.
    press(document.activeElement!, 'Escape');
    expect(left()).toBe(1);
  });

  it('Esc on the bar does what Esc does on the page; Shift Tab only gives the keys back', () => {
    const escaped: string[] = [];
    let left = 0;
    const bar = new CaptureBar(() => undefined, () => left++, () => escaped.push('escape'));
    document.body.replaceChildren(bar.el);
    bar.setMode('section');
    bar.focus();
    press(document.activeElement!, 'Escape');
    expect(escaped).toEqual(['escape']);
    expect(left).toBe(0);
    press(document.activeElement!, 'Tab', true);
    expect(left).toBe(1);
    expect(escaped).toEqual(['escape']);
  });

  it('every item has a Phosphor icon beside its label, and the tip names its key', () => {
    const { bar } = setup(700);
    bar.fit(1440);
    for (const b of bar.el.querySelectorAll<HTMLButtonElement>('button')) {
      const icon = b.querySelector('.cv-bar-icon svg');
      expect(icon, b.dataset.item).not.toBeNull();
      expect(icon!.getAttribute('viewBox')).toBe('0 0 256 256');
      expect(icon!.getAttribute('fill')).toBe('currentColor');
      expect(icon!.getAttribute('aria-hidden')).toBe('true');
      expect(b.querySelector('.cv-bar-label')!.textContent).toBe(b.textContent);
    }
    // Hovering a button shows the tip with its name and number; leaving the bar hides it.
    const area = bar.el.querySelector<HTMLButtonElement>('[data-item="area"]')!;
    area.dispatchEvent(new PointerEvent('pointerover', { bubbles: true, composed: true }));
    const tip = bar.el.querySelector<HTMLElement>('.cv-bar-tip')!;
    expect(tip.hidden).toBe(false);
    expect(tip.getAttribute('aria-hidden')).toBe('true');
    expect(tip.textContent).toBe('Area2');
    bar.el.querySelector('[data-item="done"]')!.dispatchEvent(new PointerEvent('pointerover', { bubbles: true, composed: true }));
    expect(tip.textContent).toBe('DoneEsc');
    bar.el.dispatchEvent(new PointerEvent('pointerleave'));
    expect(tip.hidden).toBe(true);
  });

  it('the pill slides to the chosen mode by its place in the group, and hides for no mode', () => {
    expect(['section', 'area', 'motion', 'image', 'icon', 'found', 'done'].map((m) => pillIndex(m as BarItem))).toEqual([0, 1, 2, 3, 3, null, null]);
    const { bar } = setup(700);
    const modes = bar.el.querySelector<HTMLElement>('.cv-bar-modes')!;
    expect(modes.getAttribute('role')).toBe('group');
    expect(modes.querySelector('.cv-bar-pill')!.getAttribute('aria-hidden')).toBe('true');
    expect(modes.style.getPropertyValue('--cv-pill')).toBe('0');
    bar.setMode('motion');
    expect(modes.style.getPropertyValue('--cv-pill')).toBe('2');
    expect(modes.getAttribute('data-pill')).toBe('2');
    expect(bar.el.querySelector('[data-item="motion"]')!.getAttribute('aria-pressed')).toBe('true');
    bar.setMode('icon');
    expect(modes.style.getPropertyValue('--cv-pill')).toBe('3');
    // The pill moves by transform alone: one cell (100 % of its own width) per place, equal cells.
    expect(css).toContain('transform: translateX(calc(var(--cv-pill, 0) * 100%));');
    expect(css).toContain('grid-auto-columns: 1fr;');
    // Whole pixel cells: every mode is at least 96 px, so the equal cells come out 96 px, on the 4 px grid.
    expect(css).toContain('.cv-bar-modes > button { min-width: 96px;');
    // Pressing the chosen mode presses its pill too (scale), and not under reduced motion.
    expect(css).toContain('.cv-bar-modes:has(> button[aria-pressed="true"]:active) > .cv-bar-pill { scale: 0.97; }');
    expect(css.slice(css.indexOf('@media (prefers-reduced-motion: reduce)'))).toContain('.cv-bar-modes:has(> button[aria-pressed="true"]:active) > .cv-bar-pill { scale: none; }');
    expect(css).toMatch(/\.cv-bar-pill \{[^}]*transition: transform var\(--cv-move\) var\(--cv-ease\)/);
  });

  it('a narrow window first shows icons only, and folds into More only when even that does not fit', () => {
    const { bar, chosen } = sized(880, 420);
    expect(bar.fit(1440)).toBe('full');
    expect(bar.el.hasAttribute('data-compact')).toBe(false);
    // Icons only: every item still in the row, labels kept for screen readers and the tip.
    expect(bar.fit(800)).toBe('compact');
    expect(bar.el.hasAttribute('data-compact')).toBe(true);
    expect(bar.el.hasAttribute('data-folded')).toBe(false);
    expect(labels(bar.el, 'button')).toEqual(['Section', 'Area', 'Motion', 'Image', 'Fonts and colours', 'Whole page', 'Link', 'Done']);
    expect(css).toContain('.cv-capture-bar[data-compact] button:not([role="menuitem"]) .cv-bar-label { position: absolute; width: 1px;');
    // Narrower still: More, with the dots icon, and the menu items with their icons and labels.
    expect(bar.fit(400)).toBe('folded');
    expect(bar.fitted).toBe('folded');
    const more = bar.el.querySelector<HTMLButtonElement>('[data-item="more"]')!;
    expect(more.hidden).toBe(false);
    expect(more.querySelector('.cv-bar-icon svg')).not.toBeNull();
    click(more);
    const items = [...bar.el.querySelectorAll<HTMLElement>('[role="menu"] [role="menuitem"]')];
    expect(items.map((i) => i.querySelector('.cv-bar-label')!.textContent)).toEqual(['Fonts and colours', 'Whole page', 'Link']);
    expect(items.every((i) => i.querySelector('.cv-bar-icon svg'))).toBe(true);
    click(items[1]!);
    expect(chosen).toEqual(['page']);
    // Wide again: the labels come back.
    expect(bar.fit(1440)).toBe('full');
    expect(bar.el.hasAttribute('data-compact')).toBe(false);
  });

  it('a window a little too narrow keeps the words of the pick modes and shows the instant actions as icons first', () => {
    const { bar } = sized(869, 338, 700);
    // 869 + 2 × 16 does not fit 900: the instant actions go to icons, the modes keep their labels.
    expect(bar.fit(900)).toBe('short');
    expect(bar.fitted).toBe('short');
    expect(bar.el.hasAttribute('data-short')).toBe(true);
    expect(bar.el.hasAttribute('data-compact')).toBe(false);
    expect(bar.el.hasAttribute('data-folded')).toBe(false);
    expect(css).toContain('.cv-capture-bar[data-short] .cv-bar-group button .cv-bar-label,');
    // Its width is rounded up to even whole pixels, so centred it sits on whole pixels.
    expect(bar.el.style.width).toBe('700px');
    expect(bar.fit(1440)).toBe('full');
    expect(bar.el.style.width).toBe('870px');
    expect(bar.el.hasAttribute('data-short')).toBe(false);
    // Narrower: icons only, then folded.
    expect(bar.fit(600)).toBe('compact');
    expect(bar.el.hasAttribute('data-short')).toBe(false);
    expect(bar.fit(300)).toBe('folded');
  });

  it('every animation of the bar and the cards has a reduced motion fallback', () => {
    const reduced = css.slice(css.indexOf('@media (prefers-reduced-motion: reduce)'));
    for (const selector of ['.cv-bar-menu', '.cv-bar-tip', '.cv-picker[data-stagger] .cv-option', '.cv-meter-fill { transition: none; }', '.cv-bar-pill, .cv-bar-tip { transition: opacity', '.cv-bar button:active']) {
      expect(reduced, selector).toContain(selector);
    }
  });
});

