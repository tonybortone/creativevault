// Area capture's rectangle (extension-popup-area-recording 3): drawing, the handles,
// scrolling at the edge, and the clip Chrome is sent at each browser zoom.

import { MIN_AREA, adjust, areaLabel, bigEnough, clampTo, contains, cutTo, edgeScroll, fromPoints, handleAt, intersect, rounded, toClient, toPage } from '../../src/content/area';
import { captureScale, scaleRect } from '../../src/shared/crop';

const r = { x: 100, y: 200, width: 520, height: 150 };

describe('drawing', () => {
  it('is the rectangle between the two corners, whichever way the drag went', () => {
    expect(fromPoints({ x: 100, y: 200 }, { x: 620, y: 350 })).toEqual(r);
    expect(fromPoints({ x: 620, y: 350 }, { x: 100, y: 200 })).toEqual(r);
    expect(areaLabel(r)).toBe('Area · 520 × 150');
  });

  it('is at least 24 × 24', () => {
    expect(MIN_AREA).toBe(24);
    expect(bigEnough({ x: 0, y: 0, width: 24, height: 24 })).toBe(true);
    expect(bigEnough({ x: 0, y: 0, width: 23, height: 400 })).toBe(false);
  });

  it('keeps page coordinates while the page scrolls', () => {
    const scroll = { x: 0, y: 800 };
    expect(toPage({ x: 100, y: 50 }, scroll)).toEqual({ x: 100, y: 850 });
    expect(toClient({ x: 100, y: 850, width: 10, height: 10 }, scroll)).toEqual({ x: 100, y: 50, width: 10, height: 10 });
  });
});

describe('handles', () => {
  it('finds the four corners, the four edges and the inside', () => {
    expect(handleAt(r, { x: 100, y: 200 })).toBe('nw');
    expect(handleAt(r, { x: 620, y: 200 })).toBe('ne');
    expect(handleAt(r, { x: 620, y: 350 })).toBe('se');
    expect(handleAt(r, { x: 100, y: 350 })).toBe('sw');
    expect(handleAt(r, { x: 300, y: 202 })).toBe('n');
    expect(handleAt(r, { x: 300, y: 347 })).toBe('s');
    expect(handleAt(r, { x: 104, y: 260 })).toBe('w');
    expect(handleAt(r, { x: 616, y: 260 })).toBe('e');
    expect(handleAt(r, { x: 300, y: 260 })).toBe('move');
    expect(handleAt(r, { x: 50, y: 260 })).toBeNull();
  });

  it('resizes from each handle and stops at the minimum instead of crossing over', () => {
    expect(adjust(r, 'se', 30, 20)).toEqual({ x: 100, y: 200, width: 550, height: 170 });
    expect(adjust(r, 'nw', -10, -5)).toEqual({ x: 90, y: 195, width: 530, height: 155 });
    expect(adjust(r, 'e', -1000, 0)).toEqual({ x: 100, y: 200, width: 24, height: 150 });
    expect(adjust(r, 'n', 0, 1000)).toEqual({ x: 100, y: 326, width: 520, height: 24 });
    expect(adjust(r, 'move', 15, -40)).toEqual({ x: 115, y: 160, width: 520, height: 150 });
  });

  it('stays inside the document', () => {
    expect(clampTo({ x: -20, y: -5, width: 100, height: 100 }, { width: 1280, height: 4000 })).toEqual({ x: 0, y: 0, width: 100, height: 100 });
    expect(clampTo({ x: 1250, y: 3990, width: 100, height: 100 }, { width: 1280, height: 4000 })).toEqual({ x: 1180, y: 3900, width: 100, height: 100 });
    expect(rounded({ x: 10.4, y: 20.6, width: 99.8, height: 50.2 })).toEqual({ x: 10, y: 21, width: 100, height: 50 });
  });
});

describe('drawing or resizing past an edge', () => {
  const doc = { width: 1265, height: 4000 };
  it('cuts the rectangle at the edge, so the far side stays where the drag started', () => {
    // Past the left edge, and past the top at the page top.
    expect(cutTo({ x: -80, y: -30, width: 580, height: 330 }, doc)).toEqual({ x: 0, y: 0, width: 500, height: 300 });
    // Past the right edge and past the bottom at the page end.
    expect(cutTo({ x: 1000, y: 3800, width: 400, height: 300 }, doc)).toEqual({ x: 1000, y: 3800, width: 265, height: 200 });
    // Inside: unchanged.
    expect(cutTo({ x: 10, y: 20, width: 30, height: 40 }, doc)).toEqual({ x: 10, y: 20, width: 30, height: 40 });
  });

  it('never leaves less than nothing when the drag is wholly outside', () => {
    expect(cutTo({ x: -200, y: 10, width: 100, height: 50 }, doc)).toEqual({ x: 0, y: 10, width: 0, height: 50 });
  });
});

describe('scrolling while drawing', () => {
  it('scrolls near the top and bottom edges, faster closer in, and not elsewhere', () => {
    expect(edgeScroll(400, 800)).toBe(0);
    expect(edgeScroll(0, 800)).toBe(-24);
    expect(edgeScroll(16, 800)).toBe(-12);
    expect(edgeScroll(799, 800)).toBe(24);
    expect(edgeScroll(784, 800)).toBe(12);
  });
});

describe('what is in the area', () => {
  it('knows which elements hold it and which part of an element is inside', () => {
    expect(contains({ x: 0, y: 0, width: 1280, height: 4000 }, r)).toBe(true);
    expect(contains({ x: 110, y: 0, width: 600, height: 4000 }, r)).toBe(false);
    expect(intersect({ x: 0, y: 300, width: 200, height: 200 }, r)).toEqual({ x: 100, y: 300, width: 100, height: 50 });
    expect(intersect({ x: 0, y: 0, width: 50, height: 50 }, r)).toBeNull();
  });
});

describe('the clip Chrome gets, at each browser zoom', () => {
  // The area is in CSS pixels; Chrome's full size capture takes device independent pixels.
  for (const zoom of [0.9, 1.1, 1.25, 1.5]) {
    it(`at ${Math.round(zoom * 100)} %`, () => {
      const clip = scaleRect(r, zoom);
      expect(clip.x).toBeCloseTo(100 * zoom, 6);
      expect(clip.y).toBeCloseTo(200 * zoom, 6);
      expect(clip.width).toBeCloseTo(520 * zoom, 6);
      expect(clip.height).toBeCloseTo(150 * zoom, 6);
      // A 2x screen: the picture is the area at the page's own ratio, 2 × zoom.
      expect(captureScale(r, 2 * zoom, 16000)).toBe(1);
      expect(captureScale({ ...r, height: 12000 }, 2 * zoom, 16000)).toBeCloseTo(16000 / (12000 * 2 * zoom), 6);
    });
  }
});
