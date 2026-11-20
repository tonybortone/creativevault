import { describe, expect, it } from 'vitest';
import {
  CHECK_MS,
  Calibration,
  LOST_MS,
  MOVE_MS,
  SEARCH_MAX_MS,
  SEARCH_MS,
  assumedMapping,
  calibrateFrame,
  checkStrips,
  findFrame,
  frameIsAt,
  isFrameRed,
  mapRect,
  mappingDistance,
  pixelsAt,
  type FrameMark,
  type Mapping,
  type Pixels,
} from '../../src/shared/calibrate';
import { AreaPainter, HOLD_BEFORE_MS, cropInFrame } from '../../src/shared/recording';

type Rect = { x: number; y: number; width: number; height: number };
type RGB = [number, number, number];

const FRAME_RED: RGB = [255, 59, 48];
const LABEL_RED: RGB = [185, 5, 1];
const GREEN: RGB = [0, 192, 0];
const GREY: RGB = [128, 128, 128];
const DARK: RGB = [26, 26, 26];

/** A picture of a tab, drawn as a browser would, with smooth edges. */
class Picture {
  readonly data: Uint8ClampedArray;
  constructor(
    readonly width: number,
    readonly height: number,
  ) {
    this.data = new Uint8ClampedArray(width * height * 4);
  }

  /** Fills a rectangle (picture pixels, any fraction), blending its edge pixels by how much of each it covers. */
  fill(r: Rect, c: RGB) {
    const x1 = Math.max(0, Math.floor(r.x));
    const y1 = Math.max(0, Math.floor(r.y));
    const x2 = Math.min(this.width, Math.ceil(r.x + r.width));
    const y2 = Math.min(this.height, Math.ceil(r.y + r.height));
    for (let y = y1; y < y2; y++) {
      const cy = Math.min(y + 1, r.y + r.height) - Math.max(y, r.y);
      for (let x = x1; x < x2; x++) {
        const cx = Math.min(x + 1, r.x + r.width) - Math.max(x, r.x);
        this.blend(x, y, c, Math.max(0, cx) * Math.max(0, cy));
      }
    }
  }

  /** Paints where `inside` holds (picture pixels), within `box`, by 4 × 4 samples a pixel. */
  shape(box: Rect, inside: (x: number, y: number) => boolean, c: RGB, sample = true) {
    if (!sample) return;
    const x1 = Math.max(0, Math.floor(box.x));
    const y1 = Math.max(0, Math.floor(box.y));
    const x2 = Math.min(this.width, Math.ceil(box.x + box.width));
    const y2 = Math.min(this.height, Math.ceil(box.y + box.height));
    for (let y = y1; y < y2; y++)
      for (let x = x1; x < x2; x++) {
        let n = 0;
        for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) if (inside(x + (i + 0.5) / 4, y + (j + 0.5) / 4)) n++;
        if (n) this.blend(x, y, c, n / 16);
      }
  }

  private blend(x: number, y: number, c: RGB, a: number) {
    const i = (y * this.width + x) * 4;
    for (let k = 0; k < 3; k++) this.data[i + k] = Math.round(this.data[i + k]! * (1 - a) + c[k]! * a);
    this.data[i + 3] = 255;
  }

  pixels(r: Rect = { x: 0, y: 0, width: this.width, height: this.height }): Pixels {
    const out = new Uint8ClampedArray(r.width * r.height * 4);
    for (let y = 0; y < r.height; y++) out.set(this.data.subarray(((r.y + y) * this.width + r.x) * 4, ((r.y + y) * this.width + r.x + r.width) * 4), y * r.width * 4);
    return { data: out, ...r };
  }

  at(x: number, y: number): RGB {
    const i = (y * this.width + x) * 4;
    return [this.data[i]!, this.data[i + 1]!, this.data[i + 2]!];
  }
}

const view = { width: 640, height: 400 };
const area = { x: 60, y: 80, width: 300, height: 200 };
/** Our frame as the page draws it: 6 px outside the area, a 2 px line, corners of 4 px. */
const markOf = (a: Rect, clip: Rect = { x: 0, y: 0, ...view }, line = 2): FrameMark => ({ box: { x: a.x - 6, y: a.y - 6, width: a.width + 12, height: a.height + 12 }, line, radius: 4, clip });

