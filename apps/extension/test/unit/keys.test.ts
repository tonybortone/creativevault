// @vitest-environment happy-dom
// The keys on the page: Esc stops a recording and saves it, and S and Return
// do too on our bar (the page's own keys are the page's while it records); R
// records and T saves timing in Motion; the arrows move and resize an Area;
// ? shows every shortcut. None of them fires while the person types in a
// field of the page.

import { Controller } from '../../src/content/controller';
import { inField, isField, SHORTCUTS } from '../../src/content/keys';

type Message = { type: string; [key: string]: unknown };
const sent: Message[] = [];
let controller: Controller | null = null;

const SPACES = [
  { name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 },
  { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 1 },
];

/** The page's one part, under the pointer wherever it is. */
let part: HTMLDivElement;

beforeEach(() => {
  sent.length = 0;
  Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'visible' });
  vi.stubGlobal('chrome', {
    runtime: {
      id: 'test',
      sendMessage: (message: Message) => {
        sent.push(message);
        if (message.type === 'host:ping') return Promise.resolve({ ok: true, freeSavesLeft: 10 });
        if (message.type === 'host:spaces') return Promise.resolve({ ok: true, spaces: SPACES });
        if (message.type === 'rec:start') return Promise.resolve({ ok: true, type: 'video/mp4', maxMs: 30_000 });
        if (message.type === 'rec:stop') return Promise.resolve({ ok: true, data: 'data:video/mp4;base64,AAAA', type: 'video/mp4', bytes: 3, ms: 1200 });
        if (message.type.startsWith('shot:')) return new Promise(() => undefined);
        return Promise.resolve({ ok: true });
      },
    },
    storage: { local: { get: () => Promise.resolve({ pickSessions: 99 }), set: () => Promise.resolve() } },
  });
  vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 16) as unknown as number);
  vi.stubGlobal('cancelAnimationFrame', (id: number) => clearTimeout(id));
  document.body.replaceChildren();
  part = document.createElement('div');
  part.id = 'part';
  part.textContent = 'A card that moves';
  document.body.append(part);
  document.elementsFromPoint = () => [part, document.body];
  window.scrollTo(0, 0);
});

afterEach(() => {
  controller?.stop();
  controller = null;
  document.querySelector('[data-creativevault]')?.remove();
  vi.unstubAllGlobals();
});

const root = () => document.querySelector('[data-creativevault]')!.shadowRoot!;
const shield = () => root().querySelector('.cv-shield')!;
const bar = () => root().querySelector('[data-testid="cv-bar"]')!;
const motionBar = () => root().querySelector('[data-testid="cv-motion-bar"]');
const picker = () => root().querySelector('[data-testid="cv-space-picker"]');
const sheet = () => root().querySelector('[data-testid="cv-keys"]');
const label = () => root().querySelector('[data-testid="cv-area-label"]')?.textContent ?? '';
const frame = () => root().querySelector<HTMLElement>('[data-testid="cv-area"]')!.style;
const types = () => sent.map((m) => m.type);
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

