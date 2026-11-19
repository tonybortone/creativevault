// @vitest-environment happy-dom
// Motion's recording from the page: what it tells the background when the
// person cancels while the recorder starts, how it follows a window that
// changes size or is pinch zoomed (never holding for good), what a hidden
// tab does after Stop, and what happens in a browser that sends no picture
// of the tab.

import { Controller } from '../../src/content/controller';

type Message = { type: string; [key: string]: unknown };
const sent: Message[] = [];
let controller: Controller | null = null;
/** How the background answers rec:start and rec:stop; a test may hold them back. */
let answer: Record<string, (m: Message) => Promise<unknown>> = {};

const SPACES = [
  { name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 },
  { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 1 },
];

function deferred<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

let visibility: DocumentVisibilityState = 'visible';

beforeEach(() => {
  sent.length = 0;
  answer = {};
  visibility = 'visible';
  Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => visibility });
  vi.stubGlobal('chrome', {
    runtime: {
      id: 'test',
      sendMessage: (message: Message) => {
        sent.push(message);
        const a = answer[message.type];
        if (a) return a(message);
        if (message.type === 'host:ping') return Promise.resolve({ ok: true, freeSavesLeft: 10 });
        if (message.type === 'host:spaces') return Promise.resolve({ ok: true, spaces: SPACES });
        if (message.type === 'rec:start') return Promise.resolve({ ok: true, type: 'video/mp4', maxMs: 30_000 });
        if (message.type.startsWith('shot:')) return new Promise(() => undefined);
        return Promise.resolve({ ok: true });
      },
    },
    storage: { local: { get: () => Promise.resolve({ pickSessions: 99 }), set: () => Promise.resolve() } },
  });
  vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 16) as unknown as number);
  vi.stubGlobal('cancelAnimationFrame', (id: number) => clearTimeout(id));
  document.elementsFromPoint = () => [document.body];
  document.body.replaceChildren();
  window.scrollTo(0, 0);
});

afterEach(() => {
  controller?.stop();
  controller = null;
  document.querySelector('[data-creativevault]')?.remove();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

const root = () => document.querySelector('[data-creativevault]')!.shadowRoot!;
const shield = () => root().querySelector('.cv-shield')!;
const bar = () => root().querySelector('[data-testid="cv-bar"]')!;
const motionBar = () => root().querySelector('[data-testid="cv-motion-bar"]');
const notice = () => root().querySelector('[data-testid="cv-notice"]')?.textContent ?? '';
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

/** Motion, an area drawn from (120, 160) to (420, 360), and Record pressed. */
async function pressRecord() {
  controller = new Controller();
  controller.startPicking('motion');
  (root() as ShadowRoot & { elementFromPoint(): Element | null }).elementFromPoint = () => null;
  await Promise.resolve();
  await drawAndRecord();
}

/** The area drawn again in Motion, and Record pressed. */
async function drawAndRecord() {
  await vi.waitFor(() => expect(motionBar()).toBeNull());
  pointer(shield(), 'pointerdown', 120, 160, 1);
  pointer(shield(), 'pointermove', 420, 360, 1);
  pointer(bar(), 'pointerup', 420, 360, 0);
  click(motionBar()!.querySelector('[data-item="record"]')!);
}

/** Motion started again from the CreativeVault button after a notice, an area drawn, and Record pressed. */
async function recordAgain() {
  controller!.startPicking('motion');
  (root() as ShadowRoot & { elementFromPoint(): Element | null }).elementFromPoint = () => null;
  await Promise.resolve();
  await drawAndRecord();
}

/** Recording, the bar showing Stop. */
async function recording() {
  await pressRecord();
  await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull());
  await wait(50);
}

describe('cancelling while the recorder starts', () => {
  it('tells the background, so no recording goes on in the background', async () => {
    const start = deferred<unknown>();
    answer['rec:start'] = () => start.promise;
    await pressRecord();
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
    // Cancel, while rec:start is still on its way.
    click(motionBar()!.querySelector('[data-item="cancel"]')!);
    start.resolve({ ok: true, type: 'video/mp4', maxMs: 30_000 });
    await wait(20);
    expect(types().slice(types().indexOf('rec:start'))).toContain('rec:cancel');
    expect(motionBar()?.querySelector('[data-item="stop"]') ?? null).toBeNull();
  });

  it('a Record pressed again meanwhile waits for the first start to be cancelled, so that cancel never ends the new recording', async () => {
    const start = deferred<unknown>();
    answer['rec:start'] = () => start.promise;
    await pressRecord();
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
    click(motionBar()!.querySelector('[data-item="cancel"]')!);
    delete answer['rec:start'];
    await drawAndRecord();
    await wait(50);
    // Nothing goes to the background before the first start has answered and been cancelled.
    expect(types().filter((t) => t === 'rec:start')).toHaveLength(1);
    start.resolve({ ok: true, type: 'video/mp4', maxMs: 30_000 });
    await vi.waitFor(() => expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull());
    const after = types().slice(types().indexOf('rec:start') + 1);
    expect(after.indexOf('rec:cancel')).toBeGreaterThanOrEqual(0);
    expect(after.indexOf('rec:cancel')).toBeLessThan(after.indexOf('rec:start'));
  });
});

describe('the label while the recorder starts', () => {
  const label = () => root().querySelector('[data-testid="cv-area-label"]')?.textContent ?? '';

  it('says it is starting, not recording, until the recorder records', async () => {
    const start = deferred<unknown>();
    answer['rec:start'] = () => start.promise;
    await pressRecord();
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
    expect(label()).toContain('Starting to record');
    expect(label()).not.toContain('Recording');
    start.resolve({ ok: true, type: 'video/mp4', maxMs: 30_000 });
    await vi.waitFor(() => expect(label()).toMatch(/^Recording this area/));
  });

  it('while the browser asks to share the tab, says why it asks', async () => {
    answer['rec:start'] = () => Promise.resolve({ ok: false, error: 'The browser sent no picture of the tab', reason: 'blank' });
    const share = deferred<MediaStream>();
    Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getDisplayMedia: () => share.promise } });
    await pressRecord();
    await vi.waitFor(() => expect(label()).toContain('Share this tab so CreativeVault can record it'));
    share.resolve(Promise.reject(new DOMException('Permission denied', 'NotAllowedError')) as unknown as MediaStream);
    await vi.waitFor(() => expect(notice()).toContain('The tab was not shared'));
  });
});

