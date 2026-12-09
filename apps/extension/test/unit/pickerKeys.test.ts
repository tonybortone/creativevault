// @vitest-environment happy-dom
// Keys in Save to and on the receipt: 1 to 9 pick a space and N starts a new
// one while the search is empty (once it has text, every key types), unless a
// word of a space's name starts with that key, which then types so a search
// for it still works; C copies the save for AI and O opens it while the
// receipt shows.

import type { Space } from '@creativevault/core';
import { SpacePicker } from '../../src/content/ui/spacePicker';
import { ProgressCard } from '../../src/content/ui/progress';

const spaces: Space[] = [
  { name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 },
  { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 1 },
  { name: 'Tab bars', folder: 'tab-bars', colour: 'green', count: 2 },
];

/** The order a reviewer found: a name that starts with a number, third. */
const numbered: Space[] = [
  { name: 'Inspo', folder: 'inspo', colour: 'blue', count: 3 },
  { name: 'Clients', folder: 'clients', colour: 'pink', count: 1 },
  { name: '2025 Moodboard', folder: '2025-moodboard', colour: 'green', count: 2 },
];

function key(target: EventTarget, k: string, init: KeyboardEventInit = {}): KeyboardEvent {
  const e = new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, composed: true, ...init });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
  return e;
}

/** Typing as the browser does: the key, then the text in the field. */
function type(input: HTMLInputElement, text: string) {
  for (const ch of text) {
    const e = key(input, ch);
    if (e.defaultPrevented) continue;
    input.value += ch;
    input.dispatchEvent(new Event('input', { bubbles: true }));
  }
}

function setup(create = true, list: Space[] = spaces, preferred: string | null = 'moodboard') {
  const picked: string[] = [];
  const made: string[] = [];
  const cancelled: number[] = [];
  const picker = new SpacePicker((s) => picked.push(s.folder), () => cancelled.push(1), create ? (name) => made.push(name) : undefined);
  document.body.replaceChildren(picker.el);
  picker.setSpaces(list, preferred);
  picker.focus();
  const input = picker.el.querySelector('input[role="combobox"]') as HTMLInputElement;
  return { picker, input, picked, made, cancelled };
}

const rows = (picker: SpacePicker) => [...picker.el.querySelectorAll('[role="option"]')].map((li) => li.textContent?.trim());

