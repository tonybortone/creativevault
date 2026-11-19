// @vitest-environment happy-dom
// The Motion bar keeps out of the video: at the bottom of the window, or at
// the top when the area reaches into the bottom band. It says when it moved,
// so a recording can hold while the move reaches the screen.

import { BAND, MotionBar } from '../../src/content/ui/motionBar';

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
});
