// Where the page is in the tab's picture. Chrome's picture of a tab is the
// window and nothing else, but another browser may draw the page elsewhere in
// it: Dia insets the page in a rounded card with bars of its own, and while a
// tab is shared Chrome may show a bar that changes the page's size. So the
// recorder does not assume where the page is: it finds our red frame (its
// line, colour and place in the window are known) in the picture, and works
// out from it how window CSS pixels map to picture pixels, an offset and a
// scale for each way. Pure, unit tested; the recorder reads the pixels.

import type { Rect } from './messages';

type Size = { width: number; height: number };

/** Window CSS pixels to picture pixels: x in the picture is ax + sx × x, y is ay + sy × y. */
export type Mapping = { ax: number; ay: number; sx: number; sy: number };

/**
 * Our red frame as the page draws it, in window CSS pixels as the screen
 * shows them: its border box, the width of its line, the radius of its
 * corners, and the part of the window where it can be seen (the page's
 * visible part: what lies outside, past a scrollbar, say, is never drawn).
 */
export type FrameMark = { box: Rect; line: number; radius: number; clip: Rect };

/** What the recorder cuts with: the mapping, and how many picture pixels it keeps clear inside the area's edges. */
export type Placement = { map: Mapping; margin: number };

/** The pixels of a part of the picture, RGBA as getImageData gives them, with where that part is. */
export type Pixels = { data: Uint8ClampedArray; x: number; y: number; width: number; height: number };

/**
 * Today's guess, right in Chrome: the picture is the window and nothing else,
 * fitted with one scale for both ways and centred (a browser that pads its
 * frames does so evenly).
 */
export function assumedMapping(frame: Size, view: Size): Mapping {
  const k = Math.min(frame.width / Math.max(1, view.width), frame.height / Math.max(1, view.height));
  return { ax: (frame.width - view.width * k) / 2, ay: (frame.height - view.height * k) / 2, sx: k, sy: k };
}

/** A window rectangle in the picture's pixels. */
export function mapRect(m: Mapping, r: Rect): Rect {
  return { x: m.ax + r.x * m.sx, y: m.ay + r.y * m.sy, width: r.width * m.sx, height: r.height * m.sy };
}

/**
 * Our frame's red in the picture, in light and dark mode (#FF3B30, #FF453A),
 * also blended a little with what is next to it. Never pure red (#FF0000) or
 * our label's darker red: a page's own red is mostly one of those.
 */
export function isFrameRed(r: number, g: number, b: number): boolean {
  return r >= 160 && r - g >= 90 && r - b >= 90 && g >= 18 && b >= 8;
}

/** How far apart two mappings put the frame's box, at worst, in picture pixels. */
export function mappingDistance(a: Mapping, b: Mapping, box: Rect): number {
  const xs = [box.x, box.x + box.width];
  const ys = [box.y, box.y + box.height];
  return Math.max(...xs.map((x) => Math.abs(a.ax + a.sx * x - (b.ax + b.sx * x))), ...ys.map((y) => Math.abs(a.ay + a.sy * y - (b.ay + b.sy * y))));
}

type Side = 'top' | 'bottom' | 'left' | 'right';

/**
 * One side of the frame that the window shows whole: its line's centre (CSS
 * pixels, across it), and the part of it along that is straight (between
 * the rounded corners, or the window's edges where the line runs past them),
 * with which of its ends the window cuts.
 */
type Line = { side: Side; across: number; from: number; to: number; cutFrom: boolean; cutTo: boolean };