describe('Save to', () => {
  it('number keys pick the space in that row, in the order shown', () => {
    const { input, picked } = setup();
    // The space used last comes first.
    expect(key(input, '1').defaultPrevented).toBe(true);
    expect(picked).toEqual(['moodboard']);
    key(input, '3');
    expect(picked).toEqual(['moodboard', 'tab-bars']);
    expect(input.value).toBe('');
  });

  it('a number with no row of its own types, as any key does', () => {
    const { input, picked } = setup();
    expect(key(input, '7').defaultPrevented).toBe(false);
    expect(picked).toEqual([]);
  });

  it('once the search has text, numbers and N type into it', () => {
    const { picker, input, picked, made } = setup();
    type(input, 'bar');
    expect(rows(picker)).toEqual(['Tab bars2']);
    type(input, '1n');
    expect(input.value).toBe('bar1n');
    expect(picked).toEqual([]);
    expect(made).toEqual([]);
  });

  it('N starts a new space: the name typed next makes it, and Return saves there', () => {
    const { picker, input, made, picked } = setup();
    expect(key(input, 'n').defaultPrevented).toBe(true);
    expect(input.value).toBe('');
    expect(input.placeholder).toBe('Name the new space');
    // Only the new space row, waiting for its name.
    expect(rows(picker)).toEqual(['New space…']);
    type(input, 'Refs 1');
    expect(rows(picker)).toEqual(['New space “Refs 1”']);
    key(input, 'Enter');
    expect(made).toEqual(['Refs 1']);
    expect(picked).toEqual([]);
  });

  it('a new space named as one that exists saves to that one', () => {
    const { picker, input, made, picked } = setup();
    key(input, 'n');
    type(input, 'moodboard');
    expect(rows(picker)).toEqual(['Moodboard1']);
    key(input, 'Enter');
    expect(picked).toEqual(['moodboard']);
    expect(made).toEqual([]);
  });

  it('Esc, or Backspace with no name, goes back to the list from a new space, and Esc again goes back', () => {
    const { picker, input, cancelled } = setup();
    key(input, 'n');
    key(input, 'Escape');
    expect(cancelled).toEqual([]);
    expect(input.placeholder).toBe('Save to…');
    expect(rows(picker)).toHaveLength(3);
    key(input, 'n');
    key(input, 'Backspace');
    expect(rows(picker)).toHaveLength(3);
    key(input, 'Escape');
    expect(cancelled).toEqual([1]);
  });

  it('N types when Save to cannot make spaces', () => {
    const { input } = setup(false);
    expect(key(input, 'n').defaultPrevented).toBe(false);
  });

  it('a number a space’s name starts with types, so the search finds that space and nothing is saved', () => {
    const { picker, input, picked } = setup(true, numbered, null);
    expect(key(input, '2').defaultPrevented).toBe(false);
    input.value = '2';
    input.dispatchEvent(new Event('input', { bubbles: true }));
    type(input, '025');
    expect(picked).toEqual([]);
    expect(rows(picker)).toEqual(['2025 Moodboard2']);
    key(input, 'Enter');
    expect(picked).toEqual(['2025-moodboard']);
  });

  it('a word that starts with the number counts too, and the other numbers still pick', () => {
    const { picker, input, picked } = setup(true, [...numbered.slice(0, 2), { name: 'Q4 1999', folder: 'q4', colour: 'green', count: 1 }], null);
    // 1 starts the word 1999: it types. 3 has no word of its own: it picks.
    expect(key(input, '1').defaultPrevented).toBe(false);
    expect(picked).toEqual([]);
    expect([...picker.el.querySelectorAll('[role="option"]')].map((li) => li.getAttribute('aria-keyshortcuts'))).toEqual([null, '2', '3']);
    expect(picker.el.querySelector('.cv-list-footer')!.textContent).toContain('2 to 3 picks');
    key(input, '3');
    expect(picked).toEqual(['q4']);
  });

  it('the line under the list names only the numbers that pick', () => {
    const { picker } = setup(true, numbered, null);
    expect([...picker.el.querySelectorAll('[role="option"]')].map((li) => li.getAttribute('aria-keyshortcuts'))).toEqual(['1', null, '3']);
    expect(picker.el.querySelector('.cv-list-footer')!.textContent).toContain('1, 3 picks');
  });

  it('N types when a word of a space’s name starts with N, so a search for it still works', () => {
    const { picker, input, made } = setup(true, [...spaces, { name: 'Nav bars', folder: 'nav-bars', colour: 'green', count: 2 }]);
    expect(key(input, 'n').defaultPrevented).toBe(false);
    input.value = 'n';
    input.dispatchEvent(new Event('input', { bubbles: true }));
    type(input, 'av');
    expect(input.placeholder).toBe('Save to…');
    expect(rows(picker)).toEqual(['Nav bars2']);
    expect(made).toEqual([]);
    expect(picker.el.querySelector('.cv-list-footer')!.textContent).not.toContain('N new space');
  });

  it('a number typed in a field of the page, which took the focus back, types into the search and saves nothing', () => {
    const { picker, picked, made } = setup();
    const field = document.createElement('input');
    document.body.append(field);
    field.focus();
    for (const k of ['2', 'n']) {
      const e = new KeyboardEvent('keydown', { key: k, bubbles: true, composed: true });
      Object.defineProperty(e, 'isTrusted', { value: true });
      field.dispatchEvent(e);
      expect(picker.takeKey(e)).toBe(true);
    }
    expect(picked).toEqual([]);
    expect(made).toEqual([]);
    expect((picker.el.querySelector('input[role="combobox"]') as HTMLInputElement).value).toBe('2n');
  });

  it('the same keys when the page holds the focus', () => {
    const { picker, picked, made } = setup();
    // A site dialog took the focus: a part of the page, not a field.
    const dialog = document.createElement('div');
    dialog.tabIndex = -1;
    document.body.append(dialog);
    dialog.focus();
    const outside = new KeyboardEvent('keydown', { key: '2' });
    Object.defineProperty(outside, 'isTrusted', { value: true });
    expect(picker.takeKey(outside)).toBe(true);
    expect(picked).toEqual(['inspiration']);
    // The trap takes the focus back again.
    dialog.focus();
    const n = new KeyboardEvent('keydown', { key: 'n' });
    Object.defineProperty(n, 'isTrusted', { value: true });
    picker.takeKey(n);
    expect(rows(picker)).toEqual(['New space…']);
    expect(made).toEqual([]);
  });

  it('says the keys: each of the first nine rows has its number, and the line under the list names them', () => {
    const { picker, input } = setup();
    expect([...picker.el.querySelectorAll('[role="option"]')].map((li) => li.getAttribute('aria-keyshortcuts'))).toEqual(['1', '2', '3']);
    const footer = picker.el.querySelector('.cv-list-footer')!.textContent ?? '';
    expect(footer).toContain('1 to 3 picks');
    expect(footer).toContain('N new space');
    type(input, 'Mo');
    expect(picker.el.querySelector('.cv-list-footer')!.textContent).not.toContain('picks');
  });

  it('draws the keys as key caps, and Esc in the search as a hint the screen reader skips', () => {
    const { picker } = setup();
    const caps = (sel: string) => [...picker.el.querySelectorAll(`${sel} kbd`)].map((k) => k.textContent);
    expect(caps('.cv-list-footer')).toEqual(['↵', '1', '3', 'N']);
    expect(picker.el.querySelector('.cv-list-footer')!.textContent).toBe('↵ Save to Moodboard1 to 3 picks · N new space');
    const esc = picker.el.querySelector('.cv-search .cv-esc')!;
    expect(esc.textContent).toBe('esc');
    expect(esc.getAttribute('aria-hidden')).toBe('true');
  });

  it('marks each space with its colour, and a colour the tokens do not have as neutral', () => {
    const { picker } = setup(true, [...spaces, { name: 'Odd', folder: 'odd', colour: 'chartreuse', count: 0 }], null);
    const dots = [...picker.el.querySelectorAll('[role="option"] .cv-space-dot')];
    expect(dots.map((d) => d.getAttribute('data-colour'))).toEqual(['blue', 'pink', 'green', 'neutral']);
    expect(dots.every((d) => d.getAttribute('aria-hidden') === 'true')).toBe(true);
  });

  it('holds the top of the panel once a key filters, so the search stays put, and lets go for a new header', () => {
    const { picker, input } = setup();
    // happy-dom has no layout: the panel's top stands 120 px down a layer 800 px tall.
    Object.defineProperty(picker.el, 'offsetParent', { get: () => ({ clientHeight: 800 }) });
    Object.defineProperty(picker.el, 'offsetTop', { get: () => 120 });
    expect(picker.el.style.top).toBe('');
    type(input, 'Mo');
    expect(picker.el.style.top).toBe('calc(100% - 680px)');
    expect(picker.el.style.bottom).toBe('auto');
    picker.setHeader({ kind: 'code', label: 'CODE', spoken: 'Saving code', excerpt: 'let a = 1', canSwitch: false });
    expect(picker.el.style.top).toBe('');
    expect(picker.el.style.bottom).toBe('');
  });
});

