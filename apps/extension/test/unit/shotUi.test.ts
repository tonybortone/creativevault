// @vitest-environment happy-dom
// Our UI during a screenshot: only what would be in the captured rectangle
// leaves it. A card moves just clear of the rectangle when it can; what
// cannot move (the outline on the part) hides for that one capture. A
// picture of the whole window (screenshot.png) has all of our UI out of it,
// so a save takes its pictures before its card comes on screen.

import { columnOf, planShot, type ShotItem } from '../../src/content/ui/shotPlan';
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

  const cardAt = (box: Box | (() => Box)) => {
    const el = document.createElement('div');
    el.className = 'cv-card';
    el.style.boxShadow = 'none';
    place(el, box);
    return el;
  };

  it('hides only what lies in the captured rectangle, keeps the card, and puts all back after', async () => {
    const outline = document.createElement('div');
    outline.className = 'cv-hl';
    place(outline, { x: 38, y: 38, width: 404, height: 204 });
    const el = cardAt({ x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 });
    overlay.passive.append(outline);
    overlay.layer.append(el);
    await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(true);
    expect(el.dataset.shot).toBe('keep');
    expect(outline.dataset.shot).toBeUndefined();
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
    const box = { x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 };
    const el = cardAt(box);
    overlay.layer.append(el);
    // The part under the card starts at the card's top: up by the card's height clears it.
    await overlay.hideForShot([{ x: innerWidth - 400, y: innerHeight - 224, width: 400, height: 224 }]);
    expect(el.dataset.shot).toBe('move');
    expect(el.style.getPropertyValue('translate')).toBe('0px -200px');
    overlay.showAfterShot();
    expect(el.dataset.shot).toBeUndefined();
    expect(el.style.getPropertyValue('translate')).toBe('');
    expect(el.style.boxShadow).toBe('none');
  });

  it('measures the card by what it paints: the save fill, moved out of its clipped track, does not widen it', async () => {
    const box = { x: innerWidth - 344, y: innerHeight - 224, width: 320, height: 200 };
    const el = cardAt(box);
    const meter = document.createElement('div');
    meter.style.overflow = 'hidden';
    place(meter, { x: box.x + 20, y: box.y + 80, width: 280, height: 8 });
    const fill = document.createElement('div');
    // At 10 percent: the fill stands 252 px left of its track, where it paints nothing.
    place(fill, { x: box.x + 20 - 252, y: box.y + 80, width: 280, height: 8 });
    meter.append(fill);
    el.append(meter);
    overlay.layer.append(el);
    // A part that ends well left of the card, in the card's band.
    await overlay.hideForShot([{ x: box.x - 236, y: box.y, width: 200, height: 200 }]);
    expect(el.dataset.shot).toBe('keep');
    overlay.showAfterShot();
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
    await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(outline.dataset.shot).toBeUndefined();
    overlay.showAfterShot();
  });

  it('takes out of the capture what came into it while the page repainted', async () => {
    const label = document.createElement('div');
    label.className = 'cv-label';
    let calls = 0;
    // Still for the first two measures, then over the part.
    place(label, () => (++calls > 2 ? { x: 60, y: 60, width: 80, height: 24 } : { x: 700, y: 500, width: 80, height: 24 }));
    overlay.passive.append(label);
    await overlay.hideForShot([{ x: 40, y: 40, width: 400, height: 200 }]);
    expect(label.dataset.shot).toBeUndefined();
    overlay.showAfterShot();
  });

  it('takes out of the capture a card that started to move after it was measured, on its way to the part', async () => {
    let calls = 0;
    // Still for the first two measures, then 30 px nearer the part: not in it yet, but it may be by the capture.
    const el = cardAt(() => ({ x: 600 - (++calls > 2 ? 30 : 0), y: 300, width: 320, height: 200 }));
    overlay.layer.append(el);
    await overlay.hideForShot([{ x: 40, y: 300, width: 480, height: 200 }]);
    expect(el.dataset.shot).toBeUndefined();
    overlay.showAfterShot();
  });

  it('lets UI on its way out finish leaving before a capture, and takes out what is still leaving', async () => {
    const receipt = cardAt({ x: 10, y: 10, width: 100, height: 100 });
    receipt.setAttribute('data-closing', 'shrink');
    overlay.layer.append(receipt);
    const ghost = document.createElement('img');
    ghost.className = 'cv-ghost';
    place(ghost, { x: 300, y: 300, width: 40, height: 40 });
    overlay.passive.append(ghost);
    setTimeout(() => receipt.remove(), 40);
    const ready = overlay.hideForShot();
    // Not yet: the receipt is still fading out.
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(false);
    await ready;
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(true);
    expect(receipt.isConnected).toBe(false);
    // The flight that would not end in time lands at once rather than come back after the capture.
    expect(ghost.isConnected).toBe(false);
    overlay.showAfterShot();
  });

  it('hides all of it when asked for no rectangle, as before', async () => {
    const el = cardAt({ x: 10, y: 10, width: 100, height: 100 });
    overlay.layer.append(el);
    await overlay.hideForShot();
    expect(el.dataset.shot).toBeUndefined();
    expect(overlay.layer.hasAttribute('data-shooting')).toBe(true);
    overlay.showAfterShot();
  });
});

