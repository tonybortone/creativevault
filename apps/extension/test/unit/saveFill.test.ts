// @vitest-environment happy-dom
// The save fill: one bar from 0 to 100 percent that takes at least FILL.min,
// fast at first and gentle at the end, never full before the save has landed,
// then the success moment and the receipt. Errors stop it; reduced motion
// shows saving, then saved.

import { FILL, ProgressCard, creep, easeOut, fillAt, finishMs, fullAt, partShare } from '../../src/content/ui/progress';
import { Overlay } from '../../src/content/ui/overlay';

const receipt = { space: 'Inspiration', parts: ['Code'], swatches: [] };

function reducedMotion(on: boolean) {
  window.matchMedia = ((q: string) => ({ matches: on && q.includes('reduce'), media: q, addEventListener() {}, removeEventListener() {} })) as unknown as typeof window.matchMedia;
}

describe('the fill curve', () => {
  it('creeps toward the cap and never reaches it while the save runs', () => {
    let last = -1;
    for (let t = 0; t <= 20_000; t += 50) {
      const v = fillAt(t, null);
      expect(v).toBeGreaterThanOrEqual(last);
      expect(v).toBeLessThan(FILL.cap);
      last = v;
    }
    // Fast at first: more in the first 200 ms than in the next 200.
    expect(creep(200) - creep(0)).toBeGreaterThan(creep(400) - creep(200));
  });

  it('a fast save still takes at least FILL.min, and the bar is full exactly then', () => {
    expect(fullAt(100)).toBe(FILL.min);
    expect(fillAt(FILL.min - 1, 100)).toBeLessThan(100);
    expect(fillAt(FILL.min, 100)).toBe(100);
    expect(fillAt(FILL.min + 500, 100)).toBe(100);
  });

  it('a slow save finishes in FILL.finish once it lands, from where the bar was', () => {
    expect(finishMs(4000)).toBe(FILL.finish);
    expect(fullAt(4000)).toBe(4000 + FILL.finish);
    expect(fillAt(4000, 4000)).toBeCloseTo(creep(4000));
    expect(fillAt(3999, 4000)).toBeLessThan(FILL.cap);
  });

  it('is continuous and never falls back when the save lands, and eases out at the end', () => {
    for (const doneAt of [0, 80, 400, 1100, 2500]) {
      let last = -1;
      for (let t = 0; t <= fullAt(doneAt) + 100; t += 5) {
        const v = fillAt(t, doneAt);
        expect(v).toBeGreaterThanOrEqual(last - 1e-9);
        if (last >= 0) expect(v - last).toBeLessThan(6);
        last = v;
      }
      const end = fullAt(doneAt);
      // Gentle finish: the last 10 percent of the time moves the bar less than the first 10 percent after landing.
      const d = finishMs(doneAt) / 10;
      expect(fillAt(end, doneAt) - fillAt(end - d, doneAt)).toBeLessThan(fillAt(doneAt + d, doneAt) - fillAt(doneAt, doneAt));
    }
  });
});

describe('the finish', () => {
  it('keeps moving to the end instead of sitting just short of full', () => {
    expect(easeOut(0)).toBe(0);
    expect(easeOut(1)).toBe(1);
    // Still moving as it arrives: the last 2 % of the time moves the bar at least FILL.endSpeed of its average.
    expect((easeOut(1) - easeOut(0.98)) / 0.02).toBeGreaterThanOrEqual(FILL.endSpeed - 1e-9);
    // For a fast save, the bar spends under 150 ms between 95 and 100 percent.
    let at95 = 0;
    for (let t = 0; t <= FILL.min; t++) if (fillAt(t, 0) < 95) at95 = t;
    expect(FILL.min - at95).toBeLessThan(150);
    expect(FILL.success).toBeLessThanOrEqual(400);
  });

  it('ticks part i of n at its share of the bar', () => {
    expect([0, 1, 2].map((i) => partShare(i, 3))).toEqual([25, 50, 75]);
    expect(partShare(0, 1)).toBe(50);
  });
});

