// Area capture (extension-popup-area-recording 3): the rectangle a person
// draws, in page coordinates (CSS pixels from the document's top left), so
// it stays put while the page scrolls. Pure maths, unit tested; the frame
// that draws it is ui/areaFrame.ts.

import type { Rect } from '../shared/messages';

/** An area is cut at this height, as a section is (12000 CSS px). */
export const MAX_AREA_HEIGHT = 12000;
/** The smallest area, in CSS pixels, each way. */
export const MIN_AREA = 24;
/** How close to a handle or an edge the pointer grabs it, in CSS pixels. */
export const HANDLE_REACH = 8;
/** Within this many pixels of the window's top or bottom edge, a drag scrolls the page. */
export const EDGE = 32;
/** The fastest scroll step, in CSS pixels a frame, right at the edge. */
export const EDGE_STEP = 24;

export type Handle = 'nw' | 'n' | 'ne' | 'e' | 'se' | 's' | 'sw' | 'w' | 'move';
export interface Point {
  x: number;
  y: number;
}

/** The rectangle between two corners, whichever way the drag went. */
export function fromPoints(a: Point, b: Point): Rect {
  return { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), width: Math.abs(b.x - a.x), height: Math.abs(b.y - a.y) };
}

/** Which handle is under the point: a corner first, then an edge, then inside (move). Null outside. */
export function handleAt(r: Rect, p: Point, reach = HANDLE_REACH): Handle | null {
  const left = Math.abs(p.x - r.x) <= reach;
  const right = Math.abs(p.x - (r.x + r.width)) <= reach;
  const top = Math.abs(p.y - r.y) <= reach;
  const bottom = Math.abs(p.y - (r.y + r.height)) <= reach;
  const insideX = p.x >= r.x - reach && p.x <= r.x + r.width + reach;
  const insideY = p.y >= r.y - reach && p.y <= r.y + r.height + reach;
  if (!insideX || !insideY) return null;
  if (top && left) return 'nw';
  if (top && right) return 'ne';
  if (bottom && right) return 'se';
  if (bottom && left) return 'sw';
  if (top) return 'n';
  if (bottom) return 's';
  if (left) return 'w';
  if (right) return 'e';
  return p.x > r.x && p.x < r.x + r.width && p.y > r.y && p.y < r.y + r.height ? 'move' : null;
}

/**
 * The rectangle after dragging a handle by (dx, dy) from `start`. Edges stop
 * at the minimum size instead of crossing over; moving keeps the size.
 */
export function adjust(start: Rect, handle: Handle, dx: number, dy: number, min = MIN_AREA): Rect {
  if (handle === 'move') return { ...start, x: start.x + dx, y: start.y + dy };
  let left = start.x;
  let top = start.y;
  let right = start.x + start.width;
  let bottom = start.y + start.height;
  if (handle.includes('w')) left = Math.min(left + dx, right - min);
  if (handle.includes('e')) right = Math.max(right + dx, left + min);
  if (handle.includes('n')) top = Math.min(top + dy, bottom - min);
  if (handle.includes('s')) bottom = Math.max(bottom + dy, top + min);
  return { x: left, y: top, width: right - left, height: bottom - top };
}

/** Moved back inside the document, its size kept: for moving the whole rectangle. */
export function clampTo(r: Rect, doc: { width: number; height: number }): Rect {
  const width = Math.min(r.width, doc.width);
  const height = Math.min(r.height, doc.height);
  return { x: Math.min(Math.max(0, r.x), doc.width - width), y: Math.min(Math.max(0, r.y), doc.height - height), width, height };
}

/**
 * Cut where it passes the document's edges, for drawing and resizing: the
 * side being dragged stops at the edge, and the far side stays where the
 * drag started, instead of the whole rectangle sliding back in.
 */
export function cutTo(r: Rect, doc: { width: number; height: number }): Rect {
  const x = Math.min(Math.max(0, r.x), doc.width);
  const y = Math.min(Math.max(0, r.y), doc.height);
  return { x, y, width: Math.max(0, Math.min(r.x + r.width, doc.width) - x), height: Math.max(0, Math.min(r.y + r.height, doc.height) - y) };
}

/** Whole CSS pixels, as the label and the save show them. */
export function rounded(r: Rect): Rect {
  const x = Math.round(r.x);
  const y = Math.round(r.y);
  return { x, y, width: Math.round(r.x + r.width) - x, height: Math.round(r.y + r.height) - y };
}

export const bigEnough = (r: Rect, min = MIN_AREA) => r.width >= min && r.height >= min;

/**
 * How far to scroll this frame while a drag holds the pointer near the
 * window's top or bottom edge: faster the closer it gets, nothing elsewhere.
 */
export function edgeScroll(clientY: number, viewportHeight: number, edge = EDGE, step = EDGE_STEP): number {
  if (clientY < edge) return -Math.ceil(step * Math.min(1, (edge - clientY) / edge));
  if (clientY > viewportHeight - edge) return Math.ceil(step * Math.min(1, (clientY - (viewportHeight - edge)) / edge));
  return 0;
}

/** Page coordinates to the window's, at this scroll. */
export const toClient = (r: Rect, scroll: Point): Rect => ({ ...r, x: r.x - scroll.x, y: r.y - scroll.y });
/** The window's coordinates to the page's, at this scroll. */
export const toPage = (p: Point, scroll: Point): Point => ({ x: p.x + scroll.x, y: p.y + scroll.y });

/** The label on the frame: "Area · 520 × 150". */
export const areaLabel = (r: Rect) => `Area · ${Math.round(r.width)} × ${Math.round(r.height)}`;

/** True when `outer` holds all of `inner`, give or take a pixel of rounding. */
export function contains(outer: Rect, inner: Rect, slack = 1): boolean {
  return outer.x <= inner.x + slack && outer.y <= inner.y + slack && outer.x + outer.width >= inner.x + inner.width - slack && outer.y + outer.height >= inner.y + inner.height - slack;
}

/** The part of `r` that `clip` covers, or null when they do not meet. */
export function intersect(r: Rect, clip: Rect): Rect | null {
  const x = Math.max(r.x, clip.x);
  const y = Math.max(r.y, clip.y);
  const x2 = Math.min(r.x + r.width, clip.x + clip.width);
  const y2 = Math.min(r.y + r.height, clip.y + clip.height);
  return x2 > x && y2 > y ? { x, y, width: x2 - x, height: y2 - y } : null;
}

const ARROWS: Record<string, Point> = { ArrowLeft: { x: -1, y: 0 }, ArrowRight: { x: 1, y: 0 }, ArrowUp: { x: 0, y: -1 }, ArrowDown: { x: 0, y: 1 } };

/**
 * The rectangle after an arrow key: moved 1 px, 10 px with Shift; with
 * Option, resized from its right and bottom edges instead, never below the
 * minimum. It stays inside the document. Null for any other key.
 */
export function nudge(r: Rect, key: string, mods: { shift?: boolean; alt?: boolean }, doc: { width: number; height: number }): Rect | null {
  const d = ARROWS[key];
  if (!d) return null;
  const step = mods.shift ? 10 : 1;
  if (mods.alt) return cutTo(adjust(r, d.x ? 'e' : 's', d.x * step, d.y * step), doc);
  return clampTo({ ...r, x: r.x + d.x * step, y: r.y + d.y * step }, doc);
}
