// Crop and scale rules for previews: the element alone, its shadow, sharp.

import {
  bestSrcsetCandidate,
  centredClip,
  symmetric,
  cornerRadii,
  expandRect,
  iconRenderSize,
  noInsets,
  overlaps,
  parseSrcset,
  PREVIEW_MAX_SIDE,
  previewSize,
  shadowExtents,
} from '../../src/shared/crop';

describe('shadow reach', () => {
  it('is nothing without a shadow', () => {
    expect(noInsets(shadowExtents('none'))).toBe(true);
    expect(noInsets(shadowExtents(''))).toBe(true);
    expect(noInsets(shadowExtents(undefined))).toBe(true);
  });

  it('adds blur and spread around the offset box', () => {
    // 0 4px 12px 0: reaches 12 everywhere, moved 4 down.
    expect(shadowExtents('rgba(0, 0, 0, 0.1) 0px 4px 12px 0px')).toEqual({ top: 8, right: 12, bottom: 16, left: 12 });
    // Spread grows it, a negative spread shrinks it.
    expect(shadowExtents('rgb(0, 0, 0) 0px 0px 10px 4px')).toEqual({ top: 14, right: 14, bottom: 14, left: 14 });
    expect(shadowExtents('rgb(0, 0, 0) 0px 20px 24px -8px')).toEqual({ top: 0, right: 16, bottom: 36, left: 16 });
  });

  it('takes the widest of several shadows, and ignores inset ones', () => {
    const value = 'rgba(0, 0, 0, 0.05) 0px 1px 2px 0px, rgba(0, 0, 0, 0.12) -6px 8px 30px 0px, rgb(255, 255, 255) 0px 0px 40px 0px inset';
    expect(shadowExtents(value)).toEqual({ top: 22, right: 24, bottom: 38, left: 36 });
  });

  it('copes with colours written as functions with commas', () => {
    expect(shadowExtents('color(srgb 0 0 0 / 0.2) 2px 2px 4px 0px, oklch(0.5 0.1 200) 0px 0px 0px 1px')).toEqual({ top: 2, right: 6, bottom: 6, left: 2 });
  });

  it('grows the crop by the reach', () => {
    expect(expandRect({ x: 100, y: 50, width: 300, height: 200 }, { top: 8, right: 12, bottom: 16, left: 12 })).toEqual({ x: 88, y: 42, width: 324, height: 224 });
  });
});

describe('corners', () => {
  it('reads px, elliptical and percent radii, never more than half the short side', () => {
    expect(cornerRadii(['12px', '12px', '0px', '0px'], 200, 100)).toEqual([12, 12, 0, 0]);
    expect(cornerRadii(['8px 4px', '8px', '8px', '8px'], 200, 100)).toEqual([8, 8, 8, 8]);
    expect(cornerRadii(['50%', '50%', '50%', '50%'], 40, 40)).toEqual([20, 20, 20, 20]);
    expect(cornerRadii(['9999px', '0px', '', 'auto'], 200, 100)).toEqual([50, 0, 0, 0]);
  });
});

describe('preview size', () => {
  it('keeps a capture that fits and scales a bigger one to 2400 on the long side', () => {
    expect(PREVIEW_MAX_SIDE).toBe(2400);
    expect(previewSize(1600, 900)).toEqual({ width: 1600, height: 900, scale: 1 });
    expect(previewSize(2880, 1800)).toEqual({ width: 2400, height: 1500, scale: 2400 / 2880 });
    expect(previewSize(1200, 9000)).toMatchObject({ width: 320, height: 2400 });
    // Never zero, even for a sliver.
    expect(previewSize(10000, 1)).toMatchObject({ width: 2400, height: 1 });
  });

  it('renders icons at twice their size or more, big enough for a card', () => {
    expect(iconRenderSize(24, 24)).toEqual({ width: 512, height: 512 });
    expect(iconRenderSize(16, 32)).toEqual({ width: 256, height: 512 });
    expect(iconRenderSize(400, 300)).toEqual({ width: 800, height: 600 });
    expect(iconRenderSize(2000, 1000)).toEqual({ width: 2400, height: 1200 });
  });
});

