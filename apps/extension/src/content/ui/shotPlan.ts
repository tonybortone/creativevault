// Which of our UI may stay on screen while a screenshot is taken. Only what
// would be in the captured rectangle leaves it, so the save card and its
// fill stay in view through a save. A card or bar over that rectangle moves
// just clear of it, the shortest way that keeps it whole in the window; what
// cannot move (the outline on the part, a label) or finds no clear place
// hides for that one capture. Everything here is in window coordinates.

import { overlaps } from '../../shared/crop';
import type { Rect } from '../../shared/messages';

export interface ShotItem {
  /** The element's own box, with what it holds. */
  rect: Rect;
  /** Where it paints: rect and its shadow. */
  paint: Rect;
  /** A card or a bar, which may move aside; the rest only hides. */
  movable: boolean;
}

export type ShotPlace = { do: 'keep' } | { do: 'hide' } | { do: 'move'; dx: number; dy: number };

interface Size {
  width: number;
  height: number;
}

const shift = (r: Rect, dx: number, dy: number): Rect => ({ x: r.x + dx, y: r.y + dy, width: r.width, height: r.height });
const inWindow = (r: Rect, view: Size) => r.x >= 0 && r.y >= 0 && r.x + r.width <= view.width && r.y + r.height <= view.height;
const onScreen = (r: Rect, view: Size) => overlaps(r, { x: 0, y: 0, ...view });

/** For each item: kept as it is, moved by dx and dy, or hidden for the capture of `avoid`. */
export function planShot(items: ShotItem[], avoid: Rect[], view: Size): ShotPlace[] {
  return items.map((item) => {
    if (!onScreen(item.paint, view) || !avoid.some((a) => overlaps(item.paint, a))) return { do: 'keep' };
    if (!item.movable) return { do: 'hide' };
    // Just past an edge of a rectangle, on each of its four sides.
    const { rect, paint } = item;
    const tries: [number, number][] = [];
    for (const a of avoid) {
      tries.push([0, a.y - (paint.y + paint.height)], [0, a.y + a.height - paint.y], [a.x - (paint.x + paint.width), 0], [a.x + a.width - paint.x, 0]);
    }
    let best: [number, number] | null = null;
    for (const [dx, dy] of tries) {
      if (!inWindow(shift(rect, dx, dy), view)) continue;
      const moved = shift(paint, dx, dy);
      if (avoid.some((a) => overlaps(moved, a))) continue;
      if (!best || Math.abs(dx) + Math.abs(dy) < Math.abs(best[0]) + Math.abs(best[1])) best = [dx, dy];
    }
    return best ? { do: 'move', dx: best[0], dy: best[1] } : { do: 'hide' };
  });
}

/** Where the UI left on screen paints, moved where it moved and cut to the window: the places a patch must fill. */
export function shownBoxes(items: ShotItem[], plan: ShotPlace[], view: Size): Rect[] {
  const out: Rect[] = [];
  items.forEach((item, i) => {
    const place = plan[i] ?? { do: 'keep' };
    if (place.do === 'hide') return;
    const r = place.do === 'move' ? shift(item.paint, place.dx, place.dy) : item.paint;
    const x = Math.max(0, r.x);
    const y = Math.max(0, r.y);
    const width = Math.min(view.width, r.x + r.width) - x;
    const height = Math.min(view.height, r.y + r.height) - y;
    if (width > 0 && height > 0) out.push({ x, y, width, height });
  });
  return out;
}

/**
 * A full size capture through the debugger lays the page out as tall as
 * the part, so where a fixed element lands down it is Chrome's to say;
 * across, it stays where it is. The whole column of the part, top to
 * bottom, is what such a capture may save.
 */
export function columnOf(r: Rect): Rect {
  const far = 1e7;
  return { x: r.x, y: -far, width: r.width, height: 2 * far };
}