describe('a screenshot keeps our UI out of every saved picture', () => {
  const sent: Record<string, any>[] = [];
  const avoided: (Rect[] | undefined)[] = [];
  let full: Record<string, unknown> = { ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 };
  const options = {
    hide: async (avoid?: Rect[]) => {
      avoided.push(avoid);
    },
    show: () => undefined,
  };

  beforeEach(() => {
    sent.length = 0;
    avoided.length = 0;
    full = { ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 };
    vi.stubGlobal('chrome', {
      runtime: {
        id: 'test',
        sendMessage: (message: Record<string, any>) => {
          sent.push(message);
          if (message.type === 'shot:single') return Promise.resolve({ ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1, ...(message.view ? { screenshot: 'data:image/png;base64,VIEW' } : {}) });
          if (message.type === 'shot:view') return Promise.resolve({ ok: true, screenshot: 'data:image/png;base64,WINDOW', bytes: 2 });
          if (message.type === 'shot:full') return Promise.resolve(full);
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

  it('a part that fits: one capture is the preview and screenshot.png, and as that is the whole window, all of our UI leaves it', async () => {
    const shot = await screenshotElement(part(), options);
    const single = sent.find((m) => m.type === 'shot:single')!;
    expect(sent.filter((m) => m.type.startsWith('shot:'))).toHaveLength(1);
    expect(avoided).toEqual([undefined]);
    expect(single.view).toBe(true);
    expect(single.hold).toBeUndefined();
    expect(shot.ok && shot.screenshot).toBe('data:image/png;base64,VIEW');
  });

  it('a part under a fixed header: screenshot.png is taken with all of our UI out of the window, the preview with only the part left', async () => {
    const el = part();
    const header = document.createElement('header');
    header.style.position = 'fixed';
    header.style.opacity = '1';
    place(header, { x: 0, y: 0, width: innerWidth, height: 60 });
    document.body.append(header);
    const shot = await screenshotElement(el, options);
    expect(sent.map((m) => m.type).filter((t) => t.startsWith('shot:'))).toEqual(['shot:view', 'shot:single']);
    expect(sent[0]!.hold).toBeUndefined();
    // No rectangle: the whole window is in the picture, so all of our UI leaves it.
    expect(avoided[0]).toBeUndefined();
    expect(avoided[1]).toEqual([sent[1]!.clip]);
    expect(shot.ok && shot.screenshot).toBe('data:image/png;base64,WINDOW');
  });

  it('with the window picture taken before, takes only the preview', async () => {
    const box = { x: 40, y: 40, width: 400, height: 200, scrollX: 0, scrollY: 0, viewportWidth: innerWidth, viewportHeight: innerHeight };
    const shot = await screenshotElement(part(), options, { screenshot: 'data:image/png;base64,BEFORE', bytes: 6, box });
    const single = sent.find((m) => m.type === 'shot:single')!;
    expect(sent.filter((m) => m.type.startsWith('shot:'))).toHaveLength(1);
    expect(single.view).toBeFalsy();
    expect(avoided).toEqual([[single.clip]]);
    expect(shot.ok && shot.screenshot).toBe('data:image/png;base64,BEFORE');
    expect(shot.ok && shot.box).toEqual(box);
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