/** Is (px, py), in CSS pixels, on the frame's rounded line? */
function onRing(mark: FrameMark, px: number, py: number): boolean {
  const inRounded = (r: Rect, radius: number) => {
    if (px < r.x || py < r.y || px > r.x + r.width || py > r.y + r.height) return false;
    const cx = Math.min(Math.max(px, r.x + radius), r.x + r.width - radius);
    const cy = Math.min(Math.max(py, r.y + radius), r.y + r.height - radius);
    return (px - cx) ** 2 + (py - cy) ** 2 <= radius ** 2;
  };
  const { box, line, radius } = mark;
  return inRounded(box, radius) && !inRounded({ x: box.x + line, y: box.y + line, width: box.width - 2 * line, height: box.height - 2 * line }, radius - line);
}

/**
 * A browser's picture of the page: its grey around, a dark bar where asked,
 * the page placed by `m` (green, the area in `content` colours), our frame
 * and label, and anything else the page shows (`extra`, CSS pixels).
 */
function draw(picture: { width: number; height: number }, m: Mapping, options: { mark?: FrameMark | null; bar?: Rect; content?: RGB; extra?: Array<[Rect, RGB]>; a?: Rect } = {}): Picture {
  const p = new Picture(picture.width, picture.height);
  p.fill({ x: 0, y: 0, ...picture }, GREY);
  if (options.bar) p.fill(options.bar, DARK);
  const a = options.a ?? area;
  const page = mapRect(m, { x: 0, y: 0, ...view });
  p.fill(page, GREEN);
  p.fill(mapRect(m, a), options.content ?? [0, 0, 255]);
  for (const [r, c] of options.extra ?? []) p.fill(mapRect(m, r), c);
  const mark = options.mark === undefined ? markOf(a) : options.mark;
  if (mark) {
    const { box } = mark;
    // The label above the frame, the frame's line, both cut to the window.
    const label = { x: box.x, y: box.y - 32, width: 230, height: 24 };
    p.shape(mapRect(m, label), (x, y) => {
      const cx = (x - m.ax) / m.sx;
      const cy = (y - m.ay) / m.sy;
      return cx >= 0 && cy >= 0 && cx <= view.width && cy <= view.height;
    }, LABEL_RED);
    const lineBox = mapRect(m, { x: box.x - 1, y: box.y - 1, width: box.width + 2, height: box.height + 2 });
    p.shape(lineBox, (x, y) => {
      const cx = (x - m.ax) / m.sx;
      const cy = (y - m.ay) / m.sy;
      if (cx < mark.clip.x || cy < mark.clip.y || cx > mark.clip.x + mark.clip.width || cy > mark.clip.y + mark.clip.height) return false;
      return onRing(mark, cx, cy);
    }, FRAME_RED);
  }
  return p;
}

const near = (a: Mapping | null, b: Mapping, box: Rect, px = 1) => {
  expect(a, 'found the frame').not.toBeNull();
  expect(mappingDistance(a!, b, box), JSON.stringify(a)).toBeLessThanOrEqual(px);
};

describe('the guess', () => {
  it('is the window over the whole picture, fitted and centred', () => {
    expect(assumedMapping({ width: 1280, height: 800 }, view)).toEqual({ ax: 0, ay: 0, sx: 2, sy: 2 });
    expect(assumedMapping({ width: 1280, height: 880 }, view)).toEqual({ ax: 0, ay: 40, sx: 2, sy: 2 });
  });
});

describe('our frame’s red', () => {
  it('is the frame in light and dark mode, never pure red or the label', () => {
    expect(isFrameRed(255, 59, 48)).toBe(true);
    expect(isFrameRed(255, 69, 58)).toBe(true);
    expect(isFrameRed(255, 0, 0)).toBe(false);
    expect(isFrameRed(224, 0, 0)).toBe(false);
    expect(isFrameRed(185, 5, 1)).toBe(false);
    expect(isFrameRed(0, 192, 0)).toBe(false);
  });
});