describe('a window that changes under the recording', () => {
  it('after a resize that lasts, sends the window as it is now and holds no longer', async () => {
    await recording();
    const holds = () => types().filter((t) => t === 'rec:hold').length;
    const before = holds();
    // A bar of the browser's over the tab makes the window 40 px shorter, and it stays.
    const height = window.innerHeight;
    Object.defineProperty(window, 'innerHeight', { configurable: true, value: height - 40 });
    window.dispatchEvent(new Event('resize'));
    await wait(900);
    // Held once for the change, not every 150 ms for as long as it lasts.
    expect(holds() - before).toBeLessThanOrEqual(1);
    const crops = sent.filter((m) => m.type === 'rec:crop');
    expect(crops.at(-1)).toMatchObject({ view: { width: window.innerWidth, height: height - 40 } });
    // The red label shows again.
    expect((root().querySelector('[data-testid="cv-area-label"]') as HTMLElement).style.visibility).toBe('');
    Object.defineProperty(window, 'innerHeight', { configurable: true, value: height });
  });

  it('pinch zoomed, crops what the screen shows, and holds no longer', async () => {
    const viewport = Object.assign(new EventTarget(), { offsetLeft: 0, offsetTop: 0, scale: 1, width: window.innerWidth, height: window.innerHeight });
    Object.defineProperty(window, 'visualViewport', { configurable: true, value: viewport });
    await recording();
    const holds = () => types().filter((t) => t === 'rec:hold').length;
    const before = holds();
    Object.assign(viewport, { offsetLeft: 20, offsetTop: 10, scale: 1.5 });
    viewport.dispatchEvent(new Event('resize'));
    await wait(900);
    expect(holds() - before).toBeLessThanOrEqual(1);
    // The area, (120, 160) 300 × 200, where the zoomed screen shows it.
    expect(sent.filter((m) => m.type === 'rec:crop').at(-1)).toMatchObject({ crop: { x: 150, y: 225, width: 450, height: 300 } });
    Object.defineProperty(window, 'visualViewport', { configurable: true, value: undefined });
  });
});

