// @vitest-environment happy-dom
// An Area drag ends however the pointer lets go (over our own UI, a cancel,
// the window losing focus, a move with no button held), and the frame's
// Save does what the mode on screen needs, whichever mode made the frame.

import { Controller } from '../../src/content/controller';

const sent: { type: string }[] = [];
let controller: Controller | null = null;
const SPACES = [
  { name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 },
  { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 1 },
];
let spaces = SPACES;

beforeEach(() => {
  sent.length = 0;
  spaces = SPACES;
  vi.stubGlobal('chrome', {
    runtime: {
      sendMessage: (message: { type: string }) => {
        sent.push(message);
        if (message.type === 'host:ping') return Promise.resolve({ ok: true, freeSavesLeft: 10 });
        if (message.type === 'host:spaces') return Promise.resolve({ ok: true, spaces });
        // The screenshot takes its time, so the save is still running while we look.
        if (message.type.startsWith('shot:')) return new Promise(() => undefined);
        return Promise.resolve({ ok: true });
      },
    },
    storage: { local: { get: () => Promise.resolve({ pickSessions: 99 }), set: () => Promise.resolve() } },
  });
  vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 16) as unknown as number);
  vi.stubGlobal('cancelAnimationFrame', (id: number) => clearTimeout(id));
  // happy-dom lays nothing out: the page is one body, and only the shield itself is the shield.
  document.elementsFromPoint = () => [document.body];
  document.body.replaceChildren();
  window.scrollTo(0, 0);
});

afterEach(() => {
  controller?.stop();
  controller = null;
  document.querySelector('[data-creativevault]')?.remove();
  vi.unstubAllGlobals();
});

function root(): ShadowRoot {
  return document.querySelector('[data-creativevault]')!.shadowRoot!;
}

/** Starts picking in a mode, as the popup or the shortcut would. */
async function start(mode: 'area' | 'motion'): Promise<Controller> {
  controller = new Controller();
  controller.startPicking(mode);
  (root() as ShadowRoot & { elementFromPoint(): Element | null }).elementFromPoint = () => null;
  await Promise.resolve();
  return controller;
}

const shield = () => root().querySelector('.cv-shield')!;
const bar = () => root().querySelector('[data-testid="cv-bar"]')!;
const label = () => root().querySelector('[data-testid="cv-area-label"]');