describe('finding the frame in the picture', () => {
  const mark = markOf(area);
  const at2 = { width: 1280, height: 800 };

  it('in Chrome: the picture is the window, as guessed', () => {
    const m = assumedMapping(at2, view);
    near(findFrame(draw(at2, m).pixels(), mark, m), m, mark.box, 0.5);
  });

  it('with a bar above the page, which pushes it 40 px down', () => {
    const m = { ax: 0, ay: 80, sx: 2, sy: 2 };
    const p = draw(at2, m, { bar: { x: 0, y: 0, width: 1280, height: 80 } });
    near(findFrame(p.pixels(), mark, assumedMapping(at2, view)), m, mark.box, 0.5);
  });

  it('with a bar below the page, in a taller picture the guess would centre', () => {
    const picture = { width: 1280, height: 880 };
    const m = { ax: 0, ay: 0, sx: 2, sy: 2 };
    const p = draw(picture, m, { bar: { x: 0, y: 800, width: 1280, height: 80 } });
    near(findFrame(p.pixels(), mark, assumedMapping(picture, view)), m, mark.box, 0.5);
  });

  it('inset on all sides and smaller, as Dia draws its card', () => {
    const m = { ax: 24.5, ay: 61.25, sx: 1.8, sy: 1.8 };
    near(findFrame(draw(at2, m).pixels(), mark, assumedMapping(at2, view)), m, mark.box, 0.75);
  });

  it('scaled differently each way', () => {
    const m = { ax: 10, ay: 30, sx: 1.95, sy: 1.7 };
    near(findFrame(draw(at2, m).pixels(), mark, assumedMapping(at2, view)), m, mark.box, 0.75);
  });

  it('at 1x', () => {
    const picture = { width: 680, height: 460 };
    const m = { ax: 12, ay: 41, sx: 1, sy: 1 };
    near(findFrame(draw(picture, m).pixels(), mark, assumedMapping(picture, view)), m, mark.box, 0.75);
  });

  it('with red in the page right next to the frame, inside and out', () => {
    const m = { ax: 16, ay: 50, sx: 1.9, sy: 1.9 };
    const p = draw(at2, m, {
      content: [255, 0, 0],
      extra: [
        // A big block of the frame's own red beside the area, and a red thick bar above it.
        [{ x: 380, y: 60, width: 120, height: 240 }, FRAME_RED],
        [{ x: 40, y: 20, width: 340, height: 14 }, FRAME_RED],
        // A thin line of the frame's red, longer than the frame, under the area.
        [{ x: 20, y: 300, width: 500, height: 1 }, FRAME_RED],
      ],
    });
    near(findFrame(p.pixels(), mark, assumedMapping(at2, view)), m, mark.box, 0.75);
  });

  it('with the frame partly off the window: the window’s edges, where they cut its line, place it', () => {
    const a = { x: 0, y: 80, width: 300, height: 200 };
    const cut = markOf(a);
    const m = { ax: 30, ay: 70, sx: 1.8, sy: 1.8 };
    near(findFrame(draw(at2, m, { mark: cut, a }).pixels(), cut, assumedMapping(at2, view)), m, cut.box, 1);
  });

  it('with a part as wide as the window: no side of it, both ends of the lines cut', () => {
    const a = { x: 0, y: 80, width: 640, height: 200 };
    const cut = markOf(a);
    const m = { ax: 22, ay: 64, sx: 1.9, sy: 1.9 };
    near(findFrame(draw(at2, m, { mark: cut, a }).pixels(), cut, assumedMapping(at2, view)), m, cut.box, 1);
  });

  it('with the top of the frame above the window', () => {
    const a = { x: 60, y: 0, width: 300, height: 200 };
    const cut = markOf(a);
    const m = { ax: 0, ay: 60, sx: 2, sy: 2 };
    near(findFrame(draw(at2, m, { mark: cut, a, bar: { x: 0, y: 0, width: 1280, height: 60 } }).pixels(), cut, assumedMapping(at2, view)), m, cut.box, 1);
  });

  it('in only the part of the picture read', () => {
    const m = { ax: 0, ay: 80, sx: 2, sy: 2 };
    const p = draw(at2, m);
    near(findFrame(p.pixels({ x: 40, y: 100, width: 900, height: 600 }), mark, assumedMapping(at2, view)), m, mark.box, 0.5);
  });

  it('nothing, when the picture has no frame of ours', () => {
    const m = { ax: 0, ay: 0, sx: 2, sy: 2 };
    expect(findFrame(draw(at2, m, { mark: null }).pixels(), mark, m)).toBeNull();
    // A red outline of the frame's colour, but not the frame's shape.
    const other = draw(at2, m, { mark: null, extra: [[{ x: 100, y: 100, width: 2, height: 100 }, FRAME_RED], [{ x: 100, y: 100, width: 400, height: 2 }, FRAME_RED]] });
    expect(findFrame(other.pixels(), mark, m)).toBeNull();
  });
});

