// @vitest-environment happy-dom
// The Motion bar keeps out of the video: at the bottom of the window, or at
// the top when the area reaches into the bottom band. It says when it moved,
// so a recording can hold while the move reaches the screen.

import { BAND, MotionBar, TOP_BAND } from '../../src/content/ui/motionBar';

const bar = () => new MotionBar({ record: () => undefined, saveTiming: () => undefined, stop: () => undefined, cancel: () => undefined });

describe('the Motion bar', () => {
  it('goes to the top when the area reaches into its band, and says when it moved', () => {
    const b = bar();
    expect(b.placeAway({ x: 0, y: 100, width: 400, height: 300 }, 800)).toBe(false);
    expect(b.el.hasAttribute('data-place')).toBe(false);
    expect(b.placeAway({ x: 0, y: 800 - BAND - 200, width: 400, height: 201 }, 800)).toBe(true);
    expect(b.el.getAttribute('data-place')).toBe('top');
    expect(b.placeAway({ x: 0, y: 500, width: 400, height: 300 }, 800)).toBe(false);
    expect(b.placeAway({ x: 0, y: 100, width: 400, height: 300 }, 800)).toBe(true);
    expect(b.el.hasAttribute('data-place')).toBe(false);
  });

  it('goes to the band where it covers less of an area that reaches into both', () => {
    const b = bar();
    // A part taller than the window, cut to leave the bar room below, then scrolled back 10 px:
    // 10 px of it reach into the bottom band, 59 px into the top one.
    const tall = { x: 0, y: 49, width: 800, height: 800 - 127 };
    expect(b.placeAway(tall, 800)).toBe(false);
    expect(b.el.hasAttribute('data-place')).toBe(false);
    // Scrolled back 70 px: the top band is clear.
    expect(b.placeAway({ ...tall, y: 109 }, 800)).toBe(true);
    expect(b.el.getAttribute('data-place')).toBe('top');
    expect(TOP_BAND).toBeLessThanOrEqual(109);
    // 50 px: 50 into the bottom band, 9 into the top one.
    expect(b.placeAway({ ...tall, y: 89 }, 800)).toBe(false);
    expect(b.el.getAttribute('data-place')).toBe('top');
    // 20 px: 20 into the bottom, 39 into the top.
    expect(b.placeAway({ ...tall, y: 59 }, 800)).toBe(true);
    expect(b.el.hasAttribute('data-place')).toBe(false);
  });
});
