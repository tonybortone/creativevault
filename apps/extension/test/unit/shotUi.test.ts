// @vitest-environment happy-dom
// Our UI during a screenshot: only what would be in the captured rectangle
// leaves it, so the save card and its fill stay on screen through a save.
// The card moves just clear of the rectangle when it can; what cannot move
// (the outline on the part) hides for that one capture. screenshot.png is
// the whole window, so the UI left on screen for it is filled in from a
// second capture taken with that UI moved off those places.

import { columnOf, planShot, shownBoxes, type ShotItem } from '../../src/content/ui/shotPlan';
import { Overlay } from '../../src/content/ui/overlay';
import { screenshotArea, screenshotElement } from '../../src/content/screenshot';
import type { Rect } from '../../src/shared/messages';

const view = { width: 1280, height: 800 };
const item = (rect: Rect, movable = false, reach = 0): ShotItem => ({
  rect,
  paint: { x: rect.x - reach, y: rect.y - reach, width: rect.width + 2 * reach, height: rect.height + 2 * reach },
  movable,
});
const card = { x: 936, y: 560, width: 320, height: 200 };

describe('which of our UI leaves a capture', () => {
  it('keeps everything when the capture saves no part of the window', () => {
    expect(planShot([item(card, true), item({ x: 0, y: 0, width: 50, height: 50 })], [], view)).toEqual([{ do: 'keep' }, { do: 'keep' }]);
  });

  it('keeps the card when it is away from the part, and hides the outline that lies on the part', () => {
    const part = { x: 40, y: 40, width: 400, height: 200 };
    const outline = { x: 38, y: 38, width: 404, height: 204 };
    expect(planShot([item(card, true), item(outline)], [part], view)).toEqual([{ do: 'keep' }, { do: 'hide' }]);
  });

  it('counts the shadow: a card whose shadow reaches the part is not kept as it is', () => {
    const part = { x: 600, y: 560, width: 330, height: 200 };
    expect(planShot([item(card, true)], [part], view)[0]).toEqual({ do: 'keep' });
    expect(planShot([item(card, true, 12)], [part], view)[0]).not.toEqual({ do: 'keep' });
  });

  it('moves the card over the part just clear of it, the shortest way that stays in the window', () => {
    const part = { x: 900, y: 600, width: 380, height: 200 };
    // Up by 162 clears the part's top (600 - 760 - 2 of shadow); left would be 358.
    expect(planShot([item(card, true, 2)], [part], view)).toEqual([{ do: 'move', dx: 0, dy: -162 }]);
  });

  it('never moves the card onto another rectangle of the same capture', () => {
    const part = { x: 900, y: 600, width: 380, height: 200 };
    const above = { x: 700, y: 300, width: 580, height: 300 };
    const [place] = planShot([item(card, true)], [part, above], view);
    expect(place!.do).toBe('move');
    const { dx, dy } = place as { dx: number; dy: number };
    const moved = { ...card, x: card.x + dx, y: card.y + dy };
    for (const r of [part, above]) expect(moved.x < r.x + r.width && r.x < moved.x + moved.width && moved.y < r.y + r.height && r.y < moved.y + moved.height).toBe(false);
    expect(moved.x).toBeGreaterThanOrEqual(0);
    expect(moved.y).toBeGreaterThanOrEqual(0);
  });

  it('hides the card when no place in the window is clear of the capture', () => {
    expect(planShot([item(card, true)], [{ x: 0, y: 0, ...view }], view)).toEqual([{ do: 'hide' }]);
  });

  it('a full size capture saves the whole height of its column: the card leaves it unless it sits beside it', () => {
    const tall = { x: 40, y: 100, width: 500, height: 3000 };
    const column = columnOf(tall);
    expect(column.x).toBe(40);
    expect(column.width).toBe(500);
    expect(column.y).toBeLessThan(-10000);
    expect(column.y + column.height).toBeGreaterThan(10000);
    expect(planShot([item(card, true)], [column], view)).toEqual([{ do: 'keep' }]);
    expect(planShot([item({ x: 300, y: 560, width: 320, height: 200 }, true)], [columnOf({ x: 0, y: 100, width: 1280, height: 3000 })], view)).toEqual([{ do: 'hide' }]);
  });

  it('says where the UI left on screen paints, in the window, moved where it moved', () => {
    const items = [item(card, true, 4), item({ x: -20, y: 10, width: 100, height: 40 }), item({ x: 10, y: 10, width: 10, height: 10 })];
    const boxes = shownBoxes(items, [{ do: 'move', dx: 0, dy: -100 }, { do: 'keep' }, { do: 'hide' }], view);
    expect(boxes).toEqual([
      { x: 932, y: 456, width: 328, height: 208 },
      { x: 0, y: 10, width: 80, height: 40 },
    ]);
  });
});