describe('a window pinch zoomed before Record', () => {
  it('starts the recorder with the area as the screen shows it, so the very first frame is right', async () => {
    const viewport = Object.assign(new EventTarget(), { offsetLeft: 20, offsetTop: 10, scale: 1.5, width: window.innerWidth / 1.5, height: window.innerHeight / 1.5 });
    Object.defineProperty(window, 'visualViewport', { configurable: true, value: viewport });
    await pressRecord();
    await vi.waitFor(() => expect(types()).toContain('rec:start'));
    expect(sent.find((m) => m.type === 'rec:start')).toMatchObject({ crop: { x: 150, y: 225, width: 450, height: 300 } });
    Object.defineProperty(window, 'visualViewport', { configurable: true, value: undefined });
  });
});

describe('the tab hidden', () => {
  it('after Stop changes nothing: the video is still saved', async () => {
    const stop = deferred<unknown>();
    answer['rec:stop'] = () => stop.promise;
    await recording();
    click(motionBar()!.querySelector('[data-item="stop"]')!);
    // The recorder lets go of the tab as it stops, and the covered window turns hidden.
    visibility = 'hidden';
    document.dispatchEvent(new Event('visibilitychange'));
    await wait(1000);
    stop.resolve({ ok: true, data: 'data:video/mp4;base64,AAAA', type: 'video/mp4', bytes: 3, ms: 3000 });
    await wait(50);
    expect(notice()).not.toMatch(/switched tabs/);
    expect(types()).not.toContain('rec:cancel');
    expect(root().querySelector('[data-testid="cv-space-picker"]')).not.toBeNull();
  });

  it('for a moment does not end the recording; hidden for longer, it ends', async () => {
    await recording();
    visibility = 'hidden';
    document.dispatchEvent(new Event('visibilitychange'));
    await wait(200);
    visibility = 'visible';
    document.dispatchEvent(new Event('visibilitychange'));
    await wait(1000);
    expect(types()).not.toContain('rec:cancel');
    expect(motionBar()?.querySelector('[data-item="stop"]')).not.toBeNull();
    visibility = 'hidden';
    document.dispatchEvent(new Event('visibilitychange'));
    await wait(1000);
    expect(types()).toContain('rec:cancel');
    expect(notice()).toMatch(/You switched tabs, so nothing was kept/);
  });
});

describe('a browser that sends no picture of the tab', () => {
  const blank = () => Promise.resolve({ ok: false, error: 'The browser sent no picture of the tab', reason: 'blank' });

  it('says so at once, in a true line, when the page cannot share the tab either', async () => {
    answer['rec:start'] = blank;
    Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: {} });
    await pressRecord();
    await vi.waitFor(() => expect(notice()).toContain('This browser does not let extensions record a tab.'));
  });

  it('asks to share this tab instead, and says so plainly when the person does not', async () => {
    answer['rec:start'] = blank;
    const asked: unknown[] = [];
    Object.defineProperty(navigator, 'mediaDevices', {
      configurable: true,
      value: {
        getDisplayMedia: (options: unknown) => {
          asked.push(options);
          return Promise.reject(new DOMException('Permission denied', 'NotAllowedError'));
        },
      },
    });
    await pressRecord();
    await vi.waitFor(() => expect(notice()).toContain('The tab was not shared, so nothing was recorded.'));
    expect(asked).toEqual([expect.objectContaining({ preferCurrentTab: true, audio: false })]);
  });

  it('asks the extension first again after one start with no picture; only after two in a row does it go straight to sharing', async () => {
    answer['rec:start'] = blank;
    let asked = 0;
    Object.defineProperty(navigator, 'mediaDevices', {
      configurable: true,
      value: { getDisplayMedia: () => (asked++, Promise.reject(new DOMException('Permission denied', 'NotAllowedError'))) },
    });
    const starts = () => types().filter((t) => t === 'rec:start').length;
    await pressRecord();
    await vi.waitFor(() => expect(asked).toBe(1));
    await recordAgain();
    await vi.waitFor(() => expect(asked).toBe(2), { timeout: 4000 });
    // A late first frame once is not a browser that sends none.
    expect(starts()).toBe(2);
    await recordAgain();
    await vi.waitFor(() => expect(asked).toBe(3), { timeout: 4000 });
    expect(starts()).toBe(2);
  });
});
