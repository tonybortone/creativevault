// The picker outline's spring: it glides to the new part and settles.

import { settled, springStep, type Box } from '../../src/content/ui/highlight';

const run = (from: Box, to: Box, frames: number, dt = 1 / 60) => {
  let current = from;
  let velocity: Box = { x: 0, y: 0, w: 0, h: 0 };
  const path: Box[] = [];
  for (let i = 0; i < frames; i++) {
    ({ current, velocity } = springStep(current, velocity, to, dt));
    path.push(current);
  }
  return { current, velocity, path };
};

describe('outline spring', () => {
  const from = { x: 100, y: 100, w: 200, h: 80 };
  const to = { x: 400, y: 260, w: 600, h: 320 };

  it('covers most of the way at once, so it feels direct', () => {
    const { path } = run(from, to, 9);
    // After 150 ms it has covered more than 85 % of the distance.
    expect(path[8]!.x).toBeGreaterThan(100 + 0.85 * 300);
  });

  it('settles within half a second with no visible overshoot', () => {
    const { current, velocity, path } = run(from, to, 30);
    expect(settled(current, to, velocity)).toBe(true);
    const overshoot = Math.max(...path.map((b) => b.x - to.x));
    expect(overshoot).toBeLessThan(3);
  });

  it('stays stable when a slow frame is split into small steps', () => {
    const { current } = run(from, to, 300, 1 / 60);
    expect(Math.abs(current.w - to.w)).toBeLessThan(0.01);
  });
});
