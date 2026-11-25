// Record scrolls the page only when it has to: never when the area, as it
// will be recorded (cut to the window, with room for the red label and the
// Motion bar), is in view already; else by the least that brings it in.

import { recordedRect, scrollToRecord } from '../../src/shared/recording';
import type { Rect } from '../../src/shared/messages';
import { LABEL_ROOM } from '../../src/content/ui/areaFrame';
import { BAND } from '../../src/content/ui/motionBar';

const view = { width: 1280, height: 800 };
const room = { label: LABEL_ROOM, bar: BAND };
const moved = (r: Rect, d: { dx: number; dy: number } | null): Rect => (d ? { ...r, x: r.x - d.dx, y: r.y - d.dy } : r);

describe('the scroll before Record', () => {
  it('is none for an area in view, wherever in the window it is', () => {
    expect(scrollToRecord({ x: 100, y: 120, width: 400, height: 300 }, view, room)).toBeNull();
    // At the very top, the label goes under it.
    expect(scrollToRecord({ x: 0, y: 0, width: 400, height: 300 }, view, room)).toBeNull();
    // Down by the bar's band: the bar goes to the top.
    expect(scrollToRecord({ x: 100, y: 480, width: 400, height: 300 }, view, room)).toBeNull();
    // Right up against the right edge.
    expect(scrollToRecord({ x: 880, y: 120, width: 400, height: 300 }, view, room)).toBeNull();
  });

  it('is none for a part bigger than the window that already fills what can be recorded', () => {
    // An 800 × 2000 part from the top of the window down: recorded from below the label to above the bar.
    expect(scrollToRecord({ x: 240, y: 0, width: 800, height: 2000 }, view, room)).toBeNull();
    // Scrolled into its middle.
    expect(scrollToRecord({ x: 240, y: -900, width: 800, height: 2000 }, view, room)).toBeNull();
    // Wider than the window, its left edge out of it.
    expect(scrollToRecord({ x: -60, y: 0, width: 1400, height: 2000 }, view, room)).toBeNull();
  });

  it('is the least that brings an area cut by the window into it whole', () => {
    // 50 px of it above the window: up by 50, no more, and never sideways.
    expect(scrollToRecord({ x: 100, y: -50, width: 400, height: 300 }, view, room)).toEqual({ dx: 0, dy: -50 });
    // 30 px of it below the window: down 30, and the bar then goes to the top.
    const low = { x: 100, y: 530, width: 400, height: 300 };
    const d = scrollToRecord(low, view, room)!;
    expect(d).toEqual({ dx: 0, dy: 30 });
    expect(recordedRect(moved(low, d), view, room)).toEqual({ ...moved(low, d) });
    // 40 px past the right edge: right by 40 only.
    expect(scrollToRecord({ x: 920, y: 120, width: 400, height: 300 }, view, room)).toEqual({ dx: 40, dy: 0 });
  });

  it('is the least that fills the window with a part bigger than it', () => {
    // The part starts 300 px down: the page moves up just enough that the window
    // shows as much of it as can be recorded, down to the window's bottom, with the bar at the top.
    const tall = { x: 240, y: 300, width: 800, height: 2000 };
    const d = scrollToRecord(tall, view, room)!;
    expect(d).toEqual({ dx: 0, dy: 300 - (view.height - (view.height - LABEL_ROOM - BAND)) });
    expect(recordedRect(moved(tall, d), view, room)!.height).toBe(view.height - LABEL_ROOM - BAND);
    // One pixel less is not enough.
    expect(recordedRect(moved(tall, { dx: 0, dy: d.dy - 1 }), view, room)!.height).toBeLessThan(view.height - LABEL_ROOM - BAND);
    // Wider than the window and 240 px in from its left: left by 240.
    expect(scrollToRecord({ x: 240, y: 0, width: 1400, height: 2000 }, view, room)).toEqual({ dx: 240, dy: 0 });
  });

  it('brings in an area that is out of the window', () => {
    const d = scrollToRecord({ x: 100, y: 1500, width: 400, height: 300 }, view, room)!;
    expect(d.dx).toBe(0);
    const after = moved({ x: 100, y: 1500, width: 400, height: 300 }, d);
    expect(recordedRect(after, view, room)).toEqual(after);
    // The least: its bottom ends where the window shows it whole.
    expect(after.y + after.height).toBeGreaterThan(view.height - BAND - LABEL_ROOM);
  });
});
