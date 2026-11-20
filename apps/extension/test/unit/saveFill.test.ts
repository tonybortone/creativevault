// @vitest-environment happy-dom
// The save fill: one bar from 0 to 100 percent that takes at least FILL.min,
// fast at first and gentle at the end, never full before the save has landed,
// then the success moment and the receipt. Errors stop it; reduced motion
// shows saving, then saved.

import { FILL, ProgressCard, creep, fillAt, finishMs, fullAt } from '../../src/content/ui/progress';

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
});