function pointer(target: EventTarget, type: string, x: number, y: number, buttons: number) {
  const e = new PointerEvent(type, { clientX: x, clientY: y, button: 0, buttons, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

function click(target: Element) {
  const e = new MouseEvent('click', { bubbles: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

/** A key as the browser sends it, at the element that has focus, or the page. */
function press(key: string, options: KeyboardEventInit = {}, target: EventTarget = document.activeElement ?? document.body): KeyboardEvent {
  const e = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true, composed: true, ...options });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
  return e;
}

/** A text field of the page, with the focus in it. */
function pageField(): HTMLInputElement {
  const input = document.createElement('input');
  document.body.append(input);
  input.focus();
  return input;
}

async function start(mode: 'motion' | 'area' | 'section') {
  controller = new Controller();
  controller.startPicking(mode);
  (root() as ShadowRoot & { elementFromPoint(): Element | null }).elementFromPoint = () => null;
  await Promise.resolve();
  (document.activeElement as HTMLElement | null)?.blur?.();
}

/** Motion, an area drawn from (120, 160) to (420, 360). */
async function chooseArea() {
  await start('motion');
  pointer(shield(), 'pointerdown', 120, 160, 1);
  pointer(shield(), 'pointermove', 420, 360, 1);
  pointer(bar(), 'pointerup', 420, 360, 0);
  await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="record"]')).not.toBeNull());
}

/** Motion, the page's part chosen with Return. */
async function choosePart() {
  await start('motion');
  press('Enter');
  await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="save-timing"]')).not.toBeNull());
}

async function recording() {
  await chooseArea();
  click(motionBar()!.querySelector('[data-item="record"]')!);
  await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull());
  await wait(50);
}

describe('a field', () => {
  it('is where keys type: text fields, text areas, selects and editable text, not buttons or boxes', () => {
    const make = (html: string) => {
      document.body.insertAdjacentHTML('beforeend', html);
      return document.body.lastElementChild!;
    };
    expect(isField(make('<input>'))).toBe(true);
    expect(isField(make('<input type="search">'))).toBe(true);
    expect(isField(make('<textarea></textarea>'))).toBe(true);
    expect(isField(make('<select></select>'))).toBe(true);
    expect(isField(make('<div contenteditable="true"><b id="in-edit">x</b></div>').querySelector('#in-edit'))).toBe(true);
    expect(isField(make('<div role="textbox"></div>'))).toBe(true);
    expect(isField(make('<input type="checkbox">'))).toBe(false);
    expect(isField(make('<button>Go</button>'))).toBe(false);
    expect(isField(make('<div contenteditable="false"></div>'))).toBe(false);
    expect(isField(part)).toBe(false);
  });

  it('counts with the focus in it, also inside a shadow root', () => {
    const host = document.createElement('div');
    document.body.append(host);
    const shadow = host.attachShadow({ mode: 'open' });
    const input = document.createElement('input');
    shadow.append(input);
    input.focus();
    const e = new KeyboardEvent('keydown', { key: 'r' });
    // Sent at the window: the focus says where it is.
    expect(inField(e)).toBe(true);
    input.blur();
    expect(inField(new KeyboardEvent('keydown', { key: 'r' }))).toBe(false);
  });
});

describe('while Motion records', () => {
  it('Esc stops the recording and saves it, as Stop and save does', async () => {
    await recording();
    const e = press('Escape');
    expect(e.defaultPrevented).toBe(true);
    await vi.waitFor(() => expect(types()).toContain('rec:stop'));
    expect(types()).not.toContain('rec:cancel');
    // Then Save to, as after Stop and save.
    await vi.waitFor(() => expect(picker()).not.toBeNull());
  });

  it('Esc pressed on the page itself stops and saves too', async () => {
    await recording();
    (root().activeElement as HTMLElement | null)?.blur();
    expect(press('Escape', {}, document.body).defaultPrevented).toBe(true);
    await vi.waitFor(() => expect(types()).toContain('rec:stop'));
  });

  it('Record leaves the focus on Stop and save, where S stops and saves', async () => {
    await recording();
    const stop = motionBar()!.querySelector('[data-item="stop"]')!;
    expect(root().activeElement).toBe(stop);
    press('s', {}, stop);
    await vi.waitFor(() => expect(types()).toContain('rec:stop'));
    expect(types()).not.toContain('rec:cancel');
  });

  it('Return on Stop and save stops and saves', async () => {
    await recording();
    press('Enter', {}, motionBar()!.querySelector('[data-item="stop"]')!);
    await vi.waitFor(() => expect(types()).toContain('rec:stop'));
    expect(types()).not.toContain('rec:cancel');
  });

  it('S and Return are the page’s once it has the focus: its buttons, links, games', async () => {
    await recording();
    const button = document.createElement('button');
    button.textContent = 'Open menu';
    document.body.append(button);
    button.focus();
    expect(press('Enter', {}, button).defaultPrevented).toBe(false);
    expect(press('s', {}, button).defaultPrevented).toBe(false);
    button.blur();
    // The page itself, as after a click on a canvas game.
    expect(press('s', {}, document.body).defaultPrevented).toBe(false);
    expect(press('Enter', {}, document.body).defaultPrevented).toBe(false);
    await wait(50);
    expect(types()).not.toContain('rec:stop');
    expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull();
  });

  it('Record started from a part of the page with the focus leaves the focus there', async () => {
    await chooseArea();
    const button = document.createElement('button');
    document.body.append(button);
    button.focus();
    press('r', {}, button);
    await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull());
    await wait(50);
    expect(document.activeElement).toBe(button);
  });

  it('none of them while the person types in a field of the page, which is theirs while it records', async () => {
    await recording();
    const input = pageField();
    for (const key of ['s', 'S', 'Enter', 'Escape']) expect(press(key, {}, input).defaultPrevented).toBe(false);
    await wait(50);
    expect(types()).not.toContain('rec:stop');
    expect(types()).not.toContain('rec:cancel');
    expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull();
  });

  it('S with ⌘ held is the page’s, not ours', async () => {
    await recording();
    expect(press('s', { metaKey: true }).defaultPrevented).toBe(false);
    await wait(30);
    expect(types()).not.toContain('rec:stop');
  });

  it('Cancel stays on its button: it keeps nothing', async () => {
    await recording();
    click(motionBar()!.querySelector('[data-item="cancel"]')!);
    await vi.waitFor(() => expect(types()).toContain('rec:cancel'));
    expect(types()).not.toContain('rec:stop');
  });

  it('the bar’s tips name the keys: S, Return and Esc on Stop and save', async () => {
    await recording();
    const stop = motionBar()!.querySelector('[data-item="stop"]')!;
    expect(stop.getAttribute('aria-keyshortcuts')).toBe('S Enter Escape');
    pointer(stop, 'pointerover', 0, 0, 0);
    const tip = motionBar()!.querySelector<HTMLElement>('.cv-bar-tip')!;
    expect(tip.hidden).toBe(false);
    expect([...tip.querySelectorAll('kbd')].filter((k) => !k.hidden).map((k) => k.textContent)).toEqual(['S', '↵', 'Esc']);
  });
});