/** The sides of the frame the window shows. */
export function visibleLines(mark: FrameMark): Line[] {
  const { box, line, radius, clip } = mark;
  const out: Line[] = [];
  const right = box.x + box.width;
  const bottom = box.y + box.height;
  const clipRight = clip.x + clip.width;
  const clipBottom = clip.y + clip.height;
  // Along: from the corner's end, or the window's edge where the line runs past it.
  const span = (start: number, end: number, lo: number, hi: number) => {
    const cutFrom = start < lo;
    const cutTo = end > hi;
    return { from: cutFrom ? lo : start + radius, to: cutTo ? hi : end - radius, cutFrom, cutTo };
  };
  const minLength = Math.max(8, line * 4);
  const horizontal = span(box.x, right, clip.x, clipRight);
  if (horizontal.to - horizontal.from >= minLength) {
    if (box.y >= clip.y && box.y + line <= clipBottom) out.push({ side: 'top', across: box.y + line / 2, ...horizontal });
    if (bottom - line >= clip.y && bottom <= clipBottom) out.push({ side: 'bottom', across: bottom - line / 2, ...horizontal });
  }
  const vertical = span(box.y, bottom, clip.y, clipBottom);
  if (vertical.to - vertical.from >= minLength) {
    if (box.x >= clip.x && box.x + line <= clipRight) out.push({ side: 'left', across: box.x + line / 2, ...vertical });
    if (right - line >= clip.x && right <= clipRight) out.push({ side: 'right', across: right - line / 2, ...vertical });
  }
  return out;
}

const isHorizontal = (s: Side) => s === 'top' || s === 'bottom';

/** Reads the picture at a pixel: RGB, or null outside what was read. */
export type PixelAt = (x: number, y: number) => readonly [number, number, number] | null;

/** One reader over several parts of the picture. */
export function pixelsAt(parts: readonly Pixels[]): PixelAt {
  return (x, y) => {
    for (const p of parts) {
      const px = x - p.x;
      const py = y - p.y;
      if (px < 0 || py < 0 || px >= p.width || py >= p.height) continue;
      const i = (py * p.width + px) * 4;
      return [p.data[i]!, p.data[i + 1]!, p.data[i + 2]!];
    }
    return null;
  };
}

const SAMPLES = 16;

/** How far either side of the line's centre (picture pixels) the check looks for what is not the line. */
function offLine(line: number, s: number): number {
  return (line * s) / 2 + Math.max(2, 1.5 * s);
}

/** The parts of the picture `frameIsAt` reads, for one mapping: a thin strip along each side. */
export function checkStrips(mark: FrameMark, m: Mapping, frame: Size): Rect[] {
  return visibleLines(mark).flatMap((l) => {
    const h = isHorizontal(l.side);
    const s = h ? m.sy : m.sx;
    const along = h ? m.sx : m.sy;
    const a = h ? m.ay : m.ax;
    const b = h ? m.ax : m.ay;
    const centre = a + l.across * s;
    const reach = offLine(mark.line, s) + 2;
    const start = b + l.from * along - 4;
    const end = b + l.to * along + 4;
    const r = h ? { x: start, y: centre - reach, width: end - start, height: reach * 2 } : { x: centre - reach, y: start, width: reach * 2, height: end - start };
    const clipped = clampRect(r, frame);
    return clipped ? [clipped] : [];
  });
}

/** A rectangle grown to whole pixels and cut to the picture, or null when none of it is in the picture. */
export function clampRect(r: Rect, frame: Size): Rect | null {
  const x1 = Math.max(0, Math.floor(r.x));
  const y1 = Math.max(0, Math.floor(r.y));
  const x2 = Math.min(frame.width, Math.ceil(r.x + r.width));
  const y2 = Math.min(frame.height, Math.ceil(r.y + r.height));
  return x2 > x1 && y2 > y1 ? { x: x1, y: y1, width: x2 - x1, height: y2 - y1 } : null;
}

/**
 * Is our frame where this mapping says, side by side (in the order of
 * visibleLines)? Along each side the window shows, the line is red at its
 * centre and the page is not red on both sides of it (a red part of the page
 * is no line; red on one side only is the page's next to our line); where
 * the window cuts the line, the line runs right to the window's edge and
 * stops there. A side passes when most of it does.
 */