describe('checking the frame is still there', () => {
  const mark = markOf(area);
  const at2 = { width: 1280, height: 800 };
  const read = (p: Picture, m: Mapping) => pixelsAt(checkStrips(mark, m, at2).map((r) => p.pixels(r)));

  it('is, where the mapping says', () => {
    const m = { ax: 0, ay: 80, sx: 2, sy: 2 };
    const p = draw(at2, m);
    expect(frameIsAt(read(p, m), mark, m)).toBe(true);
  });

  it('is not, once a bar pushed the page down or across', () => {
    const was = { ax: 0, ay: 0, sx: 2, sy: 2 };
    expect(frameIsAt(read(draw(at2, { ...was, ay: 40 }), was), mark, was)).toBe(false);
    expect(frameIsAt(read(draw(at2, { ...was, ax: 30 }), was), mark, was)).toBe(false);
  });

  it('is not across, for a part as wide as the window, once the page moved sideways', () => {
    const a = { x: 0, y: 80, width: 640, height: 200 };
    const cut = markOf(a);
    const was = { ax: 0, ay: 0, sx: 1.9, sy: 1.9 };
    const strips = (m: Mapping) => checkStrips(cut, m, at2);
    const p = draw(at2, { ...was, ax: 40 }, { mark: cut, a });
    expect(frameIsAt(pixelsAt(strips(was).map((r) => p.pixels(r))), cut, was)).toBe(false);
    const q = draw(at2, was, { mark: cut, a });
    expect(frameIsAt(pixelsAt(strips(was).map((r) => q.pixels(r))), cut, was)).toBe(true);
  });
});