describe('the receipt', () => {
  function reducedMotion(on: boolean) {
    window.matchMedia = ((q: string) => ({ matches: on && q.includes('reduce'), media: q, addEventListener() {}, removeEventListener() {} })) as unknown as typeof window.matchMedia;
  }
  afterEach(() => reducedMotion(false));

  async function saved() {
    reducedMotion(true);
    const copied: number[] = [];
    const opened: number[] = [];
    const card = new ProgressCard([{ id: 'part', kind: 'section', label: 'Hero' }], () => undefined);
    document.body.replaceChildren();
    card.mountAfter(document.body, 0);
    expect(card.takeKey('c')).toBe(false);
    await card.saved({
      space: 'Inspiration',
      parts: ['Code'],
      swatches: [],
      copy: async () => (copied.push(1), true),
      open: async () => (opened.push(1), true),
    });
    return { card, copied, opened };
  }

  it('C copies for AI and O opens the save, as their buttons do', async () => {
    const { card, copied, opened } = await saved();
    expect(card.takeKey('c')).toBe(true);
    await vi.waitFor(() => expect(copied).toEqual([1]));
    await vi.waitFor(() => expect(card.el.querySelector('[data-testid="cv-copy-ai"]')!.textContent).toBe('Copied'));
    expect(card.takeKey('O')).toBe(true);
    await vi.waitFor(() => expect(opened).toEqual([1]));
    expect(card.takeKey('u')).toBe(false);
  });

  it('knows when the pointer or the focus is on it: once the flow ended, its keys work only then', async () => {
    const { card } = await saved();
    expect(card.engaged).toBe(false);
    card.el.dispatchEvent(new PointerEvent('pointerenter'));
    expect(card.engaged).toBe(true);
    card.el.dispatchEvent(new PointerEvent('pointerleave'));
    expect(card.engaged).toBe(false);
    card.el.querySelector<HTMLButtonElement>('[data-testid="cv-open"]')!.focus();
    expect(card.engaged).toBe(true);
  });

  it('names its keys on its buttons', async () => {
    const { card } = await saved();
    const copy = card.el.querySelector('[data-testid="cv-copy-ai"]')!;
    const open = card.el.querySelector('[data-testid="cv-open"]')!;
    expect(copy.getAttribute('aria-keyshortcuts')).toBe('C');
    expect(open.getAttribute('aria-keyshortcuts')).toBe('O');
    expect(copy.getAttribute('title')).toContain('C');
    expect(open.getAttribute('title')).toContain('O');
  });
});