export function frameSides(at: PixelAt, mark: FrameMark, m: Mapping): boolean[] {
  const red = (x: number, y: number): boolean | null => {
    const px = at(Math.round(x), Math.round(y));
    return px ? isFrameRed(px[0], px[1], px[2]) : null;
  };
  return visibleLines(mark).map((l) => {
    const h = isHorizontal(l.side);
    const s = h ? m.sy : m.sx;
    const along = h ? m.sx : m.sy;
    const a = h ? m.ay : m.ax;
    const b = h ? m.ax : m.ay;
    const centre = a + l.across * s;
    const off = offLine(mark.line, s);
    const point = (u: number, v: number) => (h ? red(u, v) : red(v, u));
    // A thin line may fall between two pixels: its centre is the reddest of the pixels around it.
    const onLine = (u: number) => [0, -1, 1].some((d) => point(u, centre - 0.5 + d * Math.min(1, (mark.line * s) / 3)) === true);
    let pass = 0;
    let count = 0;
    for (let i = 0; i < SAMPLES; i++) {
      const u = b + (l.from + ((l.to - l.from) * (i + 0.5)) / SAMPLES) * along;
      const before = point(u, centre - off);
      const after = point(u, centre + off);
      if (before === null && after === null) continue;
      count++;
      if (onLine(u) && !(before === true && after === true)) pass++;
    }
    if (!count || pass < count * 0.6) return false;
    // Where the window cuts the line, it reaches the window's edge and the picture shows no more of it past that.
    for (const [cut, edge, sign] of [
      [l.cutFrom, l.from, -1],
      [l.cutTo, l.to, 1],
    ] as const) {
      if (!cut) continue;
      const u = b + edge * along;
      if (!onLine(u - sign * Math.max(1.5, along))) return false;
      if (point(u + sign * Math.max(3, along * 1.5), centre) === true) return false;
    }
    return true;
  });
}

/**
 * Is our frame where this mapping says? Every side the window shows passes
 * (frameSides), but for those in `ignore`: sides known to fail the check
 * where the frame is (something of the page's covers them, say). At least
 * one side must count.
 */
export function frameIsAt(at: PixelAt, mark: FrameMark, m: Mapping, ignore: ReadonlySet<Side> = new Set()): boolean {
  const lines = visibleLines(mark);
  const sides = frameSides(at, mark, m);
  let counted = 0;
  for (const [i, l] of lines.entries()) {
    if (ignore.has(l.side)) continue;
    if (!sides[i]) return false;
    counted++;
  }
  return counted > 0;
}

/** A straight red line found in the picture: its centre across, its ends along (picture pixels), and how thick it is. */
type Found = { across: number; from: number; to: number; thick: number };

/** Which pixels are our frame's red, one byte each. */
export function redMask(p: Pixels): Uint8Array {
  const red = new Uint8Array(p.width * p.height);
  for (let i = 0, j = 0; j < red.length; i += 4, j++) red[j] = isFrameRed(p.data[i]!, p.data[i + 1]!, p.data[i + 2]!) ? 1 : 0;
  return red;
}

/** Every second pixel along a line is enough to follow it. */
const STEP = 2;

/**
 * Thin red lines in the pixels, one way: runs of frame red across the way
 * (no thicker than `thickest`), lined up along it, at least `shortest`
 * pixels long, allowing gaps of a few pixels. The longest few.
 */
