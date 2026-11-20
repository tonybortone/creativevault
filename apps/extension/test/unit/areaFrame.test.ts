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
    expect(placed(frame)).toMatchObject({ x: 94, y: 162 });
  });

  it('sits inside the top edge when there is no room above', () => {
    const { frame } = setup();
    frame.show({ x: 100, y: 10, width: 520, height: 150 }, 'Area');
    expect(placed(frame)).toMatchObject({ x: 94, y: 14 });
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
    expect(p.y).toBe(10 + 200 + 6 + 8);
  });

  it('ignores a bar that is away', () => {
    const { frame, layer } = setup();
    const bar = document.createElement('div');
    bar.className = 'cv-bar';
    bar.setAttribute('data-away', '');
    bar.getBoundingClientRect = () => rect(440, 800 - 24 - 56, 400, 56);
    layer.append(bar);
    frame.show({ x: 500, y: 740, width: 200, height: 40 }, 'Area');
    expect(placed(frame).y).toBe(740 - 6 - 32);
  });
});

describe('the recording label', () => {
  /** The label overlaps the recorded area or its frame line (6 px outside it). */
  function overlapsArea(p: ReturnType<typeof placed>, area: Rect) {
    return p.x < area.x + area.width + 6 && p.right > area.x - 6 && p.y < area.y + area.height + 6 && p.bottom > area.y - 6;
  }

  function motionBar(layer: HTMLElement, at: DOMRect) {
    const bar = document.createElement('div');
    bar.className = 'cv-bar cv-motion-bar';
    bar.getBoundingClientRect = () => at;
    layer.append(bar);
    return bar;
  }

  it('stays out of a tall centred area when the Motion bar is at the top', () => {
    const { frame, layer } = setup();
    motionBar(layer, rect(440, 24, 400, 40));
    const area: Rect = { x: 520, y: 50, width: 500, height: 700 };
    frame.show(area, 'Recording this area · 0:03', { save: false, recording: true });
    const p = expectInside(frame);
    expect(overlapsArea(p, area)).toBe(false);
    expect(p.bottom <= 24 || p.y >= 64 || p.right <= 440 || p.x >= 840).toBe(true);
  });

  for (const barHeight of [40, 56]) {
    it(`stays out of the area and off the Motion bar at the bottom (bar ${barHeight} px)`, () => {
      const { frame, layer } = setup();
      const top = 800 - 24 - barHeight;
      motionBar(layer, rect(440, top, 400, barHeight));
      const area: Rect = { x: 500, y: 20, width: 300, height: 690 };
      frame.show(area, 'Recording this area · 0:03', { save: false, recording: true });
      const p = expectInside(frame);
      expect(overlapsArea(p, area)).toBe(false);
      expect(p.bottom <= top || p.right <= 440 || p.x >= 840).toBe(true);
    });
  }
});

describe('the label and a bar that is still rising', () => {
  it('keeps clear of where the bar comes to rest, not where its animation starts', () => {
    const { frame, layer } = setup();
    const bar = document.createElement('div');
    bar.className = 'cv-bar cv-motion-bar';
    bar.setAttribute('data-place', 'top');
    // At rest 24..64; the rise animation starts it 12 px lower.
    Object.defineProperty(bar, 'offsetTop', { value: 24 });
    Object.defineProperty(bar, 'offsetHeight', { value: 40 });
    bar.getBoundingClientRect = () => rect(440, 36, 400, 40);
    layer.append(bar);
    frame.show({ x: 500, y: 105, width: 300, height: 200 }, 'Motion · 300 × 200', { save: false });
    // Above the area (67..99) is clear of the bar at rest.
    expect(placed(frame).y).toBe(67);
  });
});

describe('the red frame while the page scrolls under a recording', () => {
  it('hides where it is, still in place, and shows again', () => {
    const { frame } = setup();
    const area = { x: 100, y: 200, width: 400, height: 300 };
    frame.show(area, 'Recording this area · 0:03', { save: false, recording: true });
    const at = frame.label.style.transform;
    frame.conceal(true);
    expect(frame.concealed).toBe(true);
    for (const el of [frame.box, frame.label]) {
      expect(el.isConnected).toBe(true);
      expect(el.style.visibility).toBe('hidden');
    }
    // The clock goes on while it is hidden; it stays hidden.
    frame.show(area, 'Recording this area · 0:04', { save: false, recording: true });
    expect(frame.label.style.visibility).toBe('hidden');
    expect(frame.label.style.transform).toBe(at);
    frame.conceal(false);
    for (const el of [frame.box, frame.label]) expect(el.style.visibility).toBe('');
    // Hidden, then taken away: the next frame shows.
    frame.conceal(true);
    frame.hide();
    frame.show(area, 'Area', { save: true });
    expect(frame.label.style.visibility).toBe('');
  });
});

describe('where the red frame is drawn, for the recorder', () => {
  it('is its border box, its line 4 px of page clear outside the area, and nothing while hidden', () => {
    Object.defineProperty(window, 'devicePixelRatio', { value: 2, configurable: true });
    const { frame } = setup();
    expect(frame.mark()).toBeNull();
    const area = { x: 100, y: 200, width: 400, height: 300 };
    frame.show(area, 'Recording this area · 0:03', { save: false, recording: true });
    expect(frame.mark()).toEqual({ box: { x: 94, y: 194, width: 412, height: 312 }, line: 2, radius: 4 });
    expect(frame.box.style.transform).toBe('translate(94px, 194px)');
    expect([frame.box.style.width, frame.box.style.height]).toEqual(['412px', '312px']);
    frame.conceal(true);
    expect(frame.mark()).toBeNull();
    frame.conceal(false);
    frame.hide();
    expect(frame.mark()).toBeNull();
    Object.defineProperty(window, 'devicePixelRatio', { value: 1, configurable: true });
  });

  it('at 1x, a line of 3 px, so the tab’s picture keeps its colour wherever it sits; 2 px from 1.5x', () => {
    for (const [dpr, line] of [[1, 3], [1.25, 3], [1.5, 2], [2, 2], [3, 2]] as const) {
      Object.defineProperty(window, 'devicePixelRatio', { value: dpr, configurable: true });
      const { frame } = setup();
      frame.show({ x: 100, y: 200, width: 400, height: 300 }, 'Recording this area · 0:03', { save: false, recording: true });
      expect(frame.mark()?.line, `at ${dpr}x`).toBe(line);
      expect(frame.box.style.borderWidth, `at ${dpr}x`).toBe(`${line}px`);
      // The frame as Area draws it keeps the stylesheet's line.
      frame.show({ x: 100, y: 200, width: 400, height: 300 }, 'Area', { save: true });
      expect(frame.box.style.borderWidth).toBe('');
    }
    Object.defineProperty(window, 'devicePixelRatio', { value: 1, configurable: true });
  });

  it('keeps the label clear of the frame: 8 px between them', () => {
    const { frame } = setup(1280, 800, { width: 260, height: 24 });
    const area = { x: 100, y: 200, width: 400, height: 300 };
    frame.show(area, 'Recording this area · 0:03', { save: false, recording: true });
    const y = placed(frame).y;
    expect(194 - (y + 24)).toBeGreaterThanOrEqual(8);
  });
});