describe('the progress card', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'requestAnimationFrame', 'cancelAnimationFrame', 'performance'] });
    reducedMotion(false);
    document.body.replaceChildren();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  const value = (card: ProgressCard) => Number(card.el.querySelector('[role="progressbar"]')!.getAttribute('aria-valuenow'));

  it('fills on time, shows the success moment, then becomes the receipt; data-state stays saving until then', async () => {
    const card = new ProgressCard([{ id: 'part', kind: 'section', label: 'Hero' }], () => undefined);
    card.mountAfter(document.body, 0);
    expect(card.el.getAttribute('data-state')).toBe('saving');
    expect(value(card)).toBe(0);
    // The bar is one element moved by transform alone, and no number is shown.
    const fill = card.el.querySelector<HTMLElement>('.cv-meter-fill')!;
    vi.advanceTimersByTime(300);
    expect(value(card)).toBeGreaterThan(0);
    expect(fill.style.transform).toMatch(/^translateX\(-\d/);
    expect(card.el.textContent).not.toMatch(/\d+ ?%/);
    // The save lands at 300 ms: the bar keeps going to full at FILL.min.
    const landed = card.saved(receipt);
    vi.advanceTimersByTime(FILL.min - 300 - 20);
    expect(value(card)).toBeLessThan(100);
    expect(card.el.hasAttribute('data-fill')).toBe(false);
    vi.advanceTimersByTime(40);
    expect(value(card)).toBe(100);
    expect(card.el.getAttribute('data-fill')).toBe('full');
    expect(card.el.querySelector('.cv-headline')!.textContent).toBe('Saved');
    expect(card.el.getAttribute('data-state')).toBe('saving');
    vi.advanceTimersByTime(FILL.success);
    await expect(landed).resolves.toBeNull();
    expect(card.el.getAttribute('data-state')).toBe('saved');
    expect(card.el.hasAttribute('data-fill')).toBe(false);
    expect(card.el.querySelector('.cv-headline')!.textContent).toBe('Saved to Inspiration');
  });

  it('a card held until the save has its pictures comes on screen only when the save says so', () => {
    const card = new ProgressCard([], () => undefined);
    card.mountLater(document.body);
    vi.advanceTimersByTime(5000);
    expect(card.mounted).toBe(false);
    card.mountNow();
    expect(card.mounted).toBe(true);
  });

  it('a save that lands before the card shows still fills from 0, for FILL.min', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 300);
    const landed = card.saved(receipt);
    expect(card.mounted).toBe(true);
    expect(value(card)).toBe(0);
    vi.advanceTimersByTime(FILL.min - 10);
    expect(card.el.getAttribute('data-state')).toBe('saving');
    vi.advanceTimersByTime(10 + FILL.success);
    await landed;
    expect(card.el.getAttribute('data-state')).toBe('saved');
  });

  it('a slow save creeps below the cap and completes when done', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    vi.advanceTimersByTime(10_000);
    expect(value(card)).toBeLessThan(FILL.cap);
    expect(value(card)).toBeGreaterThan(80);
    const landed = card.saved(receipt);
    vi.advanceTimersByTime(FILL.finish);
    expect(value(card)).toBe(100);
    vi.advanceTimersByTime(FILL.success);
    await landed;
    expect(card.el.getAttribute('data-state')).toBe('saved');
  });

  it('an error stops the fill and shows the error state', () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    vi.advanceTimersByTime(400);
    card.error('Couldn’t capture this part', 'Try a smaller part.');
    expect(card.el.getAttribute('data-state')).toBe('error');
    expect(card.el.querySelector('[role="progressbar"]')).toBeNull();
    expect(card.saving).toBe(false);
  });

  it('a card taken away meanwhile never shows its receipt', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    const landed = card.saved(receipt);
    card.el.setAttribute('data-closing', 'shrink');
    vi.advanceTimersByTime(FILL.min + FILL.success);
    await expect(landed).resolves.toBeNull();
    expect(card.el.getAttribute('data-state')).toBe('saving');
  });

  it('a card with more parts goes on from where the bar was, in the same place', () => {
    const first = new ProgressCard([], () => undefined);
    first.mountAfter(document.body, 0);
    vi.advanceTimersByTime(500);
    const at = value(first);
    const next = new ProgressCard([{ id: 'fonts', kind: 'fonts', label: 'Fonts' }], () => undefined);
    next.continueFrom(first, document.body, 300);
    expect(first.mounted).toBe(false);
    expect(next.mounted).toBe(true);
    expect(next.el.hasAttribute('data-instant')).toBe(true);
    vi.advanceTimersByTime(16);
    expect(value(next)).toBeGreaterThanOrEqual(at);
  });

  it('under reduced motion the bar follows the save and the receipt shows at once', async () => {
    reducedMotion(true);
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    vi.advanceTimersByTime(2000);
    expect(value(card)).toBe(0);
    card.setProgress(40);
    expect(value(card)).toBe(40);
    const landed = card.saved(receipt);
    expect(card.el.getAttribute('data-state')).toBe('saved');
    await landed;
  });

  const ticked = (card: ProgressCard) => [...card.el.querySelectorAll('.cv-part')].map((li) => li.hasAttribute('data-done'));
  const threeParts = () =>
    new ProgressCard(
      [
        { id: 'part', kind: 'section', label: 'Hero' },
        { id: 'fonts', kind: 'fonts', label: 'Fonts' },
        { id: 'colours', kind: 'colours', label: 'Colours' },
      ],
      () => undefined,
    );

  it('a fast save ticks its rows as the bar passes them, never all at once at the start', async () => {
    const card = threeParts();
    card.mountAfter(document.body, 300);
    // Every part is in before the card shows.
    card.partDone('part');
    card.partDone('fonts');
    card.partDone('colours');
    const landed = card.saved(receipt);
    expect(ticked(card)).toEqual([false, false, false]);
    const seen: boolean[][] = [];
    for (let t = 0; t < FILL.min; t += 20) {
      vi.advanceTimersByTime(20);
      const v = value(card);
      const rows = ticked(card);
      // A row is ticked only once the bar has passed its share.
      rows.forEach((done, i) => expect(done, `row ${i} at ${v}`).toBe(v >= partShare(i, 3)));
      seen.push(rows);
    }
    // They tick one after another, top to bottom, and all before the bar turns green.
    expect(seen.some((r) => r.join() === 'true,false,false')).toBe(true);
    expect(seen.some((r) => r.join() === 'true,true,false')).toBe(true);
    vi.advanceTimersByTime(40);
    expect(card.el.getAttribute('data-fill')).toBe('full');
    expect(ticked(card)).toEqual([true, true, true]);
    vi.advanceTimersByTime(FILL.success);
    await landed;
  });

  it('a slow save ticks a row as it lands once the bar is past its share', () => {
    const card = threeParts();
    card.mountAfter(document.body, 0);
    vi.advanceTimersByTime(3000);
    expect(value(card)).toBeGreaterThan(75);
    card.partDone('fonts');
    expect(ticked(card)).toEqual([false, true, false]);
  });

  it('Esc or Done after the save landed keeps the card out of the fade and hurries it to the receipt', async () => {
    const overlay = new Overlay();
    overlay.mount();
    const card = new ProgressCard([{ id: 'part', kind: 'section', label: 'Hero' }], () => undefined);
    card.mountAfter(overlay.layer, 0);
    vi.advanceTimersByTime(100);
    const landed = card.saved({ ...receipt, thumb: { kind: 'image', src: 'data:image/png;base64,iVBORw0KGgo=' } });
    expect(card.pending).toBe(true);
    expect(card.el.hasAttribute('data-landed')).toBe(true);
    // What stop() does: everything else fades; this card stays and hurries.
    const other = overlay.layer.appendChild(document.createElement('div'));
    card.hurry();
    overlay.fadeAway(() => true, card.el);
    vi.advanceTimersByTime(FILL.hurry);
    expect(value(card)).toBe(100);
    expect(card.el.getAttribute('data-fill')).toBe('full');
    vi.advanceTimersByTime(FILL.hurrySuccess);
    const thumb = await landed;
    expect(thumb?.querySelector('img')).not.toBeNull();
    expect(card.el.isConnected).toBe(true);
    expect(other.isConnected).toBe(false);
    expect(card.el.getAttribute('data-state')).toBe('saved');
    expect(card.el.querySelector('.cv-headline')!.textContent).toBe('Saved to Inspiration');
    expect(card.pending).toBe(false);
    // Well before the full fill would have ended.
    expect(100 + FILL.hurry + FILL.hurrySuccess).toBeLessThan(FILL.min);
    overlay.unmount();
  });

  it('Esc during the success moment shortens it', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    const landed = card.saved(receipt);
    vi.advanceTimersByTime(FILL.min);
    expect(card.el.getAttribute('data-fill')).toBe('full');
    card.hurry();
    vi.advanceTimersByTime(FILL.hurrySuccess);
    await landed;
    expect(card.el.getAttribute('data-state')).toBe('saved');
  });

  it('stays quiet for screen readers while it fills, speaks as the receipt, and an error is an alert', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    expect(card.el.getAttribute('role')).toBe('status');
    expect(card.el.getAttribute('aria-live')).toBe('off');
    const landed = card.saved(receipt);
    vi.advanceTimersByTime(FILL.min);
    // The interim Saved is visual only.
    expect(card.el.getAttribute('aria-live')).toBe('off');
    vi.advanceTimersByTime(FILL.success);
    await landed;
    vi.advanceTimersByTime(100);
    expect(card.el.getAttribute('aria-live')).toBe('polite');

    const failed = new ProgressCard([], () => undefined);
    failed.mountAfter(document.body, 0);
    failed.error('Couldn’t save', 'Try again.');
    expect(failed.el.getAttribute('role')).toBe('alert');
    expect(failed.el.hasAttribute('aria-live')).toBe(false);
  });

  it('a thumbnail the preview will fly into stays empty until it lands', async () => {
    const card = new ProgressCard([], () => undefined);
    card.mountAfter(document.body, 0);
    const landed = card.saved({ ...receipt, landing: true, thumb: { kind: 'image', src: 'data:image/png;base64,iVBORw0KGgo=' } });
    vi.advanceTimersByTime(FILL.min + FILL.success);
    const thumb = await landed;
    expect(thumb!.hasAttribute('data-landing')).toBe(true);
  });

  it('moves the fill by whole device pixels', () => {
    const dpr = window.devicePixelRatio;
    Object.defineProperty(window, 'devicePixelRatio', { value: 2, configurable: true });
    const card = new ProgressCard([], () => undefined);
    const meter = card.el.querySelector<HTMLElement>('[role="progressbar"]')!;
    Object.defineProperty(meter, 'clientWidth', { value: 277 });
    card.mountAfter(document.body, 0);
    const fill = card.el.querySelector<HTMLElement>('.cv-meter-fill')!;
    for (let i = 0; i < 40; i++) {
      vi.advanceTimersByTime(37);
      const px = Number(/^translateX\((-?[\d.]+)px\)$/.exec(fill.style.transform)?.[1]);
      expect(Number.isInteger(px * 2), fill.style.transform).toBe(true);
    }
    Object.defineProperty(window, 'devicePixelRatio', { value: dpr, configurable: true });
  });
});