export function findLines(p: Pixels, red: Uint8Array, horizontal: boolean, thickest: number, shortest: number): Found[] {
  const W = p.width;
  const nAlong = horizontal ? W : p.height;
  const nAcross = horizontal ? p.height : W;
  const steps = Math.ceil(nAlong / STEP);
  // For each place along (every STEP pixels), the runs across: their centre (in half pixels, plus one) and thickness.
  const centres = new Uint16Array(steps * nAcross);
  const thick = new Uint8Array(steps * nAcross);
  for (let k = 0; k < steps; k++) {
    const u = k * STEP;
    const at = horizontal ? (v: number) => red[v * W + u]! : (v: number) => red[u * W + v]!;
    let v = 0;
    while (v < nAcross) {
      if (!at(v)) {
        v++;
        continue;
      }
      let e = v;
      while (e < nAcross && at(e)) e++;
      const t = e - v;
      if (t <= thickest && t < 256) {
        const row = Math.min(nAcross - 1, Math.floor(v + t / 2));
        centres[k * nAcross + row] = 2 * v + t + 1;
        thick[k * nAcross + row] = t;
      }
      v = e;
    }
  }
  // Rows (across) where runs line up along: each stretch with gaps of at most 4 pixels.
  const out: Array<Found & { n: number }> = [];
  for (let v = 0; v < nAcross; v++) {
    let start = -1;
    let last = -1;
    let sum = 0;
    let sumT = 0;
    let n = 0;
    const close = () => {
      if (start >= 0 && (last - start) * STEP + 1 >= shortest) out.push({ across: sum / n, from: start * STEP, to: last * STEP + 1, thick: sumT / n, n });
      start = last = -1;
      sum = sumT = n = 0;
    };
    for (let k = 0; k < steps; k++) {
      let c = 0;
      let t = 0;
      for (const dv of [0, -1, 1]) {
        const vv = v + dv;
        if (vv < 0 || vv >= nAcross) continue;
        const i = k * nAcross + vv;
        if (thick[i]) {
          c = (centres[i]! - 1) / 2;
          t = thick[i]!;
          break;
        }
      }
      if (!t) continue;
      if (start >= 0 && (k - last) * STEP > 4) close();
      if (start < 0) start = k;
      last = k;
      sum += c;
      sumT += t;
      n++;
    }
    close();
  }
  // Neighbouring rows see the same line: keep the longest of each.
  out.sort((a, b) => b.to - b.from - (a.to - a.from));
  const kept: Array<Found & { n: number }> = [];
  for (const f of out) {
    if (kept.some((k) => Math.abs(k.across - f.across) < 3 && f.from < k.to && f.to > k.from)) continue;
    kept.push(f);
    if (kept.length >= 10) break;
  }
  // The ends to the pixel: the steps skipped every other pixel.
  const redAt = (u: number, v: number) => u >= 0 && u < nAlong && v >= 0 && v < nAcross && red[horizontal ? v * W + u : u * W + v] === 1;
  for (const f of kept) {
    const v = Math.floor(f.across);
    const lit = (u: number) => [v - 1, v, v + 1].some((vv) => redAt(u, vv));
    for (let i = 1; i < STEP && lit(f.from - 1); i++) f.from--;
    for (let i = 1; i < STEP && lit(f.to); i++) f.to++;
  }
  const offAcross = horizontal ? p.y : p.x;
  const offAlong = horizontal ? p.x : p.y;
  return kept.map((f) => ({ across: f.across + offAcross, from: f.from + offAlong, to: f.to + offAlong, thick: f.thick }));
}

/** Fits offset and scale to (CSS, picture) pairs; one pair gives the offset for a given scale. */
function fit(refs: Array<[number, number]>, scale: number | null): { a: number; s: number; span: boolean } | null {
  if (!refs.length) return null;
  const cs = refs.map((r) => r[0]);
  const span = Math.max(...cs) - Math.min(...cs) >= 16;
  if (span) {
    const n = refs.length;
    const mx = cs.reduce((a, b) => a + b, 0) / n;
    const my = refs.reduce((a, r) => a + r[1], 0) / n;
    let sxy = 0;
    let sxx = 0;
    for (const [c, p] of refs) {
      sxy += (c - mx) * (p - my);
      sxx += (c - mx) ** 2;
    }
    const s = sxy / sxx;
    return { a: my - s * mx, s, span };
  }
  if (scale === null) return null;
  return { a: refs.reduce((a, r) => a + r[1] - scale * r[0], 0) / refs.length, s: scale, span };
}

/**
 * Finds our frame in a part of the picture and works out the mapping from
 * it, near `guess` (the mapping believed so far). Each side the window shows
 * is matched to a thin red line, or to none (something may cover it); the
 * lines' centres, and their ends where the window cuts them, place the
 * frame. A match needs two sides at least, lines as thick as the frame's
 * line at its scale, as long as its sides, ends where its corners or the
 * window's edges are, and a shape like the frame's. Null when nothing in the
 * picture is our frame.
 */