describe('with a Motion target chosen', () => {
  it('R records', async () => {
    await chooseArea();
    press('r');
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
  });

  it('T saves the part’s timing, without recording', async () => {
    await choosePart();
    press('t');
    await vi.waitFor(() => expect(picker()).not.toBeNull());
    expect(types()).not.toContain('rec:start');
  });

  it('T does nothing for an area drawn, which has no timing of its own', async () => {
    await chooseArea();
    press('t');
    await wait(30);
    expect(picker()).toBeNull();
    expect(motionBar()?.querySelector('[data-item="record"]')).not.toBeNull();
  });

  it('neither while the focus is in a field of the page', async () => {
    await choosePart();
    const input = pageField();
    press('r', {}, input);
    press('t', {}, input);
    await wait(30);
    expect(types()).not.toContain('rec:start');
    expect(picker()).toBeNull();
  });

  it('the tips name R and Return on Record, T on Save timing, Esc on Cancel', async () => {
    await choosePart();
    const key = (item: string) => motionBar()!.querySelector(`[data-item="${item}"]`)!.getAttribute('aria-keyshortcuts');
    expect(key('record')).toBe('R Enter');
    expect(key('save-timing')).toBe('T');
    expect(key('cancel')).toBe('Escape');
  });
});

/**
 * A key pressed on one of our buttons, as a listener on the window sees it in
 * the release build: the root is closed there, so the event's path stops at
 * our host and never shows the button.
 */
function pressClosed(key: string, target: Element): KeyboardEvent {
  const host = document.querySelector('[data-creativevault]')!;
  const e = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  Object.defineProperty(e, 'composedPath', { value: () => [host, document.body, document.documentElement, document, window] });
  target.dispatchEvent(e);
  return e;
}

describe('the Motion bar keys with a closed root, as in the release build', () => {
  it('R on Record records', async () => {
    await chooseArea();
    const record = motionBar()!.querySelector<HTMLElement>('[data-item="record"]')!;
    record.focus();
    pressClosed('r', record);
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
  });

  it('T on Record saves the part’s timing', async () => {
    await choosePart();
    const record = motionBar()!.querySelector<HTMLElement>('[data-item="record"]')!;
    record.focus();
    pressClosed('t', record);
    await vi.waitFor(() => expect(picker()).not.toBeNull());
    expect(types()).not.toContain('rec:start');
  });

  it('S on Stop and save stops and saves', async () => {
    await recording();
    const stop = motionBar()!.querySelector<HTMLElement>('[data-item="stop"]')!;
    expect(root().activeElement).toBe(stop);
    pressClosed('s', stop);
    await vi.waitFor(() => expect(types()).toContain('rec:stop'));
    expect(types()).not.toContain('rec:cancel');
  });
});

