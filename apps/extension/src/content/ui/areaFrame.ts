// The frame of an Area: a dashed rectangle just outside the area, with four
// corner and four edge handles, and its label above it ("Area · 520 × 150")
// with a small Save button. While Motion records the area, the same frame
// turns red ("Recording this area · 0:03"). The frame sits outside the area,
// far enough that a pixel of rounding never puts it in the picture or the
// video, and the recorder finds it in the tab's picture to know where the
// page is (shared/calibrate): mark() says where it is drawn.

import { h } from '../../ui/dom';
import type { Rect } from '../../shared/messages';

const HANDLES = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w'] as const;
/** The frame's outer edge sits this far outside the area, so its line leaves 4 px of the page clear around it (3 px at 1x, where the line is 3 px). */
export const OUTSIDE = 6;
/** The frame's line, and its corners' radius (styles.ts draws them). */
export const LINE = 2;
export const RADIUS = 4;

/**
 * The red frame's line while Motion records, in CSS pixels: 2, but 3 below
 * 1.5x. The tab's picture keeps colour for each two by two of its pixels
 * (4:2:0), and a line of two pixels that starts on an odd one shares each
 * of those with the page next to it, which takes its red away: at three,
 * some of it always fills one, and the recorder can find it.
 */
export function recordingLine(dpr: number): number {
  return (dpr || 1) < 1.5 ? 3 : LINE;
}
/** The label keeps this far inside the window's left, top and bottom edges. */
const PAD = 4;
/** And this far inside its right edge. */
const RIGHT = 8;
/** The room the label leaves between itself and a bar. */
const GAP = 8;
/** The room the label takes above the frame, as tall as the label with Save. */
const ABOVE = 32;
/** The room above an area (or below it, while recording) that the label needs to sit outside it, as show() places it. */
export const LABEL_ROOM = OUTSIDE + ABOVE + PAD;

export class AreaFrame {
  readonly box: HTMLDivElement;
  readonly label: HTMLDivElement;
  private readonly text: HTMLSpanElement;
  private readonly save: HTMLButtonElement;
  /** The frame's border box, window coordinates, as last placed. */
  private placed: Rect | null = null;
  /** Its line, as last placed. */
  private line = LINE;

  constructor(
    private readonly passive: HTMLElement,
    private readonly layer: HTMLElement,
    onSave: () => void,
  ) {
    this.box = h('div', { class: 'cv-area', 'data-testid': 'cv-area' }, ...HANDLES.map((at) => h('i', { class: 'cv-area-handle', 'data-at': at }))) as HTMLDivElement;
    this.text = h('span', {}) as HTMLSpanElement;
    this.save = h('button', { type: 'button', class: 'cv-area-save', 'data-testid': 'cv-area-save', onclick: (e: Event) => e.isTrusted && onSave() }, 'Save') as HTMLButtonElement;
    this.label = h('div', { class: 'cv-area-label', 'data-testid': 'cv-area-label' }, this.text, this.save) as HTMLDivElement;
  }

  /**
   * Places the frame around `area` (window coordinates), and its label where
   * it is always in sight (see place). `save` false hides the Save button
   * (while drawing).
   */
  show(area: Rect, words: string, options: { save?: boolean; recording?: boolean } = {}) {
    if (!this.box.isConnected) this.passive.append(this.box);
    if (!this.label.isConnected) this.layer.append(this.label);
    const b = this.box.style;
    b.transform = `translate(${area.x - OUTSIDE}px, ${area.y - OUTSIDE}px)`;
    b.width = `${area.width + OUTSIDE * 2}px`;
    b.height = `${area.height + OUTSIDE * 2}px`;
    this.placed = { x: area.x - OUTSIDE, y: area.y - OUTSIDE, width: area.width + OUTSIDE * 2, height: area.height + OUTSIDE * 2 };
    this.line = options.recording ? recordingLine(window.devicePixelRatio) : LINE;
    b.borderWidth = options.recording ? `${this.line}px` : '';
    this.text.textContent = words;
    this.save.hidden = options.save === false;
    for (const el of [this.box, this.label]) el.toggleAttribute('data-recording', Boolean(options.recording));
    const { x, y } = this.place(area, Boolean(options.recording));
    this.label.style.transform = `translate(${x}px, ${y}px)`;
  }