export function findFrame(p: Pixels, mark: FrameMark, guess: Mapping): Mapping | null {
  const lines = visibleLines(mark);
  if (lines.length < 2 && !lines.some((l) => l.cutFrom || l.cutTo)) return null;
  const sMax = Math.max(guess.sx, guess.sy) * 3;
  const sMin = Math.min(guess.sx, guess.sy) / 3;
  const thickest = Math.ceil(mark.line * sMax) + 3;
  const lengthOf = (l: Line) => (l.to - l.from) * sMin * 0.6;
  const hs = lines.filter((l) => isHorizontal(l.side));
  const vs = lines.filter((l) => !isHorizontal(l.side));
  const shortestH = hs.length ? Math.max(12, Math.min(...hs.map(lengthOf))) : 0;
  const shortestV = vs.length ? Math.max(12, Math.min(...vs.map(lengthOf))) : 0;
  const red = redMask(p);
  const foundH = hs.length ? findLines(p, red, true, thickest, shortestH) : [];
  const foundV = vs.length ? findLines(p, red, false, thickest, shortestV) : [];
  const options = lines.map((l) => [null, ...(isHorizontal(l.side) ? foundH : foundV)] as Array<Found | null>);
  let best: { m: Mapping; score: number } | null = null;
  const pick: Array<Found | null> = new Array(lines.length).fill(null);
  const tryPick = () => {
    const sides = pick.filter(Boolean).length;
    if (sides < Math.min(2, lines.length)) return;
    const refsX: Array<[number, number]> = [];
    const refsY: Array<[number, number]> = [];
    lines.forEach((l, i) => {
      const f = pick[i];
      if (!f) return;
      const [across, along] = isHorizontal(l.side) ? [refsY, refsX] : [refsX, refsY];
      across.push([l.across, f.across]);
      if (l.cutFrom) along.push([l.from, f.from]);
      if (l.cutTo) along.push([l.to, f.to]);
    });
    if (!refsX.length || !refsY.length) return;
    let fx = fit(refsX, null);
    let fy = fit(refsY, null);
    if (!fx && !fy) {
      fx = fit(refsX, guess.sx);
      fy = fit(refsY, guess.sy);
    } else {
      fx ??= fit(refsX, fy!.s * (guess.sx / guess.sy));
      fy ??= fit(refsY, fx!.s * (guess.sy / guess.sx));
    }
    if (!fx || !fy) return;
    const m: Mapping = { ax: fx.a, ay: fy.a, sx: fx.s, sy: fy.s };
    if (!(m.sx >= sMin && m.sx <= sMax && m.sy >= sMin && m.sy <= sMax)) return;
    if (m.sx / m.sy > 2 || m.sy / m.sx > 2) return;
    // Every pair placed where the mapping says.
    for (const [c, px] of refsX) if (Math.abs(m.ax + m.sx * c - px) > 2.5) return;
    for (const [c, px] of refsY) if (Math.abs(m.ay + m.sy * c - px) > 2.5) return;
    let off = 0;
    for (const [i, l] of lines.entries()) {
      const f = pick[i];
      if (!f) continue;
      const h = isHorizontal(l.side);
      const s = h ? m.sy : m.sx;
      const along = h ? m.sx : m.sy;
      const b = h ? m.ax : m.ay;
      // As thick as the frame's line.
      if (Math.abs(f.thick - mark.line * s) > Math.max(1.6, 0.4 * mark.line * s)) return;
      // Its ends where the frame's corners, or the window's edges, are.
      const slack = (mark.radius + mark.line) * along + 3;
      const from = b + l.from * along;
      const to = b + l.to * along;
      if (l.cutFrom ? Math.abs(f.from - from) > 2.5 : f.from < from - slack - 2 || f.from > from + 2) return;
      if (l.cutTo ? Math.abs(f.to - to) > 2.5 : f.to > to + slack + 2 || f.to < to - 2) return;
      off += Math.abs(f.across - ((h ? m.ay : m.ax) + l.across * s));
    }
    const score = sides * 1000 - mappingDistance(m, guess, mark.box) - off * 10;
    if (!best || score > best.score) best = { m, score };
  };
  const walk = (i: number) => {
    if (i === lines.length) return tryPick();
    for (const o of options[i]!) {
      pick[i] = o;
      walk(i + 1);
    }
    pick[i] = null;
  };
  walk(0);
  return best ? (best as { m: Mapping }).m : null;
}