describe('the calibration while it records', () => {
  const mark = markOf(area);
  const at2 = { width: 1280, height: 800 };

  /** Runs one frame of `picture` through the calibration at `now`, as the recorder does; true when held. */
  function step(c: Calibration, now: number, p: Picture): boolean {
    const want = c.wants(now, at2);
    if (want && 'check' in want) {
      const r = c.checked(now, at2, pixelsAt(want.check.map((s) => p.pixels(s))), want.maps);
      if (r.search) c.searched(now, at2, p.pixels(r.search));
    } else if (want) c.searched(now, at2, p.pixels(want.search));
    return c.held(now);
  }

  it('in Chrome: the guess, found right, with no margin', () => {
    const c = new Calibration(view, mark);
    expect(c.placement(at2).margin).toBe(6);
    expect(step(c, 0, draw(at2, assumedMapping(at2, view)))).toBe(false);
    expect(c.status).toBe('exact');
    expect(c.placement(at2)).toEqual({ map: assumedMapping(at2, view), margin: 0 });
  });

  it('a page 40 px lower: the first frame is cut where the page is, and keeps 1 px clear inside the edges', () => {
    const c = new Calibration(view, mark);
    const m = { ax: 0, ay: 80, sx: 2, sy: 2 };
    expect(step(c, 0, draw(at2, m))).toBe(false);
    expect(c.status).toBe('measured');
    const place = c.placement(at2);
    expect(mappingDistance(place.map, m, mark.box)).toBeLessThan(0.5);
    expect(place.margin).toBe(2);
    // So the video is the area, never the label or frame above it.
    const cut = cropInFrame(area, at2, view, { width: 600, height: 400 }, place)!;
    const want = { x: 122, y: 242, width: 596, height: 396 };
    for (const k of ['x', 'y', 'width', 'height'] as const) expect(Math.abs(cut.source[k] - want[k]), k).toBeLessThan(0.5);
    expect(cut.dest).toEqual({ x: 0, y: 0, width: 600, height: 400 });
  });

  it('a bar that comes later: held until the frame stays put where it went, then cut there', () => {
    const c = new Calibration(view, mark);
    const before = draw(at2, assumedMapping(at2, view));
    step(c, 0, before);
    expect(c.status).toBe('exact');
    const moved = { ax: 0, ay: 60, sx: 2, sy: 2 };
    const after = draw(at2, moved, { bar: { x: 0, y: 0, width: 1280, height: 60 } });
    let t = 1000;
    expect(step(c, t, before)).toBe(false);
    t += CHECK_MS;
    // The first frame with the bar is held, and so is every one until it has stayed MOVE_MS.
    const holds: boolean[] = [];
    for (let i = 0; i < 6; i++, t += CHECK_MS) holds.push(step(c, t, after));
    expect(holds.slice(0, 3)).toEqual([true, true, true]);
    expect(mappingDistance(c.placement(at2).map, moved, mark.box)).toBeLessThan(0.5);
    expect(c.status).toBe('measured');
    // From then on, the frames go in.
    expect(step(c, t + CHECK_MS, after)).toBe(false);
    expect(MOVE_MS).toBeLessThanOrEqual(3 * CHECK_MS);
  });

  it('until the frame is found: today’s guess, 3 px clear inside the edges, and nothing held', () => {
    const c = new Calibration(view, mark);
    const none = draw(at2, assumedMapping(at2, view), { mark: null });
    for (let t = 0; t < 2000; t += CHECK_MS) expect(step(c, t, none)).toBe(false);
    expect(c.status).toBe('guess');
    expect(c.placement(at2)).toEqual({ map: assumedMapping(at2, view), margin: 6 });
    // Found late, by the next search, at most SEARCH_MAX_MS on: cut where it is from then on.
    const late = draw(at2, { ax: 0, ay: 80, sx: 2, sy: 2 });
    let t = 2000;
    for (; c.status === 'guess' && t <= 2000 + SEARCH_MAX_MS; t += CHECK_MS) expect(step(c, t, late)).toBe(false);
    expect(c.status).toBe('measured');
  });

  it('a frame found, then missing: held a moment, then the recording goes on as it was', () => {
    const c = new Calibration(view, mark);
    step(c, 0, draw(at2, assumedMapping(at2, view)));
    const none = draw(at2, assumedMapping(at2, view), { mark: null });
    let t = 1000;
    let held = step(c, t, none);
    expect(held).toBe(true);
    while (held && t < 5000) {
      t += CHECK_MS;
      held = step(c, t, none);
    }
    expect(t - 1000).toBeGreaterThanOrEqual(LOST_MS);
    expect(t - 1000).toBeLessThan(LOST_MS + 200);
    expect(c.placement(at2)).toEqual({ map: assumedMapping(at2, view), margin: 0 });
  });

  it('while our frame is hidden (the page scrolls), nothing is checked; shown again, at once, then each CHECK_MS', () => {
    const c = new Calibration(view, mark);
    step(c, 0, draw(at2, assumedMapping(at2, view)));
    c.setMark(null);
    expect(c.wants(500, at2)).toBeNull();
    c.setMark(mark);
    expect(c.wants(500, at2)).not.toBeNull();
    step(c, 500, draw(at2, assumedMapping(at2, view)));
    expect(c.wants(500 + CHECK_MS - 1, at2)).toBeNull();
    expect(c.wants(500 + CHECK_MS, at2)).not.toBeNull();
  });

  it('missing, it is checked every frame, so that it comes back at once', () => {
    const c = new Calibration(view, mark);
    const right = draw(at2, assumedMapping(at2, view));
    step(c, 0, right);
    expect(step(c, 1000, draw(at2, assumedMapping(at2, view), { mark: null }))).toBe(true);
    expect(c.wants(1033, at2)).not.toBeNull();
    expect(step(c, 1033, right)).toBe(false);
    expect(c.goodAt).toBe(1033);
  });

  it('Chrome’s sharing bar: the picture shrinks with the page before the page hears of it; the page keeps its place and scale, never a letterbox', () => {
    const c = new Calibration(view, mark);
    step(c, 0, draw(at2, assumedMapping(at2, view)));
    expect(c.goodAt).toBe(0);
    // The picture is the page, now 28 px shorter; the window's new size comes later.
    const shorter = { width: 1280, height: 744 };
    const p = draw(shorter, { ax: 0, ay: 0, sx: 2, sy: 2 });
    const want = c.wants(40, shorter);
    expect(want && 'search' in want).toBe(true);
    c.searched(40, shorter, p.pixels((want as { search: Rect }).search));
    expect(c.held(40)).toBe(false);
    expect(c.placement(shorter).map).toEqual({ ax: 0, ay: 0, sx: 2, sy: 2 });
    expect(c.goodAt).toBe(40);
    c.setView({ width: 640, height: 372 });
    const again = c.wants(80, shorter);
    c.searched(80, shorter, p.pixels((again as { search: Rect }).search));
    expect(c.status).toBe('exact');
    expect(c.placement(shorter).margin).toBe(0);
  });

  it('a window resized: today’s guess follows it until the frame says otherwise', () => {
    const c = new Calibration(view, mark);
    step(c, 0, draw(at2, assumedMapping(at2, view)));
    c.setView({ width: 640, height: 380 });
    expect(c.placement(at2).map).toEqual(assumedMapping(at2, { width: 640, height: 380 }));
  });
});