describe('in Area, with an area drawn', () => {
  async function drawn() {
    await start('area');
    pointer(shield(), 'pointerdown', 100, 150, 1);
    pointer(shield(), 'pointermove', 620, 300, 1);
    pointer(shield(), 'pointerup', 620, 300, 0);
    expect(label()).toContain('Area · 520 × 150 · Return to save');
  }
  const at = () => frame().transform;

  it('the arrows move it 1 px, and 10 px with Shift', async () => {
    await drawn();
    const before = at();
    expect(press('ArrowRight').defaultPrevented).toBe(true);
    press('ArrowDown');
    // The frame sits 6 px outside the area.
    expect(at()).toBe('translate(95px, 145px)');
    expect(before).toBe('translate(94px, 144px)');
    press('ArrowLeft', { shiftKey: true });
    press('ArrowUp', { shiftKey: true });
    expect(at()).toBe('translate(85px, 135px)');
    expect(label()).toContain('Area · 520 × 150');
  });

  it('Option with the arrows resizes it from the right and bottom edges', async () => {
    await drawn();
    press('ArrowRight', { altKey: true });
    expect(label()).toContain('Area · 521 × 150');
    press('ArrowDown', { altKey: true, shiftKey: true });
    expect(label()).toContain('Area · 521 × 160');
    press('ArrowLeft', { altKey: true, shiftKey: true });
    press('ArrowUp', { altKey: true });
    expect(label()).toContain('Area · 511 × 159');
    // The top left corner stays.
    expect(at()).toBe('translate(94px, 144px)');
  });

  it('never smaller than an area can be', async () => {
    await drawn();
    for (let i = 0; i < 80; i++) press('ArrowLeft', { altKey: true, shiftKey: true });
    expect(label()).toContain('Area · 24 × 150');
  });

  it('the arrows are the page’s while the focus is in its field', async () => {
    await drawn();
    const input = pageField();
    expect(press('ArrowRight', {}, input).defaultPrevented).toBe(false);
    expect(at()).toBe('translate(94px, 144px)');
  });

  it('with no area yet, the arrows still scroll the page', async () => {
    await start('area');
    expect(press('ArrowDown').defaultPrevented).toBe(false);
  });
});

describe('the ? sheet', () => {
  it('shows every shortcut over the page, and Esc closes it without ending picking', async () => {
    await start('section');
    expect(press('?', { shiftKey: true }).defaultPrevented).toBe(true);
    expect(sheet()).not.toBeNull();
    expect(sheet()!.getAttribute('role')).toBe('dialog');
    const text = sheet()!.textContent ?? '';
    for (const group of SHORTCUTS) {
      expect(text).toContain(group.title);
      for (const s of group.shortcuts) expect(text).toContain(s.text);
    }
    press('Escape', {}, sheet()!.querySelector('button') ?? document.body);
    expect(sheet()).toBeNull();
    // Still picking: the bar is there.
    expect(bar().isConnected).toBe(true);
    expect(bar().hasAttribute('data-away')).toBe(false);
  });

  it('closes with Esc pressed on the page too, when the page took the focus back', async () => {
    await start('section');
    press('?', { shiftKey: true });
    (document.activeElement as HTMLElement | null)?.blur?.();
    press('Escape');
    expect(sheet()).toBeNull();
    expect(bar().isConnected).toBe(true);
  });

  it('opens in Motion too', async () => {
    await chooseArea();
    press('?', { shiftKey: true });
    expect(sheet()).not.toBeNull();
    press('Escape');
    expect(sheet()).toBeNull();
    // Motion is still chosen.
    expect(motionBar()?.querySelector('[data-item="record"]')).not.toBeNull();
  });

  it('never opens while the recorder starts, where it would be in the video', async () => {
    await chooseArea();
    click(motionBar()!.querySelector('[data-item="record"]')!);
    expect(label()).toContain('Starting to record');
    press('?', { shiftKey: true }, document.body);
    expect(sheet()).toBeNull();
    await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull());
    expect(sheet()).toBeNull();
  });

  it('never opens while the focus is in a field of the page', async () => {
    await start('section');
    const input = pageField();
    expect(press('?', { shiftKey: true }, input).defaultPrevented).toBe(false);
    expect(sheet()).toBeNull();
  });
});