/** Margins inside the area's edges, in CSS pixels: until the frame is found, and once a mapping was measured. */
export const UNSURE_MARGIN = 3;
export const MEASURED_MARGIN = 1;
/** A measured mapping this close to the guess (picture pixels, at worst) is the guess. */
export const SAME_PX = 1.5;
/** How often the frame is checked while it is where it should be. While it is missing or found elsewhere, every frame. */
export const CHECK_MS = 100;
/** How often it is searched for at first; each search that finds nothing waits longer for the next, up to SEARCH_MAX_MS. */
export const SEARCH_MS = 250;
export const SEARCH_MAX_MS = 2000;
/** The frame found elsewhere must stay there this long before the cut follows it. */
export const MOVE_MS = 300;
/**
 * The frame not found for this long: the recording goes on with the mapping
 * it has, unheld. Found elsewhere and never still for this long: the cut
 * follows where it was found last.
 */
export const LOST_MS = 1000;
/** When no side of our frame can be checked where it is, it is searched for this often instead. */
export const LOST_SEARCH_MS = 1000;

/** What the recorder reads from a frame of the tab, for the calibration: strips to check the frame in, for each mapping, or a part of the picture to search. */
export type Wanted = { check: Rect[]; maps: Mapping[] } | { search: Rect } | null;

/**
 * Keeps the mapping from window CSS pixels to the tab's picture right while
 * it records. Until the frame is found, it cuts with today's guess and a
 * margin of UNSURE_MARGIN inside the area, so our frame cannot show; once
 * found where the guess says, with no margin; elsewhere, with what was
 * measured and a margin of MEASURED_MARGIN.
 *
 * Each CHECK_MS it checks the frame is still there. When not, it searches,
 * and the frames are held (the video keeps its last right picture) while the
 * frame is missing, up to LOST_MS, or found elsewhere, until it has stayed
 * MOVE_MS where it was found. Meanwhile it checks every frame, so a frame
 * back where it was, or settled where it went, lets the video go on at
 * once. A frame never found holds nothing: the recording goes on with
 * today's guess, and searches less and less often.
 *
 * A side of our frame that fails the check where a search has just found
 * the frame (the page's own red next to it, something over it) is left out
 * of the checks until the frame or the picture changes, so that it never
 * holds the video again and again.
 */
export class Calibration {
  private map: Mapping | null = null;
  private state: 'guess' | 'exact' | 'measured' = 'guess';
  private frame: Size | null = null;
  private checkedAt = -Infinity;
  private searchedAt = -Infinity;
  private force = true;
  /** The frame found elsewhere: where, since when there, and since when it has been elsewhere. */
  private pending: { map: Mapping; since: number; first: number } | null = null;
  private lostSince: number | null = null;
  private gaveUp = false;
  private confirmed = false;
  /** Searches in a row that found nothing. */
  private misses = 0;
  /** Sides of the frame the check leaves out, and the sides that failed the last check (for the search it asked for). */
  private ignore = new Set<Side>();
  private failed: Side[] | null = null;
  /** When the frame was last seen where the mapping says (ms): the frames until then are right. */
  goodAt = -Infinity;

  constructor(
    private view: Size,
    private mark: FrameMark | null,
  ) {}

  /** The window is another size. */
  setView(view: Size) {
    if (view.width === this.view.width && view.height === this.view.height) return;
    this.view = view;
    // Today's guess follows the window; a measured mapping is measured again.
    if (this.frame && this.state !== 'measured') {
      this.map = assumedMapping(this.frame, view);
      this.state = 'guess';
    }
    this.again();
  }

  /** Where the page now draws our frame, or null while it is hidden. */
  setMark(mark: FrameMark | null) {
    const same = mark && this.mark && JSON.stringify(mark) === JSON.stringify(this.mark);
    this.mark = mark;
    if (!same) this.again();
  }

  private again() {
    this.force = true;
    this.pending = null;
    this.lostSince = null;
    this.gaveUp = false;
    this.misses = 0;
    this.ignore = new Set();
    this.failed = null;
  }