  /**
   * Where the label goes, always fully inside the window: above the frame;
   * else below it while recording, so the label stays out of the video; else
   * inside the visible top of the area (just inside the window's top when the
   * area starts above it). It keeps clear of the bars and never runs off the
   * right edge. While recording it moves beside a bar rather than onto the
   * area, and covers a bar only when nothing else is left.
   */
  private place(area: Rect, recording: boolean): { x: number; y: number } {
    const { width, height } = this.label.getBoundingClientRect();
    const windowWidth = this.layer.clientWidth || window.innerWidth;
    const windowHeight = this.layer.clientHeight || window.innerHeight;
    const lowest = windowHeight - PAD - height;
    const rightmost = windowWidth - RIGHT - width;
    const above = area.y - OUTSIDE - Math.max(ABOVE, height);
    const below = area.y + area.height + OUTSIDE + 8;
    const x = Math.max(PAD, Math.min(area.x - OUTSIDE, rightmost));
    const bars = this.bars();
    const covers = (r: (typeof bars)[number], x: number, y: number) => x < r.right && x + width > r.left && y < r.bottom && y + height > r.top;
    const onBar = (x: number, y: number) => bars.some((r) => covers(r, x, y));
    if (recording) {
      // Above or below the frame, never on the area, so the label is not in
      // the video. Beside a bar rather than on it.
      const ys = [above, below].filter((y) => y >= PAD && y <= lowest);
      const xs = [x, ...bars.flatMap((r) => [r.left - GAP - width, r.right + GAP])]
        .filter((at) => at >= PAD && at <= rightmost)
        .sort((a, b) => Math.abs(a - x) - Math.abs(b - x));
      for (const at of xs) for (const y of ys) if (!onBar(at, y)) return { x: at, y };
      const [outside] = ys;
      if (outside !== undefined) return { x, y: outside };
    }
    let y = above >= PAD ? above : Math.max(area.y, 0) + PAD;
    y = Math.max(PAD, Math.min(y, lowest));
    for (const r of bars) {
      if (!covers(r, x, y)) continue;
      // Above the bar when there is room, else below it.
      y = r.top - GAP - height >= PAD ? r.top - GAP - height : Math.min(r.bottom + GAP, lowest);
    }
    return { x, y };
  }

  /**
   * The visible bars, where they come to rest: a bar that has just appeared
   * rises 12 px into place, and its layout box (offsetTop) is already there.
   */
  private bars(): Array<{ left: number; right: number; top: number; bottom: number }> {
    return [...this.layer.querySelectorAll<HTMLElement>('.cv-bar:not([data-away])')].flatMap((bar) => {
      const r = bar.getBoundingClientRect();
      if (r.width <= 0) return [];
      const top = bar.offsetHeight ? bar.offsetTop : r.top;
      return [{ left: r.left, right: r.right, top, bottom: top + (bar.offsetHeight || r.height) }];
    });
  }

  /**
   * While Motion records and the window scrolls, the frame and its label are
   * hidden where they are (not removed), at once (for a wheel turn, before
   * Chrome moves the page): they follow the page a little later than it
   * moves, so for a moment they would be over the area. Shown again once the
   * page is still.
   */
  conceal(hidden: boolean) {
    for (const el of [this.box, this.label]) el.style.visibility = hidden ? 'hidden' : '';
  }

  /** Where the frame's line is drawn (window coordinates), while it is on screen and in sight; null otherwise. */
  mark(): { box: Rect; line: number; radius: number } | null {
    if (!this.placed || !this.box.isConnected || this.concealed) return null;
    return { box: { ...this.placed }, line: this.line, radius: RADIUS };
  }

  get concealed(): boolean {
    return this.label.style.visibility === 'hidden';
  }

  hide() {
    this.conceal(false);
    this.box.remove();
    this.label.remove();
  }

  get shown(): boolean {
    return this.box.isConnected;
  }
}
