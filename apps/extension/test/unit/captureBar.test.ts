// @vitest-environment happy-dom
// The bar holds every kind (extension-popup-area-recording 2): its order, its keys, and More on narrow windows.

import { CaptureBar, type BarItem } from '../../src/content/ui/captureBar';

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
});