  /** What to cut this frame with. */
  placement(frame: Size): Placement {
    this.size(frame);
    const map = this.map!;
    const k = Math.min(map.sx, map.sy);
    const margin = this.state === 'exact' ? 0 : this.state === 'measured' && this.confirmed ? Math.ceil(MEASURED_MARGIN * k) : Math.ceil(UNSURE_MARGIN * k);
    return { map, margin };
  }

  /**
   * The picture is another size: until the frame is found again, the page
   * keeps the place and scale it had (Chrome's picture of a shared tab
   * shrinks with the page as its sharing bar comes, before the page hears
   * of it), or before any was found, today's guess.
   */
  private size(frame: Size) {
    if (this.frame && this.frame.width === frame.width && this.frame.height === frame.height) return;
    this.frame = frame;
    if (!this.map || !this.confirmed) this.map = assumedMapping(frame, this.view);
    else if (this.state === 'exact') this.state = 'guess';
    this.again();
  }

  /** Unsure where the frame is: it is checked every frame. */
  private get unsure(): boolean {
    return Boolean(this.pending) || (this.lostSince !== null && !this.gaveUp);
  }

  /** The sides the check can count on. None: the frame is searched for instead, now and then. */
  private get checkable(): boolean {
    return Boolean(this.mark) && visibleLines(this.mark!).some((l) => !this.ignore.has(l.side));
  }

  /** What to read from the frame that came at `now`: the strips to check the frame in, a part of the picture to search, or nothing. */
  wants(now: number, frame: Size): Wanted {
    this.size(frame);
    if (!this.mark || !visibleLines(this.mark).length) return null;
    const due = this.force || this.unsure || now - this.checkedAt >= CHECK_MS;
    if (!due) return null;
    // Not confirmed yet, or a change: measure.
    if (!this.confirmed || (this.force && this.state !== 'exact')) return this.searchNow(now) ? { search: this.searchRect(frame) } : null;
    if (!this.checkable) return this.force || now - this.searchedAt >= LOST_SEARCH_MS ? { search: this.searchRect(frame) } : null;
    const maps = this.pending ? [this.map!, this.pending.map] : [this.map!];
    return { check: maps.flatMap((m) => checkStrips(this.mark!, m, frame)), maps };
  }

  private searchNow(now: number): boolean {
    const every = Math.min(SEARCH_MAX_MS, SEARCH_MS * 2 ** Math.max(0, this.misses - 3));
    return this.force || now - this.searchedAt >= every;
  }

  private searchRect(frame: Size): Rect {
    const box = mapRect(this.map!, this.mark!.box);
    const grow = Math.max(64, 0.25 * Math.max(frame.width, frame.height));
    return clampRect({ x: box.x - grow, y: box.y - grow, width: box.width + grow * 2, height: box.height + grow * 2 }, frame) ?? { x: 0, y: 0, ...frame };
  }

  /**
   * The strips read for `wants`, for the mappings it named: the one the cut
   * uses, then where the frame was found elsewhere. A frame at neither asks
   * for a search (`search`), in the same frame.
   */
  checked(now: number, frame: Size, at: PixelAt, maps: readonly Mapping[]): { search?: Rect } {
    this.checkedAt = now;
    this.force = false;
    this.failed = null;
    if (!this.mark) return {};
    const lines = visibleLines(this.mark);
    const [map, elsewhere] = maps;
    const sides = map ? frameSides(at, this.mark, map) : [];
    const here = lines.some((l) => !this.ignore.has(l.side)) && lines.every((l, i) => this.ignore.has(l.side) || sides[i]);
    if (map === this.map && here) {
      // Where it should be: back, or never gone.
      this.pending = null;
      this.lostSince = null;
      this.gaveUp = false;
      this.goodAt = now;
      return {};
    }
    if (this.pending && elsewhere === this.pending.map && frameIsAt(at, this.mark, elsewhere, this.ignore)) {
      // Still where it went: once it has stayed MOVE_MS, the cut follows it.
      this.lostSince = null;
      if (now - this.pending.since >= MOVE_MS) this.settle(elsewhere, 'measured');
      return {};
    }
    if (map === this.map) this.failed = lines.filter((l, i) => !this.ignore.has(l.side) && !sides[i]).map((l) => l.side);
    if (this.searchNow(now)) return { search: this.searchRect(frame) };
    this.missing(now);
    return {};
  }