type Box = { x: number; y: number; width: number; height: number };
const rectOf = (b: Box) => ({ ...b, left: b.x, top: b.y, right: b.x + b.width, bottom: b.y + b.height, toJSON: () => ({}) }) as DOMRect;
/** Places an element, where its own translate moves it too. */
const place = (el: HTMLElement, box: Box | (() => Box)) => {
  el.getBoundingClientRect = () => {
    const b = typeof box === 'function' ? box() : box;
    const [tx = 0, ty = 0] = (el.style.getPropertyValue('translate') || '0px 0px').split(' ').map((v) => Number.parseFloat(v) || 0);
    return rectOf({ ...b, x: b.x + tx, y: b.y + ty });
  };
};

describe('the overlay during a capture', () => {
  let overlay: Overlay;
  beforeEach(() => {
    vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 0) as unknown as number);
    document.body.replaceChildren();
    overlay = new Overlay();
    overlay.mount();
  });
  afterEach(() => {
    overlay.unmount();
    vi.unstubAllGlobals();
  });

  it('hides only what lies in the captured rectangle, keeps the card, and puts all back after', async () => {
    const outline = document.createElement('div');
    outline.className = 'cv-hl';
    place(outline, { x: 38, y: 38, width: 404, height: 204 });
    const el = document.createElement('div');
    el.className = 'cv-card';
    el.style.boxShadow = 'none';
    place(el, { x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 });
    overlay.passive.append(outline);
    overlay.layer.append(el);
    const shown = await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(true);
    expect(el.dataset.shot).toBe('keep');
    expect(outline.dataset.shot).toBeUndefined();
    expect(shown).toEqual([{ x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 }]);
    // Anything that comes on screen during the capture stays out of it.
    const late = document.createElement('div');
    overlay.layer.append(late);
    expect(late.dataset.shot).toBeUndefined();
    overlay.showAfterShot();
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(false);
    expect(overlay.passive.hasAttribute('data-shooting')).toBe(false);
    expect(el.dataset.shot).toBeUndefined();
  });

  it('moves the card off a part under it for the capture, and back after', async () => {
    const el = document.createElement('div');
    el.className = 'cv-card';
    el.style.boxShadow = 'none';
    const box = { x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 };
    place(el, box);
    overlay.layer.append(el);
    // The part under the card starts at the card's top: up by the card's height clears it.
    const shown = await overlay.hideForShot([{ x: innerWidth - 400, y: innerHeight - 224, width: 400, height: 224 }]);
    expect(el.dataset.shot).toBe('move');
    expect(el.style.getPropertyValue('translate')).toBe('0px -200px');
    expect(shown).toEqual([{ ...box, y: box.y - 200 }]);
    overlay.showAfterShot();
    expect(el.dataset.shot).toBeUndefined();
    expect(el.style.getPropertyValue('translate')).toBe('');
    expect(el.style.boxShadow).toBe('none');
  });

  it('hides an outline still gliding, which could reach the part before the capture', async () => {
    const outline = document.createElement('div');
    outline.className = 'cv-hl';
    let x = 900;
    place(outline, () => {
      x -= 40;
      return { x, y: 500, width: 200, height: 100 };
    });
    overlay.passive.append(outline);
    const shown = await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(outline.dataset.shot).toBeUndefined();
    expect(shown).toEqual([]);
    overlay.showAfterShot();
  });

  it('takes out of the capture what came into it while the page repainted', async () => {
    const label = document.createElement('div');
    label.className = 'cv-label';
    let calls = 0;
    // Still for the first two measures, then over the part.
    place(label, () => (++calls > 2 ? { x: 60, y: 60, width: 80, height: 24 } : { x: 700, y: 500, width: 80, height: 24 }));
    overlay.passive.append(label);
    const shown = await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(label.dataset.shot).toBeUndefined();
    expect(shown).toEqual([]);
    overlay.showAfterShot();
  });

  it('hides all of it when asked for no rectangle, as before', async () => {
    const el = document.createElement('div');
    el.className = 'cv-card';
    place(el, { x: 10, y: 10, width: 100, height: 100 });
    overlay.layer.append(el);
    expect(await overlay.hideForShot()).toEqual([]);
    expect(el.dataset.shot).toBeUndefined();
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(true);
    overlay.showAfterShot();
  });
});

