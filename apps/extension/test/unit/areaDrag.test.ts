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

/** A trusted key on the window or on our own UI, as the browser sends it. */
function key(target: EventTarget, k: string, shiftKey = false) {
  trusted(target, new KeyboardEvent('keydown', { key: k, shiftKey, bubbles: true, cancelable: true, composed: true }));
}
/** Tab from the page to the capture bar, and the button it focused. */
function focusBar(): HTMLElement {
  key(window, 'Tab');
  const focused = root().activeElement as HTMLElement | null;
  expect(focused?.closest('[data-testid="cv-bar"]')).not.toBeNull();
  return focused!;
}

describe('Return or Space on a capture bar button', () => {
  it('chooses that mode, and never saves the part under the shield', async () => {
    const part = document.createElement('section');
    part.textContent = 'A part';
    document.body.append(part);
    document.elementsFromPoint = () => [part, document.body];
    controller = new Controller();
    controller.startPicking('section');
    // The shield covers the window's corner, where a click from the keys says it is.
    (root() as ShadowRoot & { elementFromPoint(): Element | null }).elementFromPoint = () => shield();
    await Promise.resolve();
    const motion = bar().querySelector<HTMLElement>('[data-item="motion"]')!;
    motion.focus();
    // Chrome's click for Return or Space: trusted, no clicks counted, at 0, 0.
    trusted(motion, new MouseEvent('click', { detail: 0, clientX: 0, clientY: 0, button: 0, bubbles: true, cancelable: true, composed: true }));
    expect(motion.getAttribute('aria-pressed')).toBe('true');
    // Nothing was picked: Save to never opens.
    await new Promise((r) => setTimeout(r, 50));
    expect(root().querySelector('[data-testid="cv-space-picker"]')).toBeNull();
  });
});

describe('Esc with the focus in the capture bar', () => {
  it('ends picking at once, as Esc on the page does', async () => {
    controller = new Controller();
    controller.startPicking('section');
    await Promise.resolve();
    const button = focusBar();
    key(button, 'Escape');
    // Picking ended: the bar is on its way out and nothing is picked any more.
    expect(root().querySelector('[data-testid="cv-bar"]')).toBeNull();
  });

  it('in Area, removes the area first, then ends picking', async () => {
    await dragArea();
    pointer(shield(), 'pointerup', 620, 300, 0);
    const button = focusBar();
    key(button, 'Escape');
    expect(label()).toBeNull();
    expect(bar()).not.toBeNull();
    key(root().activeElement ?? button, 'Escape');
    expect(root().querySelector('[data-testid="cv-bar"]')).toBeNull();
  });

  it('in Motion with a part or area chosen, goes back to picking, as Esc on the page does', async () => {
    await start('motion');
    // A mouse click on a bar button leaves the focus there, and choosing on the page keeps it.
    const button = bar().querySelector<HTMLElement>('[data-item="motion"]')!;
    button.focus();
    pointer(shield(), 'pointerdown', 120, 160, 1);
    pointer(shield(), 'pointermove', 420, 360, 1);
    pointer(shield(), 'pointerup', 420, 360, 0);
    expect(root().querySelector('[data-testid="cv-motion-bar"]')).not.toBeNull();
    key(root().activeElement ?? button, 'Escape');
    // Back to picking in Motion: the motion bar goes, the capture bar stays.
    expect(root().querySelector('[data-testid="cv-motion-bar"]')).toBeNull();
    expect(bar()).not.toBeNull();
    expect(bar().hasAttribute('data-away')).toBe(false);
  });

  it('Shift Tab still only gives the keys back to the page', async () => {
    controller = new Controller();
    controller.startPicking('section');
    await Promise.resolve();
    const button = focusBar();
    key(button, 'Tab', true);
    expect(bar()).not.toBeNull();
  });
});

describe('scrolling at the window edge', () => {
  it('never starts on a press alone, only once the pointer moves', async () => {
    await start('area');
    const scrollBy = vi.spyOn(window, 'scrollBy');
    pointer(shield(), 'pointerdown', 300, innerHeight - 4, 1);
    await new Promise((r) => setTimeout(r, 100));
    expect(scrollBy).not.toHaveBeenCalled();
    pointer(shield(), 'pointermove', 320, innerHeight - 4, 1);
    await vi.waitFor(() => expect(scrollBy).toHaveBeenCalled());
    pointer(shield(), 'pointerup', 320, innerHeight - 4, 0);
  });

  it('a press near the top that is let go without moving scrolls nothing', async () => {
    await start('area');
    const scrollBy = vi.spyOn(window, 'scrollBy');
    pointer(shield(), 'pointerdown', 300, 3, 1);
    await new Promise((r) => setTimeout(r, 100));
    pointer(shield(), 'pointerup', 300, 3, 0);
    expect(scrollBy).not.toHaveBeenCalled();
  });
});

describe('an area dragged past an edge', () => {
  it('is cut at the window’s left edge, its far side staying where the drag started', async () => {
    await start('area');
    pointer(shield(), 'pointerdown', 500, 300, 1);
    pointer(shield(), 'pointermove', -80, 100, 1);
    // From the page's left edge to where the drag started, not slid to the right.
    expect(label()?.textContent).toContain('Area · 500 × 200');
    pointer(shield(), 'pointerup', -80, 100, 0);
  });

  it('is cut at the right edge, which is the page’s edge and never a classic scrollbar', async () => {
    // A classic scrollbar: the page is 15 px narrower than the window.
    Object.defineProperty(document.documentElement, 'clientWidth', { value: innerWidth - 15, configurable: true });
    try {
      await start('area');
      pointer(shield(), 'pointerdown', innerWidth - 300, 300, 1);
      pointer(shield(), 'pointermove', innerWidth + 40, 400, 1);
      expect(label()?.textContent).toContain('Area · 285 × 100');
      pointer(shield(), 'pointerup', innerWidth + 40, 400, 0);
    } finally {
      delete (document.documentElement as { clientWidth?: number }).clientWidth;
    }
  });
});
