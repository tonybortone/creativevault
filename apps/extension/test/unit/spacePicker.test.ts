// @vitest-environment happy-dom
// Save to with a header for a selection (save-kinds 3.5): what Tab, ← → and Return do.

import type { Space } from '@creativevault/core';
import { SpacePicker, type PickerHeader } from '../../src/content/ui/spacePicker';

const spaces: Space[] = [
  { name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 },
  { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 1 },
];

/** A key the way the browser sends it. Events made in a test are not trusted, and the picker only takes trusted ones. */
function press(target: Element, key: string, shiftKey = false) {
  const e = new KeyboardEvent('keydown', { key, shiftKey, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

function setup(header: Partial<PickerHeader> = {}) {
  const picked: string[] = [];
  const instead: number[] = [];
  const kinds: string[] = [];
  const picker = new SpacePicker((s) => picked.push(s.folder), () => undefined);
  document.body.replaceChildren(picker.el);
  picker.setSpaces(spaces, null);
  const full: PickerHeader = {
    kind: 'prompt',
    label: 'PROMPT · MIDJOURNEY',
    spoken: 'Saving a prompt for Midjourney',
    excerpt: 'a neon fox portrait',
    canSwitch: true,
    results: { thumbs: ['https://x.test/1.png', 'https://x.test/2.png'], checked: true },
    onKind: (k) => {
      kinds.push(k);
      picker.setHeader({ ...full, kind: k });
    },
    onPickInstead: () => instead.push(1),
    ...header,
  };
  picker.setHeader(full);
  picker.focus();
  const input = picker.el.querySelector('input[role="combobox"]') as HTMLInputElement;
  return { picker, input, picked, instead, kinds };
}

const name = (el: Element | null) =>
  !el ? 'none' : el.getAttribute('role') === 'combobox' ? 'search' : el.classList.contains('cv-clear') ? 'clear' : el.classList.contains('cv-segment') ? 'save as' : (el as HTMLInputElement).type === 'checkbox' ? 'results' : el.getAttribute('data-testid') === 'cv-pick-instead' ? 'pick instead' : el.tagName;

describe('Save to with a header', () => {
  it('reads as one group, with the kind, the text and the results', () => {
    const { picker } = setup();
    const head = picker.el.querySelector('[data-testid="cv-picker-head"]')!;
    expect(head.getAttribute('role')).toBe('group');
    expect(head.getAttribute('aria-label')).toBe('Saving a prompt for Midjourney');
    expect(head.textContent).toContain('PROMPT · MIDJOURNEY');
    expect(head.textContent).toContain('Add 2 pictures from the page as results');
    expect(head.textContent).toContain('Pick something else');
    // It sits above the search.
    expect(picker.el.firstElementChild?.nextElementSibling).toBe(head);
  });

  it('shows a result only from a data URL, an empty tile for any other, and fills a tile that arrives later', () => {
    const tiny = 'data:image/png;base64,iVBORw0KGgo=';
    const thumbs: (string | null)[] = [tiny, null, 'https://x.test/3.png'];
    const { picker } = setup({ results: { thumbs, checked: true } });
    const box = picker.el.querySelector<HTMLInputElement>('[data-testid="cv-results"]')!;
    box.focus();
    const tiles = () => [...picker.el.querySelector('.cv-results-thumbs')!.children].map((t) => (t.localName === 'img' ? t.getAttribute('src') : t.className));
    // The page never loads a picture's own address for a thumbnail.
    expect(tiles()).toEqual([tiny, 'cv-thumb-empty', 'cv-thumb-empty']);
    thumbs[1] = tiny;
    picker.refreshThumbs();
    expect(tiles()).toEqual([tiny, tiny, 'cv-thumb-empty']);
    // Redrawing the tiles keeps the focus where it was.
    expect(document.activeElement).toBe(box);
  });

  it('Tab goes search, Clear search, Save as, results, Pick something else, and round; Shift Tab goes back', () => {
    const { input } = setup();
    input.value = 'Ins';
    const order: string[] = [];
    for (let i = 0; i < 6; i++) {
      order.push(name(document.activeElement));
      press(document.activeElement!, 'Tab');
    }
    expect(order).toEqual(['search', 'clear', 'save as', 'results', 'pick instead', 'search']);
    // The last Tab left focus on Clear search.
    press(document.activeElement!, 'Tab', true);
    expect(name(document.activeElement)).toBe('search');
    press(document.activeElement!, 'Tab', true);
    expect(name(document.activeElement)).toBe('pick instead');
  });

  it('skips the rows that are not there', () => {
    setup({ canSwitch: false, results: undefined });
    const order: string[] = [];
    for (let i = 0; i < 3; i++) {
      order.push(name(document.activeElement));
      press(document.activeElement!, 'Tab');
    }
    expect(order).toEqual(['search', 'pick instead', 'search']);
  });

  it('← and → switch Save as; Return on Pick something else starts picking and saves nothing', () => {
    const { picker, picked, instead, kinds } = setup();
    press(document.activeElement!, 'Tab');
    expect(name(document.activeElement)).toBe('save as');
    press(document.activeElement!, 'ArrowRight');
    expect(kinds).toEqual(['code']);
    expect(picker.el.querySelector('.cv-kind-chip')?.getAttribute('data-kind')).toBe('code');
    // Code has no results row: Save as, then Pick something else.
    press(document.activeElement!, 'Tab');
    expect(name(document.activeElement)).toBe('pick instead');
    press(document.activeElement!, 'Enter');
    expect(instead).toEqual([1]);
    expect(picked).toEqual([]);
  });

  it('Return in Save as saves to the space that is lit', () => {
    const { picked } = setup();
    press(document.activeElement!, 'Tab');
    press(document.activeElement!, 'Enter');
    expect(picked).toEqual(['inspiration']);
  });
});