describe('a screenshot keeps our UI out of every saved picture, and on screen otherwise', () => {
  const sent: Record<string, any>[] = [];
  const avoided: (Rect[] | undefined)[] = [];
  let left: Rect[] = [];
  let patch: Record<string, unknown> = { ok: true, screenshot: 'data:image/png;base64,PATCHED', bytes: 7 };
  let full: Record<string, unknown> = { ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 };
  const options = {
    hide: async (avoid?: Rect[]) => {
      avoided.push(avoid);
      return avoid ? left : [];
    },
    show: () => undefined,
  };

  beforeEach(() => {
    sent.length = 0;
    avoided.length = 0;
    left = [];
    patch = { ok: true, screenshot: 'data:image/png;base64,PATCHED', bytes: 7 };
    full = { ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 };
    vi.stubGlobal('chrome', {
      runtime: {
        id: 'test',
        sendMessage: (message: Record<string, any>) => {
          sent.push(message);
          if (message.type === 'shot:single') return Promise.resolve({ ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1, ...(message.view && !message.hold ? { screenshot: 'data:image/png;base64,VIEW' } : {}) });
          if (message.type === 'shot:full') return Promise.resolve(full);
          if (message.type === 'shot:patch') return Promise.resolve(patch);
          if (message.type === 'shot:end') return Promise.resolve({ ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 });
          return Promise.resolve({ ok: true });
        },
      },
    });
    vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 0) as unknown as number);
    document.body.replaceChildren();
    window.scrollTo(0, 0);
  });
  afterEach(() => {
    vi.unstubAllGlobals();
    delete (document.documentElement as { scrollHeight?: number }).scrollHeight;
  });

  const part = () => {
    const el = document.createElement('section');
    document.body.append(el);
    place(el, { x: 40, y: 40, width: 400, height: 200 });
    return el;
  };

  it('a part that fits: our UI leaves only the part, and the card left on screen is filled in on screenshot.png', async () => {
    left = [{ x: 900, y: 560, width: 340, height: 220 }];
    const shot = await screenshotElement(part(), options);
    const single = sent.find((m) => m.type === 'shot:single')!;
    expect(avoided[0]).toEqual([single.clip]);
    // The tab is held for the patch, which takes the places of the UI that stayed.
    expect(single.hold).toBe(true);
    expect(sent.find((m) => m.type === 'shot:patch')).toMatchObject({ boxes: left });
    expect(avoided[1]).toEqual(left);
    expect(shot.ok && shot.screenshot).toBe('data:image/png;base64,PATCHED');
  });

  it('with no UI left on screen, one capture is enough', async () => {
    const shot = await screenshotElement(part(), options);
    expect(sent.some((m) => m.type === 'shot:patch')).toBe(false);
    expect(sent.find((m) => m.type === 'shot:single')!.hold).toBeFalsy();
    expect(shot.ok && shot.screenshot).toBe('data:image/png;base64,VIEW');
  });

  it('when the patch fails, the save keeps no screenshot.png rather than one with our UI in it', async () => {
    left = [{ x: 900, y: 560, width: 340, height: 220 }];
    patch = { ok: false, error: 'Capture failed' };
    const shot = await screenshotElement(part(), options);
    expect(shot.ok).toBe(true);
    expect(shot.ok && shot.screenshot).toBeUndefined();
  });

  it('a tall Area: the full size capture avoids its column, and each stitched step avoids its own slice', async () => {
    Object.defineProperty(document.documentElement, 'scrollHeight', { value: 6000, configurable: true });
    full = { ok: false, error: 'No debugger' };
    const area = { x: 100, y: 1000, width: 500, height: 2 * innerHeight };
    await screenshotArea(area, options);
    const fullAt = sent.findIndex((m) => m.type === 'shot:full');
    expect(avoided[0]).toEqual([columnOf({ x: area.x - scrollX, y: area.y - scrollY, width: area.width, height: area.height })]);
    const parts = sent.filter((m) => m.type === 'shot:part');
    expect(parts.length).toBeGreaterThan(1);
    expect(fullAt).toBeGreaterThanOrEqual(0);
    expect(avoided.slice(1)).toEqual(parts.map((p) => [p.clip]));
  });
});
