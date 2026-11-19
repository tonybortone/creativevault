// @vitest-environment happy-dom
// The picture of an Area: never a classic scrollbar's grey strip, and in an
// area taller than the window, a sticky table head or sidebar inside it is
// drawn once where it sits, instead of leaving a blank gap.

import { screenshotArea, stuckOffset } from '../../src/content/screenshot';

type Box = { x: number; y: number; width: number; height: number };
const sent: Record<string, unknown>[] = [];
/** What the page looked like when Chrome drew the tall area. */
let atCapture: (() => void) | null = null;

const rectOf = (b: Box) => ({ ...b, left: b.x, top: b.y, right: b.x + b.width, bottom: b.y + b.height, toJSON: () => ({}) }) as DOMRect;
const options = { hide: async () => undefined, show: () => undefined };

beforeEach(() => {
  sent.length = 0;
  atCapture = null;
  vi.stubGlobal('chrome', {
    runtime: {
      id: 'test',
      sendMessage: (message: Record<string, unknown>) => {
        sent.push(message);
        if (message.type === 'shot:full') atCapture?.();
        if (message.type === 'shot:single' || message.type === 'shot:full') return Promise.resolve({ ok: true, preview: 'data:image/webp;base64,AA', width: 1, height: 1, bytes: 1 });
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
  delete (document.documentElement as { clientWidth?: number }).clientWidth;
  delete (document.documentElement as { scrollHeight?: number }).scrollHeight;
});

describe('an Area at the window’s right edge, with a classic scrollbar', () => {
  it('is cut at the page’s edge, so the scrollbar never shows in its picture', async () => {
    Object.defineProperty(document.documentElement, 'clientWidth', { value: innerWidth - 15, configurable: true });
    const shot = await screenshotArea({ x: innerWidth - 300, y: 100, width: 300, height: 200 }, options);
    const single = sent.find((m) => m.type === 'shot:single') as { clip: Box } | undefined;
    expect(single?.clip.width).toBe(285);
    expect(single!.clip.x + single!.clip.width).toBeLessThanOrEqual(innerWidth - 15);
    expect(shot.ok && shot.box?.width).toBe(285);
  });
});

describe('an Area taller than the window', () => {
  it('keeps a sticky table head inside it once, where it sits, and leaves out the site’s header and fixed bars', async () => {
    Object.defineProperty(document.documentElement, 'scrollHeight', { value: 6000, configurable: true });
    document.body.innerHTML = `
      <header id="site" style="position: sticky; top: 0">Site</header>
      <div id="chat" style="position: fixed; bottom: 0">Chat</div>
      <table><thead id="head" style="position: sticky; top: 0"><tr><th>Name</th></tr></thead></table>`;
    // Where each sits in the page, and where its sticky place puts it at this scroll.
    const natural: Record<string, Box> = {
      site: { x: 0, y: 0, width: 800, height: 64 },
      chat: { x: 600, y: 0, width: 200, height: 60 },
      head: { x: 0, y: 1400, width: 800, height: 40 },
    };
    for (const [id, box] of Object.entries(natural)) {
      const el = document.getElementById(id)!;
      el.getBoundingClientRect = () => {
        const sticky = el.style.position !== 'relative' && id !== 'chat';
        const y = sticky ? Math.max(box.y, window.scrollY) : id === 'chat' ? window.scrollY + innerHeight - box.height : box.y;
        return rectOf({ ...box, y: y - window.scrollY });
      };
    }
    let seen: Record<string, { visibility: string; position: string }> = {};
    atCapture = () => {
      seen = Object.fromEntries(Object.keys(natural).map((id) => {
        const el = document.getElementById(id)!;
        return [id, { visibility: el.style.visibility, position: el.style.position }];
      }));
    };
    const area = { x: 0, y: 1000, width: 800, height: 3000 };
    const shot = await screenshotArea(area, options);
    expect(shot.ok).toBe(true);
    // The table head is in the picture once, held where it sits in the area.
    expect(seen.head).toEqual({ visibility: '', position: 'relative' });
    // The site's header lives above the area, and the chat bar is fixed: neither is drawn into it.
    expect(seen.site?.visibility).toBe('hidden');
    expect(seen.chat?.visibility).toBe('hidden');
    // And all is as it was afterwards.
    for (const id of Object.keys(natural)) {
      const el = document.getElementById(id)!;
      expect(el.style.visibility).toBe('');
      expect(el.style.position).toBe(id === 'chat' ? 'fixed' : 'sticky');
      expect(el.style.top).toBe(id === 'chat' ? '' : '0px');
    }
  });

  it('keeps a bottom sticky bar inside it at its own place, not stuck at the bottom of the first window', async () => {
    Object.defineProperty(document.documentElement, 'scrollHeight', { value: 6000, configurable: true });
    document.body.innerHTML = `<form><div id="bar" style="position: sticky; bottom: 0">Send</div></form>`;
    const place = { x: 0, y: 2900, width: 800, height: 60 };
    const el = document.getElementById('bar')!;
    el.getBoundingClientRect = () => {
      // Sticky, it sits at the window's bottom while its place is below it.
      const stuck = el.style.position !== 'relative';
      const offset = stuck ? 0 : parseFloat(el.style.top || '0') || 0;
      const y = stuck ? Math.min(place.y, window.scrollY + innerHeight - place.height) : place.y + offset;
      return rectOf({ ...place, y: y - window.scrollY });
    };
    let seen: { position: string; top: string; y: number } | null = null;
    atCapture = () => {
      seen = { position: el.style.position, top: el.style.top, y: el.getBoundingClientRect().y + window.scrollY };
    };
    const shot = await screenshotArea({ x: 0, y: 1000, width: 800, height: 3000 }, options);
    expect(shot.ok).toBe(true);
    // A window as tall as the area holds its place: drawn there once, no gap and nothing over the form.
    expect(seen).toEqual({ position: 'relative', top: '0px', y: 2900 });
    expect(el.style.position).toBe('sticky');
    expect(el.style.bottom).toBe('0px');
  });
});

describe('where a sticky element sits in a window as tall as the area', () => {
  const area = { x: 0, y: 1000, width: 800, height: 3000 };
  it('stuck by its top, where the page at the area puts it', () => {
    expect(stuckOffset(120, { x: 0, y: 900, width: 800, height: 40 }, area, NaN)).toBe(120);
  });
  it('stuck by its bottom with its place past the area, pulled up only to the area’s bottom', () => {
    expect(stuckOffset(-2200, { x: 0, y: 3950, width: 800, height: 60 }, area, 0)).toBe(-10);
  });
});
