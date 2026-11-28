// @vitest-environment happy-dom
// A page that moves while a capture waits its turn. Chrome takes at most two
// pictures a second, so a capture can wait half a second, and our UI takes a
// few frames to leave it; a feed may scroll in that time (the person's
// wheel, posts loading above). The crop is measured when the picture is
// taken, never before the wait, so the preview is the part and not what
// slid under its old place: a Motion save on x.com once got the post below
// the video, 238 px lower.

import { screenshotArea, screenshotElement } from '../../src/content/screenshot';
import type { Rect } from '../../src/shared/messages';

type Box = { x: number; y: number; width: number; height: number };
const rectOf = (b: Box) => ({ ...b, left: b.x, top: b.y, right: b.x + b.width, bottom: b.y + b.height, toJSON: () => ({}) }) as DOMRect;

const sent: Record<string, any>[] = [];
/** Runs as our UI leaves the window for a capture: the page may move meanwhile. */
let duringHide: () => void = () => undefined;
/** Runs while Chrome takes the picture. */
let duringCapture: () => void = () => undefined;
const options = {
  hide: async (_avoid?: Rect[]) => {
    duringHide();
  },
  show: () => undefined,
};

beforeEach(() => {
  sent.length = 0;
  duringHide = () => undefined;
  duringCapture = () => undefined;
  vi.stubGlobal('chrome', {
    runtime: {
      id: 'test',
      sendMessage: (message: Record<string, any>) => {
        sent.push({ ...message, scrollY: window.scrollY });
        if (message.type === 'shot:single' || message.type === 'shot:view') duringCapture();
        if (message.type === 'shot:single') return Promise.resolve({ ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1, ...(message.view ? { screenshot: 'data:image/png;base64,VIEW' } : {}) });
        if (message.type === 'shot:view') return Promise.resolve({ ok: true, screenshot: 'data:image/png;base64,WINDOW', bytes: 2 });
        return Promise.resolve({ ok: true });
      },
    },
  });
  vi.stubGlobal('requestAnimationFrame', (fn: FrameRequestCallback) => setTimeout(() => fn(performance.now()), 0) as unknown as number);
  Object.defineProperty(document.documentElement, 'scrollHeight', { value: 20000, configurable: true });
  document.body.replaceChildren();
  window.scrollTo(0, 3646);
});

afterEach(() => {
  vi.unstubAllGlobals();
  delete (document.documentElement as { scrollHeight?: number }).scrollHeight;
});

/** A video in a feed, at a place in the page: where the window shows it follows the scroll. */
const videoAt = (page: Box) => {
  const el = document.createElement('div');
  document.body.append(el);
  el.getBoundingClientRect = () => rectOf({ ...page, y: page.y - window.scrollY });
  return el;
};

const singles = () => sent.filter((m) => m.type === 'shot:single');

describe('a part, when the page scrolls while the capture waits', () => {
  it('crops where the part is when the picture is taken, not where it was before the wait', async () => {
    const el = videoAt({ x: 228, y: 3646 + 352, width: 518, height: 292 });
    duringHide = () => {
      if (window.scrollY === 3646) window.scrollTo(0, 3646 + 238);
    };
    const shot = await screenshotElement(el, options);
    expect(shot.ok).toBe(true);
    const single = singles().at(-1)!;
    // Taken at the new scroll, cut where the part now shows, 352 minus 238.
    expect(single.scrollY).toBe(3646 + 238);
    expect(single.clip).toEqual({ x: 228, y: 114, width: 518, height: 292 });
    // And the box on screenshot.png is where the part is on that same picture.
    expect(shot.ok && shot.box).toMatchObject({ x: 228, y: 114, scrollY: 3646 + 238 });
  });

  it('under a fixed header: the preview is cut where the part is at its own capture', async () => {
    const el = videoAt({ x: 228, y: 3646 + 352, width: 518, height: 292 });
    const layer = document.createElement('div');
    layer.style.position = 'fixed';
    layer.style.opacity = '1';
    layer.getBoundingClientRect = () => rectOf({ x: 0, y: 0, width: innerWidth, height: innerHeight });
    document.body.append(layer);
    let hides = 0;
    // The window picture is taken first; the page moves before the preview's capture.
    duringHide = () => {
      hides++;
      if (hides === 2) window.scrollTo(0, 3646 + 238);
    };
    const shot = await screenshotElement(el, options);
    expect(shot.ok).toBe(true);
    const single = singles().at(-1)!;
    expect(single.scrollY).toBe(3646 + 238);
    expect(single.clip).toEqual({ x: 228, y: 114, width: 518, height: 292 });
  });

  it('under a fixed header: the box on screenshot.png marks the part where that window picture shows it', async () => {
    const el = videoAt({ x: 228, y: 3646 + 352, width: 518, height: 292 });
    const layer = document.createElement('div');
    layer.style.position = 'fixed';
    layer.style.opacity = '1';
    layer.getBoundingClientRect = () => rectOf({ x: 0, y: 0, width: innerWidth, height: innerHeight });
    document.body.append(layer);
    let hides = 0;
    // The page moves while the window picture waits its turn.
    duringHide = () => {
      hides++;
      if (hides === 1) window.scrollTo(0, 3646 + 238);
    };
    const shot = await screenshotElement(el, options);
    expect(shot.ok).toBe(true);
    const view = sent.filter((m) => m.type === 'shot:view').at(-1)!;
    expect(view.scrollY).toBe(3646 + 238);
    expect(shot.ok && shot.box).toMatchObject({ x: 228, y: 114, scrollY: 3646 + 238 });
  });

  it('takes the picture again when the page moved while Chrome took it', async () => {
    const el = videoAt({ x: 228, y: 3646 + 352, width: 518, height: 292 });
    let captures = 0;
    duringCapture = () => {
      captures++;
      if (captures === 1) window.scrollTo(0, 3646 + 238);
    };
    const shot = await screenshotElement(el, options);
    expect(shot.ok).toBe(true);
    expect(singles()).toHaveLength(2);
    expect(singles()[1]!.clip).toEqual({ x: 228, y: 114, width: 518, height: 292 });
    expect(shot.ok && shot.box).toMatchObject({ y: 114, scrollY: 3646 + 238 });
  });
});

describe('an Area, when the page scrolls while the capture waits', () => {
  it('is put back in view and cut where it is when the picture is taken', async () => {
    const area = { x: 228, y: 3646 + 352, width: 518, height: 292 };
    duringHide = () => {
      if (window.scrollY === 3646) window.scrollTo(0, 3646 + 238);
    };
    const shot = await screenshotArea(area, options);
    expect(shot.ok).toBe(true);
    const single = singles().at(-1)!;
    // The area is in page coordinates: at the scroll of the capture, it shows here.
    expect(single.clip).toEqual({ x: area.x - window.scrollX, y: area.y - single.scrollY, width: 518, height: 292 });
    expect(single.clip.y).toBeGreaterThanOrEqual(0);
  });
});