describe('srcset', () => {
  it('picks the widest file, then the highest density', () => {
    expect(bestSrcsetCandidate('a-400.jpg 400w, a-1600.jpg 1600w, a-800.jpg 800w')).toBe('a-1600.jpg');
    expect(bestSrcsetCandidate('a.png, a@2x.png 2x, a@3x.png 3x')).toBe('a@3x.png');
    expect(bestSrcsetCandidate('')).toBeNull();
    expect(bestSrcsetCandidate(null)).toBeNull();
  });

  it('keeps URLs with commas whole, as the HTML spec parses them', () => {
    const set = 'https://res.cloudinary.com/x/image/upload/w_400,h_300/a.jpg 400w, https://res.cloudinary.com/x/image/upload/w_1200,h_900/a.jpg 1200w';
    expect(parseSrcset(set).map((c) => c.url)).toEqual([
      'https://res.cloudinary.com/x/image/upload/w_400,h_300/a.jpg',
      'https://res.cloudinary.com/x/image/upload/w_1200,h_900/a.jpg',
    ]);
    expect(bestSrcsetCandidate(set)).toBe('https://res.cloudinary.com/x/image/upload/w_1200,h_900/a.jpg');
  });
});

describe('centred previews', () => {
  const view = { width: 1280, height: 800 };

  it('gives an offset shadow the same margin on both sides', () => {
    // 0 40px 60px: 20 above, 100 below, 60 on each side, so 100 above and below.
    const pad = shadowExtents('rgba(0, 0, 0, 0.35) 0px 40px 60px 0px');
    expect(pad).toEqual({ top: 20, right: 60, bottom: 100, left: 60 });
    expect(symmetric(pad)).toEqual({ top: 100, right: 60, bottom: 100, left: 60 });
    const clip = centredClip({ x: 400, y: 200, width: 300, height: 160 }, pad, view);
    expect(clip).toEqual({ x: 340, y: 100, width: 420, height: 360 });
    expect(clip.x + clip.width / 2).toBe(400 + 150);
    expect(clip.y + clip.height / 2).toBe(200 + 80);
  });

  it('cuts both sides alike when the window cuts one, near the right edge', () => {
    // 8 px from the right edge, a 30 px shadow: 8 px kept on each side.
    const clip = centredClip({ x: 1072, y: 300, width: 200, height: 120 }, { top: 30, right: 30, bottom: 30, left: 30 }, view);
    expect(clip).toEqual({ x: 1064, y: 270, width: 216, height: 180 });
    expect(clip.x + clip.width / 2).toBe(1072 + 100);
  });

  it('is the border box alone without a shadow, and never leaves the window', () => {
    expect(centredClip({ x: 10, y: 20, width: 100, height: 50 }, { top: 0, right: 0, bottom: 0, left: 0 }, view)).toEqual({ x: 10, y: 20, width: 100, height: 50 });
    const cut = centredClip({ x: -20, y: 700, width: 200, height: 200 }, { top: 10, right: 10, bottom: 10, left: 10 }, view);
    expect(cut.x).toBe(0);
    expect(cut.y + cut.height).toBeLessThanOrEqual(800);
  });
});

describe('what covers a part', () => {
  it('counts a fixed header as covering only when it shares area with the part', () => {
    const header = { x: 0, y: 0, width: 1440, height: 73 };
    // The top 24 px of the part are under the header.
    expect(overlaps(header, { x: 60, y: 49, width: 600, height: 300 })).toBe(true);
    // Touching edges share no area: one capture is enough.
    expect(overlaps(header, { x: 60, y: 73, width: 600, height: 300 })).toBe(false);
    expect(overlaps(header, { x: 60, y: 400, width: 600, height: 300 })).toBe(false);
    // An empty box covers nothing.
    expect(overlaps({ x: 0, y: 0, width: 0, height: 900 }, { x: 0, y: 0, width: 10, height: 10 })).toBe(false);
  });
});