describe('the cut, with the page placed in the picture', () => {
  const video = { width: 600, height: 400 };
  it('is where the mapping says, kept clear of the edges by the margin', () => {
    const map = { ax: 10, ay: 80, sx: 2, sy: 2 };
    expect(cropInFrame(area, { width: 1280, height: 880 }, view, video, { map, margin: 0 })).toEqual({ source: { x: 130, y: 240, width: 600, height: 400 }, dest: { x: 0, y: 0, width: 600, height: 400 } });
    expect(cropInFrame(area, { width: 1280, height: 880 }, view, video, { map, margin: 3 })).toEqual({ source: { x: 133, y: 243, width: 594, height: 394 }, dest: { x: 0, y: 0, width: 600, height: 400 } });
  });

  it('fills the video to its edges when the page sits between two pixels of the picture', () => {
    const map = { ax: 10.4, ay: 80.6, sx: 1.9, sy: 1.9 };
    expect(cropInFrame(area, { width: 1280, height: 880 }, view, video, { map, margin: 2 })).toEqual({
      source: { x: 10.4 + 60 * 1.9 + 2, y: 80.6 + 80 * 1.9 + 2, width: 300 * 1.9 - 4, height: 200 * 1.9 - 4 },
      dest: { x: 0, y: 0, width: 600, height: 400 },
    });
  });

  it('never takes the browser’s bar above the page, for an area partly above the window', () => {
    const map = { ax: 0, ay: 80, sx: 2, sy: 2 };
    const c = cropInFrame({ x: 60, y: -50, width: 300, height: 200 }, { width: 1280, height: 880 }, view, video, { map, margin: 0 })!;
    expect(c.source).toEqual({ x: 120, y: 80, width: 600, height: 300 });
    expect(c.dest).toEqual({ x: 0, y: 100, width: 600, height: 300 });
  });
});

/**
 * The picture as the tab's frames carry it, 4:2:0: brightness for every
 * pixel, colour for each two by two of them (BT.601 here).
 */
function chroma420(p: Picture): Picture {
  const q = new Picture(p.width, p.height);
  const d = q.data;
  d.set(p.data);
  const ycc = (i: number) => {
    const [r, g, b] = [d[i]!, d[i + 1]!, d[i + 2]!];
    return [0.299 * r + 0.587 * g + 0.114 * b, 128 - 0.168736 * r - 0.331264 * g + 0.5 * b, 128 + 0.5 * r - 0.418688 * g - 0.081312 * b] as const;
  };
  for (let y = 0; y < p.height; y += 2)
    for (let x = 0; x < p.width; x += 2) {
      const idx = [[x, y], [x + 1, y], [x, y + 1], [x + 1, y + 1]].filter(([a, b]) => a! < p.width && b! < p.height).map(([a, b]) => (b! * p.width + a!) * 4);
      const v = idx.map(ycc);
      const cb = v.reduce((s, q) => s + q[1], 0) / v.length;
      const cr = v.reduce((s, q) => s + q[2], 0) / v.length;
      idx.forEach((i, k) => {
        const Y = v[k]![0];
        d[i] = Y + 1.402 * (cr - 128);
        d[i + 1] = Y - 0.344136 * (cb - 128) - 0.714136 * (cr - 128);
        d[i + 2] = Y + 1.772 * (cb - 128);
      });
    }
  return q;
}