  /** The part of the picture read for a search. */
  searched(now: number, frame: Size, pixels: Pixels) {
    this.checkedAt = this.searchedAt = now;
    this.force = false;
    const failed = this.failed;
    this.failed = null;
    if (!this.mark) return;
    const guess = assumedMapping(frame, this.view);
    const found = findFrame(pixels, this.mark, this.map ?? guess);
    if (!found) {
      this.misses++;
      return this.missing(now);
    }
    this.misses = 0;
    this.lostSince = null;
    this.gaveUp = false;
    const box = this.mark.box;
    // The check said the frame was not here, and it is: the sides that failed are left out of the checks from now on.
    if (failed && this.confirmed && mappingDistance(found, this.map!, box) <= SAME_PX) for (const side of failed) this.ignore.add(side);
    // Where today's guess says: the guess, exactly.
    if (mappingDistance(found, guess, box) <= SAME_PX) return this.settle(guess, 'exact');
    // Where it was: the same mapping.
    if (this.confirmed && mappingDistance(found, this.map!, box) <= SAME_PX) return this.settle(this.map!, this.state);
    // The very first find, before any frame went in: at once.
    if (!this.confirmed) return this.settle(found, 'measured');
    // Elsewhere: it must stay there a moment before the cut follows, the frames held meanwhile.
    if (!this.pending) this.pending = { map: found, since: now, first: now };
    else if (mappingDistance(this.pending.map, found, box) > SAME_PX) this.pending = { map: found, since: now, first: this.pending.first };
    else if (now - this.pending.since >= MOVE_MS) this.settle(this.pending.map, 'measured');
  }

  private settle(map: Mapping, state: 'exact' | 'measured' | 'guess') {
    if (!this.pending) this.goodAt = this.searchedAt;
    this.map = map;
    this.state = state === 'guess' ? 'measured' : state;
    this.confirmed = true;
    this.pending = null;
  }

  /**
   * The frame is not where it should be, nor found elsewhere. Before it was
   * ever found, nothing is held: the cut is today's guess with its margin.
   */
  private missing(now: number) {
    if (this.confirmed && !this.gaveUp) this.lostSince ??= now;
  }

  /**
   * Are the frames that come at `now` held? While the frame is found
   * elsewhere and has not stayed there long enough, up to LOST_MS: then the
   * cut follows where it was found last. And while it is missing, up to
   * LOST_MS: then the recording goes on with the mapping it has.
   */
  held(now: number): boolean {
    if (this.pending && now - this.pending.first >= LOST_MS) this.settle(this.pending.map, 'measured');
    if (this.lostSince !== null && !this.gaveUp && now - this.lostSince >= LOST_MS) this.gaveUp = true;
    if (this.pending) return true;
    return this.lostSince !== null && !this.gaveUp;
  }

  /** For tests and logs: how sure the mapping is. */
  get status(): 'guess' | 'exact' | 'measured' {
    return this.confirmed ? this.state : 'guess';
  }
}

/**
 * One frame of the tab through the calibration, as the recorder runs it:
 * reads what the calibration wants from the frame (`read`), and while our
 * frame is elsewhere or missing, holds the video's frames (`painter`) from
 * the last one known right, at most `before` ms back. A read that fails is
 * thrown on, after the hold.
 */
export function calibrateFrame(c: Calibration, now: number, frame: Size, read: (r: Rect) => Pixels, painter: { holdFrom(from: number, now: number): void }, before: number) {
  let failed: unknown = null;
  try {
    const want = c.wants(now, frame);
    if (want && 'check' in want) {
      const r = c.checked(now, frame, pixelsAt(want.check.map(read)), want.maps);
      if (r.search) c.searched(now, frame, read(r.search));
    } else if (want) c.searched(now, frame, read(want.search));
  } catch (e) {
    failed = e;
  }
  if (c.held(now)) painter.holdFrom(Math.max(c.goodAt + 0.001, now - before), now);
  if (failed) throw failed;
}
