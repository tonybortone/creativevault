// @vitest-environment happy-dom
// The Area frame's label with Save: always fully inside the window, never over the bar.

import { AreaFrame } from '../../src/content/ui/areaFrame';
import type { Rect } from '../../src/shared/messages';

const LABEL = { width: 260, height: 32 };

function rect(x: number, y: number, width: number, height: number): DOMRect {
  return { x, y, width, height, left: x, top: y, right: x + width, bottom: y + height, toJSON: () => ({}) } as DOMRect;
}

function setup(windowWidth = 1280, windowHeight = 800, label = LABEL) {
  Object.defineProperty(window, 'innerWidth', { value: windowWidth, configurable: true });
  Object.defineProperty(window, 'innerHeight', { value: windowHeight, configurable: true });
  const passive = document.createElement('div');
  const layer = document.createElement('div');
  document.body.replaceChildren(passive, layer);
  const frame = new AreaFrame(passive, layer, () => undefined);
  // happy-dom lays nothing out: the label says how big it is.
  frame.label.getBoundingClientRect = () => rect(0, 0, label.width, label.height);
  return { frame, layer };
}

/** The label's place in the window, read from its transform. */
function placed(frame: AreaFrame) {
  const m = /translate\((-?[\d.]+)px, (-?[\d.]+)px\)/.exec(frame.label.style.transform);
  if (!m) throw new Error(`no transform: ${frame.label.style.transform}`);
  const x = Number(m[1]);
  const y = Number(m[2]);
  return { x, y, right: x + LABEL.width, bottom: y + LABEL.height };
}

function expectInside(frame: AreaFrame, width = 1280, height = 800) {
  const p = placed(frame);
  expect(p.x).toBeGreaterThanOrEqual(4);
  expect(p.right).toBeLessThanOrEqual(width - 8);
  expect(p.y).toBeGreaterThanOrEqual(0);
  expect(p.bottom).toBeLessThanOrEqual(height);
  return p;
}

describe('the area label', () => {
  it('sits above the area when there is room', () => {
    const { frame } = setup();
    frame.show({ x: 100, y: 200, width: 520, height: 150 }, 'Area · 520 × 150 · Return to save');
    expect(placed(frame)).toMatchObject({ x: 97, y: 165 });
  });

  it('sits inside the top edge when there is no room above', () => {
    const { frame } = setup();
    frame.show({ x: 100, y: 10, width: 520, height: 150 }, 'Area');
    expect(placed(frame)).toMatchObject({ x: 97, y: 14 });
  });

  it('stays inside the window when the area starts far above it (drawn down past the bottom edge)', () => {
    const { frame } = setup();
    // A 640 × 1500 area from page y 40, the page scrolled to 1240.
    const area: Rect = { x: 60, y: 40 - 1240, width: 640, height: 1500 };
    frame.show(area, 'Area · 640 × 1500 · Return to save');
    const p = expectInside(frame);
    // Pinned just inside the top of the window.
    expect(p.y).toBe(4);
    // It follows as the page scrolls: still at the top, still inside.
    frame.show({ ...area, y: 40 - 900 }, 'Area · 640 × 1500 · Return to save');
    expect(expectInside(frame).y).toBe(4);
  });

  it('shifts left so Save is not cut off near the right edge', () => {
    const { frame } = setup();
    frame.show({ x: 1180, y: 200, width: 90, height: 100 }, 'Area · 90 × 100 · Return to save');
    const p = expectInside(frame);
    expect(p.right).toBe(1280 - 8);
  });

  it('starts at the left padding when it is wider than the room', () => {
    const { frame } = setup(240, 800);
    frame.show({ x: 120, y: 200, width: 90, height: 100 }, 'Area');
    expect(placed(frame).x).toBe(4);
  });

  it('never covers the capture bar at the bottom: it goes above it', () => {
    const { frame, layer } = setup();
    const bar = document.createElement('div');
    bar.className = 'cv-bar';
    bar.getBoundingClientRect = () => rect(440, 800 - 24 - 56, 400, 56);
    layer.append(bar);
    frame.show({ x: 500, y: 740, width: 200, height: 40 }, 'Area · 200 × 40 · Return to save');
    const p = expectInside(frame);
    expect(p.bottom).toBeLessThanOrEqual(800 - 24 - 56);
  });

  it('keeps clear of a bar at the top while recording, by going below it', () => {
    const { frame, layer } = setup();
    const bar = document.createElement('div');
    bar.className = 'cv-bar cv-motion-bar';
    bar.getBoundingClientRect = () => rect(440, 24, 400, 56);
    layer.append(bar);
    frame.show({ x: 500, y: 20, width: 300, height: 790 }, 'Recording this area · 0:03', { save: false, recording: true });
    const p = expectInside(frame);
    expect(p.y).toBeGreaterThanOrEqual(24 + 56);
  });

  it('while recording, prefers below the area when it fits, and is still clamped', () => {
    const { frame } = setup();
    frame.show({ x: 1200, y: 10, width: 60, height: 200 }, 'Recording this area · 0:03', { save: false, recording: true });
    const p = expectInside(frame);
    expect(p.y).toBe(10 + 200 + 3 + 8);
  });

  it('ignores a bar that is away', () => {
    const { frame, layer } = setup();
    const bar = document.createElement('div');
    bar.className = 'cv-bar';
    bar.setAttribute('data-away', '');
    bar.getBoundingClientRect = () => rect(440, 800 - 24 - 56, 400, 56);
    layer.append(bar);
    frame.show({ x: 500, y: 740, width: 200, height: 40 }, 'Area');
    expect(placed(frame).y).toBe(740 - 3 - 32);
  });
});