describe('the calibration with the painter, as the recorder runs them', () => {
  const at2 = { width: 1280, height: 800 };
  const chrome = assumedMapping(at2, view);
  const video = { width: 600, height: 400 };
  /** What the tab shows at a moment: its picture, the crop and our frame as the page last said (a mark left out is as it was). */
  type Moment = { picture: Picture; crop?: Rect; mark?: FrameMark | null };

  /**
   * Records `ms` of a scene, a frame every 33 ms, through the calibration and
   * the painter as the recorder does, and says which frames went into the
   * video held (as the video decides, once each is old enough).
   */
  function record(scene: (now: number) => Moment, ms: number, frame = at2) {
    const c = new Calibration(view, markOf(area));
    const painter = new AreaPainter({ hold() {}, trust() {}, restore() {} }, view, video);
    let searches = 0;
    const searched = c.searched.bind(c);
    c.searched = (...args) => {
      searches++;
      return searched(...args);
    };
    let crop = area;
    let mark: FrameMark | null = markOf(area);
    const times: number[] = [];
    for (let now = 0; now < ms; now += 33) {
      const s = scene(now);
      if (s.mark !== undefined && JSON.stringify(s.mark) !== JSON.stringify(mark)) c.setMark((mark = s.mark));
      if (s.crop && JSON.stringify(s.crop) !== JSON.stringify(crop)) {
        crop = s.crop;
        painter.scrolling(now);
      }
      calibrateFrame(c, now, frame, (r) => s.picture.pixels(r), painter, HOLD_BEFORE_MS);
      painter.frame(now, crop, frame, () => undefined, [], c.placement(frame));
      times.push(now);
    }
    const held = times.filter((t) => painter.held(t));
    return { c, held, searches };
  }

  it('a bar that comes later: held a moment, then the frames go on, cut where the page went', () => {
    const before = draw(at2, chrome);
    const moved = { ax: 0, ay: 60, sx: 2, sy: 2 };
    const after = draw(at2, moved, { bar: { x: 0, y: 0, width: 1280, height: 60 } });
    const { c, held } = record((now) => ({ picture: now < 1000 ? before : after }), 4000);
    expect(c.status).toBe('measured');
    expect(mappingDistance(c.placement(at2).map, moved, markOf(area).box)).toBeLessThan(0.5);
    expect(held[0]).toBeGreaterThanOrEqual(950);
    // About MOVE_MS and the painter's moment after it, never the rest of the video.
    expect(held.at(-1)!).toBeLessThan(1000 + MOVE_MS + 500);
  });

  it('a frame that moves for a while, as a panel of the browser slides in: held at most about LOST_MS', () => {
    const pictures = Array.from({ length: 12 }, (_, i) => draw(at2, { ax: 0, ay: 10 * i, sx: 2, sy: 2 }, { bar: { x: 0, y: 0, width: 1280, height: 10 * i } }));
    // It moves 10 px every 100 ms from 1 s, for 1.1 s, then stays.
    const { c, held } = record((now) => ({ picture: pictures[Math.max(0, Math.min(11, Math.floor((now - 1000) / 100) + 1))]! }), 5000);
    expect(mappingDistance(c.placement(at2).map, { ax: 0, ay: 110, sx: 2, sy: 2 }, markOf(area).box)).toBeLessThan(0.5);
    expect(held.at(-1)!).toBeLessThan(2100 + MOVE_MS + 500);
  });

  for (const lag of [0, 2])
    it(`scrolls a second apart, the picture ${lag} frames behind the page: each holds a moment, never the rest of the video`, () => {
      // Each wheel turn: the crop moves at once and our frame hides; 300 ms later the frame shows at its new place,
      // which the tab's picture shows `lag` frames after the page said so.
      const scrolls = [1000, 2200, 3400];
      const placeAt = (k: number) => ({ ...area, y: area.y - 40 * k });
      const shown = [0, 1, 2, 3].map((k) => draw(at2, chrome, { a: placeAt(k), mark: markOf(placeAt(k)) }));
      const hidden = [0, 1, 2, 3].map((k) => draw(at2, chrome, { a: placeAt(k), mark: null }));
      const { c, held } = record((now) => {
        const k = scrolls.filter((s) => now >= s).length;
        const s = scrolls[k - 1] ?? -Infinity;
        if (now < s + 300) return { picture: hidden[k]!, crop: placeAt(k), mark: null };
        return { picture: now < s + 300 + lag * 33 ? hidden[k]! : shown[k]!, crop: placeAt(k), mark: markOf(placeAt(k)) };
      }, 4600);
      expect(c.status).toBe('exact');
      // Not held from 450 ms after the frame shows again, to the next wheel turn.
      for (const [i, s] of scrolls.entries()) {
        const until = scrolls[i + 1] ?? 4600;
        expect(held.filter((t) => t >= s + 300 + 450 && t < until - HOLD_BEFORE_MS), `after the scroll at ${s}`).toEqual([]);
      }
    });

  it('red page content right next to the frame, in Chrome: nothing held', () => {
    const box = markOf(area).box;
    const red: RGB = [229, 57, 53];
    const button = draw(at2, chrome, { extra: [[{ x: box.x - 30, y: box.y + 20, width: 29, height: box.height * 0.6 }, red]] });
    const band = draw(at2, chrome, { extra: [[{ x: box.x - 40, y: box.y - 30, width: box.width + 80, height: 30 }, red]] });
    const inside = draw(at2, chrome, { extra: [[{ x: area.x - 4, y: area.y + 40, width: 3, height: 100 }, red]] });
    for (const picture of [button, band, inside]) {
      const { c, held } = record(() => ({ picture }), 6000);
      expect(c.status).toBe('exact');
      expect(held).toEqual([]);
    }
  });

  it('a frame never found: searched less and less often, at most every 2 s after the first seconds', () => {
    const none = draw(at2, chrome, { mark: null });
    const { c, held, searches } = record(() => ({ picture: none }), 30_000);
    expect(c.status).toBe('guess');
    expect(held).toEqual([]);
    expect(searches).toBeLessThanOrEqual(24);
  });
});