/** A pointer event as the browser sends it: trusted, from the window's point. */
function pointer(target: EventTarget, type: string, x: number, y: number, buttons: number) {
  const e = new PointerEvent(type, { clientX: x, clientY: y, button: 0, buttons, bubbles: true, cancelable: true, composed: true });
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

function trusted(target: EventTarget, e: Event) {
  Object.defineProperty(e, 'isTrusted', { value: true });
  target.dispatchEvent(e);
}

/** Starts Area and drags from (100, 150) to (620, 300) with the button held. */
async function dragArea() {
  await start('area');
  pointer(shield(), 'pointerdown', 100, 150, 1);
  pointer(shield(), 'pointermove', 400, 260, 1);
  pointer(shield(), 'pointermove', 620, 300, 1);
  expect(label()?.textContent).toContain('Area · 520 × 150');
}

describe('an Area drag', () => {
  it('ends when the button is let go over the capture bar', async () => {
    await dragArea();
    pointer(bar(), 'pointerup', 620, 300, 0);
    // Ended as a release on the page would: the label offers Return and Save.
    expect(label()?.textContent).toContain('Return to save');
    // The rectangle no longer follows the mouse.
    pointer(shield(), 'mousemove', 800, 500, 0);
    pointer(shield(), 'pointermove', 800, 500, 0);
    expect(label()?.textContent).toContain('Area · 520 × 150');
  });

  it('ends on pointercancel', async () => {
    await dragArea();
    pointer(window, 'pointercancel', 620, 300, 0);
    expect(label()?.textContent).toContain('Return to save');
    pointer(shield(), 'pointermove', 800, 500, 1);
    expect(label()?.textContent).toContain('Area · 520 × 150');
  });

  it('ends when the window loses focus', async () => {
    await dragArea();
    trusted(window, new FocusEvent('blur'));
    expect(label()?.textContent).toContain('Return to save');
    pointer(shield(), 'pointermove', 800, 500, 1);
    expect(label()?.textContent).toContain('Area · 520 × 150');
  });

  it('ends on a move with no button held, at the point it was let go', async () => {
    await dragArea();
    pointer(shield(), 'pointermove', 800, 500, 0);
    expect(label()?.textContent).toContain('Area · 520 × 150 · Return to save');
  });

  it('stops scrolling at the edge once it ends over our own UI', async () => {
    await dragArea();
    pointer(shield(), 'pointermove', 620, innerHeight - 2, 1);
    pointer(bar(), 'pointerup', 620, innerHeight - 2, 0);
    const scrollBy = vi.spyOn(window, 'scrollBy');
    await new Promise((r) => setTimeout(r, 100));
    expect(scrollBy).not.toHaveBeenCalled();
  });

  it('ends when Return saves it while the button is still held', async () => {
    // One space: Return saves at once, with no Save to in between.
    spaces = [SPACES[0]!];
    await dragArea();
    pointer(shield(), 'pointermove', 620, innerHeight - 2, 1);
    trusted(window, new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
    // The save has begun before the button comes up.
    await vi.waitFor(() => expect(root().querySelector('[data-testid="cv-bar"]')).toBeNull());
    pointer(shield(), 'pointerup', 620, innerHeight - 2, 0);
    const scrollBy = vi.spyOn(window, 'scrollBy');
    await new Promise((r) => setTimeout(r, 100));
    expect(scrollBy).not.toHaveBeenCalled();
    // The drag is over, so nothing brings the frame back while the area is saved.
    expect(label()).toBeNull();
  });
});

describe('a Motion drag', () => {
  it('chooses the area when the button is let go over the capture bar', async () => {
    await start('motion');
    pointer(shield(), 'pointerdown', 120, 160, 1);
    pointer(shield(), 'pointermove', 420, 360, 1);
    pointer(bar(), 'pointerup', 420, 360, 0);
    expect(root().querySelector('[data-testid="cv-motion-bar"]')).not.toBeNull();
    expect(label()?.textContent).toContain('Motion · 300 × 200');
  });

  it('leaves no frame behind when a mode key switches to Section in the middle', async () => {
    await start('motion');
    pointer(shield(), 'pointerdown', 120, 160, 1);
    pointer(shield(), 'pointermove', 420, 360, 1);
    trusted(window, new KeyboardEvent('keydown', { key: '1', bubbles: true, cancelable: true }));
    pointer(shield(), 'pointerup', 420, 360, 0);
    expect(bar().querySelector('[data-item="section"]')?.getAttribute('aria-pressed')).toBe('true');
    // No stale frame with a Save button that would do nothing in Section.
    expect(label()).toBeNull();
    expect(root().querySelector('[data-testid="cv-area"]')).toBeNull();
  });
});

describe("the frame's Save", () => {
  it('saves the area after Motion framed a part', async () => {
    // One part on the page, 400 × 300 at the top left.
    const part = document.createElement('section');
    part.textContent = 'A moving part';
    part.getBoundingClientRect = () => ({ x: 0, y: 0, width: 400, height: 300, top: 0, left: 0, right: 400, bottom: 300, toJSON: () => ({}) }) as DOMRect;
    document.body.append(part);
    document.elementsFromPoint = () => [part, document.body];
    await start('motion');
    // Motion frames the part under the pointer; Cancel goes back to picking.
    pointer(shield(), 'pointerdown', 200, 150, 1);
    pointer(shield(), 'pointerup', 200, 150, 0);
    trusted(shield(), new MouseEvent('click', { clientX: 200, clientY: 150, button: 0, bubbles: true, cancelable: true, composed: true }));
    expect(label()?.textContent).toContain('Motion · 400 × 300');
    trusted(root().querySelector('[data-testid="cv-motion-bar"] [data-item="cancel"]')!, new MouseEvent('click', { bubbles: true, composed: true }));
    expect(root().querySelector('[data-testid="cv-motion-bar"]')).toBeNull();
    // Area, a rectangle, and its Save button.
    trusted(bar().querySelector('[data-item="area"]')!, new MouseEvent('click', { bubbles: true, composed: true }));
    pointer(shield(), 'pointerdown', 100, 150, 1);
    pointer(shield(), 'pointermove', 620, 300, 1);
    pointer(shield(), 'pointerup', 620, 300, 0);
    expect(label()?.textContent).toContain('Area · 520 × 150 · Return to save');
    trusted(root().querySelector('[data-testid="cv-area-save"]')!, new MouseEvent('click', { bubbles: true, composed: true }));
    // Two spaces: Save to opens for the area.
    await vi.waitFor(() => expect(root().querySelector('[data-testid="cv-space-picker"]')).not.toBeNull());
  });
});