describe('at 1x, as the tab’s frames carry colour (4:2:0)', () => {
  // The frame's line at 1x is 3 px (areaFrame's lineFor), so that some of it
  // always fills a two by two block of the picture's colour, wherever it sits.
  for (const off of [0, 1])
    for (const [name, page] of [['a green page', GREEN], ['a white page', [255, 255, 255] as RGB], ['a dark page', [24, 24, 28] as RGB], ['a blue page', [40, 90, 220] as RGB]] as const)
      it(`finds the frame on ${name}, the area ${off ? 'on odd' : 'on even'} pixels, the page 40 px lower`, () => {
        const big = { width: 640, height: 440 };
        const a = { x: 60 + off, y: 80 + off, width: 300, height: 200 };
        const mark = markOf(a, undefined, 3);
        const m = { ax: 0, ay: 40, sx: 1, sy: 1 };
        const p = draw(big, m, { a, mark, extra: [[{ x: 0, y: 0, ...view }, page], [a, [0, 0, 255]]] });
        // The frame and label again, over the page drawn last.
        const q = draw(big, m, { a, mark });
        for (let i = 0; i < q.data.length; i += 4) {
          const red = isFrameRed(q.data[i]!, q.data[i + 1]!, q.data[i + 2]!) || (q.data[i]! > 150 && q.data[i + 1]! < 60);
          if (red) p.data.set(q.data.subarray(i, i + 4), i);
        }
        near(findFrame(chroma420(p).pixels(), mark, assumedMapping(big, view)), m, mark.box);
      });
});
