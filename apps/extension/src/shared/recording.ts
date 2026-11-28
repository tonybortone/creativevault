// Recording an area in Motion (extension-popup-area-recording 4): the rules
// the page, the background and the offscreen recorder share. Pure, unit
// tested. The video is only the area: the tab's frames cropped to it, at the
// page's pixel density up to 2x, longest side at most 1600 px, 30 frames a
// second, no sound, under 20 MB, and it stops by itself at 30 seconds.

import type { Rect } from './messages';
import { assumedMapping, type Placement } from './calibrate';

/** It stops by itself after this long (the founder's number). */
export const RECORD_SECONDS = 30;
/** The label counts down the last seconds. */
export const COUNTDOWN_FROM = 5;
/** The video stays under this size: the bitrate gives way, never the length. */
export const MAX_VIDEO_BYTES = 20_000_000;
/** The longest side of the video, in pixels. */
export const MAX_VIDEO_SIDE = 1600;
export const VIDEO_FPS = 30;
/** The video's pixel density follows the page's, up to this. */
const MAX_DENSITY = 2;

/**
 * The video's size in pixels: the area at the page's density (up to 2x),
 * fitted so the longest side is at most 1600, and even each way, as video
 * encoders need.
 */
export function recordingSize(area: { width: number; height: number }, dpr: number, maxSide = MAX_VIDEO_SIDE): { width: number; height: number } {
  const density = Math.min(Math.max(dpr || 1, 1), MAX_DENSITY);
  let width = area.width * density;
  let height = area.height * density;
  const fit = Math.min(1, maxSide / Math.max(width, height));
  width *= fit;
  height *= fit;
  const even = (n: number) => Math.max(2, Math.floor(n / 2) * 2);
  return { width: even(width), height: even(height) };
}

/** Bits a second that keep the longest recording under the size cap, with a tenth to spare for the container. */
export function recordingBitrate(maxBytes = MAX_VIDEO_BYTES, seconds = RECORD_SECONDS): number {
  return Math.floor(((maxBytes * 8) / seconds) * 0.9);
}

/** 0:03 */
export function clock(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}

/** The label on the red frame: the time, and in the last seconds how long is left. */
export function recordingLabel(elapsedMs: number): string {
  const left = Math.ceil((RECORD_SECONDS * 1000 - elapsedMs) / 1000);
  if (left <= COUNTDOWN_FROM) return `Recording this area · stops in ${Math.max(0, left)}`;
  return `Recording this area · ${clock(elapsedMs)}`;
}

/** True once the recording has run its 30 seconds. */
export const timeIsUp = (elapsedMs: number) => elapsedMs >= RECORD_SECONDS * 1000;

type Size = { width: number; height: number };

/**
 * What Record records: the part of the area (in the window's CSS pixels)
 * that the window shows, in whole pixels. Tab capture sees only the window,
 * so an area or a part bigger than it is cut to it. Null when none of the
 * area is in the window.
 *
 * The red label needs `room.label` pixels above or below the rectangle, and
 * the Motion bar the band of `room.bar` pixels at the bottom or the top of
 * the window, so that neither is in the video. When the cut leaves no such
 * room, the rectangle is cut a little more: below the label's room at the
 * top and above the bar's band at the bottom.
 */
export function recordedRect(area: Rect, view: Size, room = { label: 0, bar: 0 }): Rect | null {
  const cut = (top: number, bottom: number): Rect | null => {
    const x = Math.round(Math.max(0, area.x));
    const y = Math.round(Math.max(top, area.y));
    const width = Math.round(Math.min(view.width, area.x + area.width)) - x;
    const height = Math.round(Math.min(bottom, area.y + area.height)) - y;
    return width > 0 && height > 0 ? { x, y, width, height } : null;
  };
  const whole = cut(0, view.height);
  if (!whole) return null;
  const end = whole.y + whole.height;
  const label = whole.y >= room.label || end <= view.height - room.label;
  const bar = end <= view.height - room.bar || whole.y >= room.bar;
  return label && bar ? whole : cut(room.label, view.height - room.bar);
}

/**
 * How far Record scrolls the window before it records, in CSS pixels (as
 * window.scrollBy takes them), or null when the page stays where it is.
 * `area` is in the window's coordinates now. The page never moves when the
 * area, as it will be recorded (recordedRect: cut to the window, with room
 * for the label and the bar), is in view already: all of it when it can
 * fit, else as much as the window can show. Only when it is not does the
 * page scroll, by the least that brings it in, each way on its own, so an
 * area cut at one edge never moves the page the other way.
 */
export function scrollToRecord(area: Rect, view: Size, room = { label: 0, bar: 0 }): { dx: number; dy: number } | null {
  // Across: all of it when it fits the window, else the window filled.
  const fitsAcross = area.width <= view.width;
  let dx = 0;
  if (fitsAcross ? area.x < 0 : area.x > 0) dx = area.x;
  else if (fitsAcross ? area.x + area.width > view.width : area.x + area.width < view.width) dx = area.x + area.width - view.width;
  // Down: how much of it can be recorded with its top at `top`.
  const tall = (top: number) => recordedRect({ x: 0, y: top, width: 1, height: area.height }, view, room)?.height ?? 0;
  // All of it when some place in the window shows it whole, else as much as the window holds.
  const whole = [room.label, 0, room.bar, view.height - room.bar - area.height, view.height - area.height].some((top) => top >= 0 && tall(top) >= area.height);
  const want = whole ? area.height : Math.min(area.height, view.height - room.label - room.bar);
  let dy = 0;
  if (tall(area.y) < want) {
    // The nearest place that does, a pixel at a time each way.
    const reach = Math.ceil(Math.abs(area.y) + area.height + view.height);
    for (let d = 1; d <= reach; d++) {
      if (tall(area.y + d) >= want) {
        dy = -d;
        break;
      }
      if (tall(area.y - d) >= want) {
        dy = d;
        break;
      }
    }
  }
  return dx || dy ? { dx, dy } : null;
}

/**
 * How one frame of the tab is drawn on the video. `place` says where the
 * window is in the frame (window CSS pixels to frame pixels, see
 * shared/calibrate), and how many frame pixels to keep clear inside the
 * area's edges; without it, the frame shows the window (its CSS size is
 * `view`) fitted with one scale for both ways and centred, as Chrome does.
 * Only the part of the area inside the window's part of the frame is drawn
 * (`source`, in the frame's pixels), at the place and scale it has in the
 * video (`dest`, in the video's pixels); the rest of the video keeps what
 * was drawn there last. Null when none of the area is in the frame: the
 * video keeps its last picture.
 */
export function cropInFrame(area: Rect, frame: Size, view: Size, video: Size, place?: Placement): { source: Rect; dest: Rect } | null {
  const { map: m, margin } = place ?? { map: assumedMapping(frame, view), margin: 0 };
  // The area's edges in the frame's pixels, wherever they are, the margin inside them.
  const left = m.ax + area.x * m.sx + margin;
  const top = m.ay + area.y * m.sy + margin;
  const right = m.ax + (area.x + area.width) * m.sx - margin;
  const bottom = m.ay + (area.y + area.height) * m.sy - margin;
  // What of the frame is the window: never the browser's own bars around it, nor past the frame's edges.
  const minX = Math.max(0, m.ax + margin);
  const minY = Math.max(0, m.ay + margin);
  const maxX = Math.min(frame.width, m.ax + view.width * m.sx - margin);
  const maxY = Math.min(frame.height, m.ay + view.height * m.sy - margin);
  // Where the window cuts the area, the cut follows it; elsewhere it is the
  // area's edge as it is, also between two pixels of the frame (a page the
  // browser scaled), so that the area always fills the video to its edges.
  const clamp = (n: number, min: number, max: number) => {
    const at = Math.min(Math.max(min, n), max);
    return Math.abs(at - Math.round(at)) < 1e-6 ? Math.round(at) || 0 : at;
  };
  const x1 = clamp(left, minX, maxX);
  const y1 = clamp(top, minY, maxY);
  const x2 = clamp(right, minX, maxX);
  const y2 = clamp(bottom, minY, maxY);
  // Video pixels for each frame pixel of the area.
  const kx = video.width / Math.max(1e-6, right - left);
  const ky = video.height / Math.max(1e-6, bottom - top);
  const dx1 = Math.round((x1 - left) * kx);
  const dy1 = Math.round((y1 - top) * ky);
  const dx2 = Math.round((x2 - left) * kx);
  const dy2 = Math.round((y2 - top) * ky);
  if (x2 <= x1 || y2 <= y1 || dx2 <= dx1 || dy2 <= dy1) return null;
  return { source: { x: x1, y: y1, width: x2 - x1, height: y2 - y1 }, dest: { x: dx1, y: dy1, width: dx2 - dx1, height: dy2 - dy1 } };
}

/**
 * A rectangle of the window (CSS pixels of the page's layout) where the
 * screen shows it while the page is pinch zoomed: the tab's frames show the
 * zoomed part of the page across the whole window.
 */
export function inVisualViewport(r: Rect, viewport: { offsetLeft: number; offsetTop: number; scale: number }): Rect {
  const s = viewport.scale || 1;
  if (Math.abs(s - 1) < 0.001 && !viewport.offsetLeft && !viewport.offsetTop) return r;
  return { x: (r.x - viewport.offsetLeft) * s, y: (r.y - viewport.offsetTop) * s, width: r.width * s, height: r.height * s };
}

/** What the painter does to the video (the recorder's canvases; tests pass their own). */
export interface VideoCanvases {
  /** Copies the video into the spare copy. */
  hold(): void;
  /** The spare copy becomes the copy known to be right. */
  trust(): void;
  /** Puts the copy known to be right back on the video, everywhere outside `keep` (all of it when null), and inside each of `holes`. */
  restore(keep: Rect | null, holes: readonly Rect[]): void;
}

/**
 * What our UI covers of the area, in the video's pixels: `cover` is in the
 * window's CSS pixels, as is `crop`; only the part over the area counts, and
 * it is rounded out to whole pixels.
 */
export function coverInVideo(crop: Rect, cover: readonly Rect[], video: Size): Rect[] {
  const kx = video.width / Math.max(1e-6, crop.width);
  const ky = video.height / Math.max(1e-6, crop.height);
  return cover.flatMap((r) => {
    const x1 = Math.max(crop.x, r.x);
    const y1 = Math.max(crop.y, r.y);
    const x2 = Math.min(crop.x + crop.width, r.x + r.width);
    const y2 = Math.min(crop.y + crop.height, r.y + r.height);
    if (x2 <= x1 || y2 <= y1) return [];
    const vx1 = Math.max(0, Math.floor((x1 - crop.x) * kx));
    const vy1 = Math.max(0, Math.floor((y1 - crop.y) * ky));
    const vx2 = Math.min(video.width, Math.ceil((x2 - crop.x) * kx));
    const vy2 = Math.min(video.height, Math.ceil((y2 - crop.y) * ky));
    return vx2 > vx1 && vy2 > vy1 ? [{ x: vx1, y: vy1, width: vx2 - vx1, height: vy2 - vy1 }] : [];
  });
}

/**
 * The tab's frames keep colour for each two rows and two columns of pixels
 * together (4:2:0), and Chrome blends that colour into the next pixels as it
 * draws a frame, so the outermost two pixels of the frame at each edge of the
 * area take some of their colour from the page just outside it, whatever
 * row or column the edge is on (in a video at 2x, its outer 1 CSS px looked
 * darker or off colour). Each such edge of the video (`to`, two pixels of
 * the frame deep) takes its colour from the two just inside it (`from`) and
 * keeps its own brightness, which the frame keeps for every pixel: so an
 * element's border along the area's edge stays in the video. `source` is
 * the part of the frame drawn at `dest` on the video. An edge where the
 * frame ends has nothing outside it, and a cut `margin` frame pixels inside
 * the area has the area's own pixels outside it: none to fix.
 */
export function colourEdges(source: Rect, dest: Rect, frame: Size, margin = 0): Array<{ to: Rect; from: Rect }> {
  if (margin > 0) return [];
  const w = Math.max(1, Math.round((2 * dest.width) / Math.max(1, source.width)));
  const h = Math.max(1, Math.round((2 * dest.height) / Math.max(1, source.height)));
  const out: Array<{ to: Rect; from: Rect }> = [];
  const row = (y: number, height: number) => ({ x: dest.x, y, width: dest.width, height });
  const column = (x: number, width: number) => ({ x, y: dest.y, width, height: dest.height });
  if (dest.height > 4 * h) {
    if (source.y > 0) out.push({ to: row(dest.y, h), from: row(dest.y + h, h) });
    if (source.y + source.height < frame.height) out.push({ to: row(dest.y + dest.height - h, h), from: row(dest.y + dest.height - 2 * h, h) });
  }
  if (dest.width > 4 * w) {
    if (source.x > 0) out.push({ to: column(dest.x, w), from: column(dest.x + w, w) });
    if (source.x + source.width < frame.width) out.push({ to: column(dest.x + dest.width - w, w), from: column(dest.x + dest.width - 2 * w, w) });
  }
  return out;
}

/** The strip of the video an edge of `colourEdges` reads: the edge and the pixels inside it. */
export function edgeStrip(e: { to: Rect; from: Rect }): Rect {
  const x = Math.min(e.to.x, e.from.x);
  const y = Math.min(e.to.y, e.from.y);
  return { x, y, width: Math.max(e.to.x + e.to.width, e.from.x + e.from.width) - x, height: Math.max(e.to.y + e.to.height, e.from.y + e.from.height) - y };
}

/**
 * An edge pixel this close in brightness to the pixel inside it is the same
 * colour, with some of the page's outside it bled in: it takes the colour
 * from inside. Further apart, the edge is the page's own (an element's
 * border, something moving by), and it stays as it is.
 */
export const EDGE_SAME_LUMA = 24;

/**
 * Fixes the colour of an edge of `colourEdges` in `data`, the RGBA pixels of
 * its strip (`strip`, see edgeStrip): each pixel of the edge (`to`) as
 * bright as the one at the same place inside it (`from`) takes that one's
 * colour, and keeps its own brightness.
 */
export function fixEdgeColour(data: Uint8ClampedArray, strip: Rect, e: { to: Rect; from: Rect }) {
  const dx = e.from.x - e.to.x;
  const dy = e.from.y - e.to.y;
  const luma = (i: number) => 0.299 * data[i]! + 0.587 * data[i + 1]! + 0.114 * data[i + 2]!;
  for (let y = e.to.y; y < e.to.y + e.to.height; y++)
    for (let x = e.to.x; x < e.to.x + e.to.width; x++) {
      const p = ((y - strip.y) * strip.width + (x - strip.x)) * 4;
      const q = ((y + dy - strip.y) * strip.width + (x + dx - strip.x)) * 4;
      const d = luma(p) - luma(q);
      if (Math.abs(d) > EDGE_SAME_LUMA) continue;
      for (let c = 0; c < 3; c++) data[p + c] = data[q + c]! + d;
    }
}

/**
 * How long the crop may trail the page: the page scrolls, and its new place
 * reaches the recorder this much later at most (a page busy with animation
 * answers late). Frames drawn in that time may be the page at its new place
 * cut at the old one.
 */
export const CROP_LAG_MS = 200;

/**
 * The word that the page scrolls reaches the recorder a moment after the
 * tab's picture may already show it: a scroll the page only hears about
 * afterwards (a scrollbar dragged), or a message slower than the picture.
 * Frames that reached the recorder this long before the word are held too.
 */
export const HOLD_BEFORE_MS = 150;

/**
 * How long each frame waits before it goes into the video, so that a word
 * that the page scrolls can still hold the frames that came just before it.
 * More than HOLD_BEFORE_MS, so no frame leaves before the word could come.
 */
export const OUTPUT_DELAY_MS = 250;

export const sameRect = (a: Rect, b: Rect) => a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;
export const sameRects = (a: readonly Rect[], b: readonly Rect[]) => a.length === b.length && a.every((r, i) => sameRect(r, b[i]!));

/**
 * Draws the tab's frames on the video. Only the part of the area in the
 * window is drawn; the rest keeps its last picture. But a frame of the page
 * that has just scrolled may still be cut with the crop from before, and
 * what it drew where the area has now left the window would stay there. So
 * a copy of the video is kept that is known to be right: taken once the crop
 * has been still for CROP_LAG_MS, and trusted once it stays still that long
 * again. When the crop moves, the video outside the part still in the window
 * goes back to that copy (blank before there is one), never to the page
 * around the area.
 *
 * While the page scrolls, the tab's picture is not to be trusted at all:
 * the page moves at once, and our label, frame and bar, and the crop,
 * follow it a little later. So the painter also knows which frames are held:
 * from HOLD_BEFORE_MS before the page said it scrolls, or the crop moved,
 * until both have been still for CROP_LAG_MS. The video shows the last
 * picture known to be right in their place (VideoOutput).
 *
 * Our bar, and in a squeeze our label, may have to sit over part of the
 * area (a part taller than the window, scrolled). The page says what they
 * cover (`cover`): that part of the video is never drawn and keeps its last
 * right picture, while the rest of the area goes on.
 */
export class AreaPainter {
  private crop: Rect | null = null;
  private holes: Rect[] = [];
  private movedAt = -Infinity;
  private heldAt: number | null = null;
  /** Times (ms) whose frames are held, oldest first. The last one may still grow. */
  private spans: Array<{ from: number; to: number }> = [];
  /** The window changed size since the last frame: what was drawn where the area was goes back to the right copy. */
  private viewMoved = false;
  /** Where the window was in the last frame drawn. */
  private place: Placement | null = null;

  constructor(
    private readonly canvases: VideoCanvases,
    private view: Size,
    private readonly video: Size,
    private readonly lag = CROP_LAG_MS,
    private readonly before = HOLD_BEFORE_MS,
  ) {}

  /**
   * The page scrolls, is about to, or moved something of ours near the area,
   * at `now`: frames from a moment before until things are still again are
   * held, and the spare copy, which may hold one of them, is not trusted.
   */
  scrolling(now: number) {
    this.holdFrom(now - this.before, now);
  }

  /**
   * The frames from `from` until things are still again are held: the
   * recorder found at `now` that the tab's picture moved under the crop
   * after `from`, the last frame known to be right.
   */
  holdFrom(from: number, now: number) {
    this.heldAt = null;
    this.movedAt = Math.max(this.movedAt, now);
    const to = now + this.lag;
    const last = this.spans.at(-1);
    if (last && from <= last.to) last.to = Math.max(last.to, to);
    else this.spans.push({ from, to });
    // Old spans no frame can still ask about.
    while (this.spans.length > 1 && this.spans[0]!.to < now - 10_000) this.spans.shift();
  }

  /**
   * The window is another size now (resized, zoomed, or a bar of the
   * browser's over the tab), at `now`: frames are cut with it from now on,
   * and held only a moment around the change, as for a scroll.
   */
  setView(view: Size, now: number) {
    if (view.width === this.view.width && view.height === this.view.height) return;
    this.view = view;
    this.viewMoved = true;
    this.scrolling(now);
  }

  /** Is the frame that reached the recorder at `at` held? Final once `at` is OUTPUT_DELAY_MS old. */
  held(at: number): boolean {
    return this.spans.some((s) => at >= s.from && at < s.to);
  }

  /**
   * One frame of the tab at `now` (ms), cut with the crop as the recorder has
   * it, with what our UI covers (window CSS pixels); `draw` puts its `source`
   * at `dest` on the video, all but `holes`, which keep what they have.
   * `place` is where the window is in the frame (see cropInFrame); a new
   * place counts as the window moving.
   */
  frame(now: number, crop: Rect, frame: Size, draw: (source: Rect, dest: Rect, holes: readonly Rect[]) => void, cover: readonly Rect[] = [], place?: Placement) {
    const c = cropInFrame(crop, frame, this.view, this.video, place);
    const holes = coverInVideo(crop, cover, this.video);
    const placeMoved = Boolean(place && this.place && (place.margin !== this.place.margin || JSON.stringify(place.map) !== JSON.stringify(this.place.map)));
    this.place = place ?? null;
    if (this.crop && (this.viewMoved || placeMoved || !sameRect(this.crop, crop) || !sameRects(this.holes, holes))) {
      this.canvases.restore(c?.dest ?? null, holes);
      this.scrolling(now);
    }
    this.viewMoved = false;
    this.crop = crop;
    this.holes = holes;
    if (c) draw(c.source, c.dest, holes);
    if (this.heldAt !== null && now - this.heldAt >= this.lag) {
      this.canvases.trust();
      this.heldAt = null;
    }
    if (this.heldAt === null && now - this.movedAt >= this.lag) {
      this.canvases.hold();
      this.heldAt = now;
    }
  }
}

/** What VideoOutput does with frames (the recorder's VideoFrames; tests pass their own). */
export interface FrameSink<F> {
  /** Remembers the frame's picture: the one the video shows from now on. */
  keep(frame: F): void;
  /** One frame of the video, of the picture kept last, with this timestamp (microseconds from the start). */
  emit(timestamp: number): void;
  close(frame: F): void;
}

/**
 * The video's frames. The tab sends a frame only when the page repaints, so
 * a still area may send one at the start and none after: the video still
 * gets VIDEO_FPS frames a second, each the last right picture at its moment,
 * from the first frame of the tab to the stop.
 *
 * Each frame of the tab waits OUTPUT_DELAY_MS before it counts, so that a
 * word that the page scrolls can still hold the frames that came just before
 * it. A held frame changes nothing: the video goes on showing the last right
 * picture. Before any right picture has gone in, held frames wait for one,
 * and the video starts with it (a tab whose picture is still moving as it
 * starts, as when the browser's sharing bar comes, shows none of that). A
 * hold can never make the video empty, though: when none comes within
 * HELD_START_MS, or by the stop, the video starts with the last held frame.
 */
export class VideoOutput<F> {
  private queue: Array<{ at: number; frame: F }> = [];
  /** A picture that was not held has gone in. */
  private kept = false;
  /** Some picture has gone in, held or not. */
  private shown = false;
  /** A held frame is waiting, in case no right picture comes. */
  private spare = false;
  /** When the first right picture came. */
  private keptAt: number | null = null;
  /** When the first frame of the tab came (ms), the video's time zero. */
  private start: number | null = null;
  /** The next frame of the video. */
  private next = 0;
  private received = 0;
  private written = 0;

  constructor(
    private readonly held: (at: number) => boolean,
    private readonly sink: FrameSink<F>,
    private readonly delay = OUTPUT_DELAY_MS,
    private readonly fps = VIDEO_FPS,
    private readonly heldStart = HELD_START_MS,
  ) {}

  /** A frame of the video drawn from the tab's frame that reached the recorder at `at` (ms). */
  push(at: number, frame: F) {
    this.start ??= at;
    this.received++;
    this.queue.push({ at, frame });
  }

  /** How many frames are still on their way. */
  get waiting(): number {
    return this.queue.length;
  }

  /** Frames of the tab that came, and frames of the video written. */
  counts(): { in: number; written: number } {
    return { in: this.received, written: this.written };
  }

  /** Writes every frame of the video whose moment has waited long enough by `now`, also when the timer that calls this ran late. */
  tick(now: number) {
    this.until(now - this.delay);
  }

  /** The recording stops at `end`: the video runs to that moment, and what is left goes. */
  flush(end: number) {
    // Held frames are better than no video.
    this.until(end, true);
    this.close();
  }

  /** Throws every frame still waiting away: the recording is cancelled, or stopped. */
  close() {
    for (const { frame } of this.queue) this.sink.close(frame);
    this.queue = [];
  }

  private until(time: number, last = false) {
    const step = 1000 / this.fps;
    for (;;) {
      if (this.start === null) return;
      const start: number = this.start;
      const at = start + this.next * step;
      if (at > time + 1e-6) return;
      if (!this.shown) {
        // No picture yet: every frame come by now is looked at, until a right one.
        while (this.queue.length && this.queue[0]!.at <= time + 1e-6 && this.keptAt === null) this.take(this.queue.shift()!);
        if (this.keptAt === null && !(this.spare && (last || time - start >= this.heldStart))) return;
        this.shown = true;
        // The video starts there: the time before it has no picture to show,
        // and frames written all at once would be left out by the recorder.
        const from: number = this.keptAt ?? (last ? time : start + this.heldStart);
        if (from > start) {
          this.start = from;
          continue;
        }
      }
      while (this.queue.length && this.queue[0]!.at <= at + 1e-6) this.take(this.queue.shift()!);
      this.sink.emit(Math.round((this.next * 1_000_000) / this.fps));
      this.written++;
      this.next++;
    }
  }

  private take({ at, frame }: { at: number; frame: F }) {
    if (!this.held(at)) {
      this.sink.keep(frame);
      this.kept = true;
      this.keptAt ??= at;
    } else if (!this.kept) {
      this.sink.keep(frame);
      this.spare = true;
    }
    this.sink.close(frame);
  }
}

/** Before any right picture, held frames wait this long for one (ms of the tab's time) before they go in themselves. */
export const HELD_START_MS = 1000;

/** The formats to record in, best first: MP4 (H.264), which the Mac plays, then WebM. */
export const RECORDING_TYPES = ['video/mp4;codecs=avc1.42E01F', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'] as const;

/** H.264 level 3.1 (avc1.42E01F) allows this many 16 × 16 blocks a frame, about 1280 × 720. */
const LEVEL_31_BLOCKS = 3600;

/**
 * The first format this browser records, or null. A video bigger than H.264
 * level 3.1 allows asks for level 5.0, which fits 1600 × 1600; an encoder
 * held to a level too small for the frames may refuse them.
 */
export function recordingType(supported: (type: string) => boolean, size?: Size): string | null {
  return recordingTypes(supported, size)[0] ?? null;
}

/** Every format this browser records, best first: what to try next when an encoder fails to start. */
export function recordingTypes(supported: (type: string) => boolean, size?: Size): string[] {
  const blocks = size ? Math.ceil(size.width / 16) * Math.ceil(size.height / 16) : 0;
  const types: readonly string[] = blocks > LEVEL_31_BLOCKS ? ['video/mp4;codecs=avc1.42E032', ...RECORDING_TYPES.slice(1)] : RECORDING_TYPES;
  return types.filter((t) => supported(t));
}

/**
 * How long the recorder waits for the tab's first frame. A browser sends one
 * within a few tens of milliseconds of lending the tab, even of a still page,
 * and a busy Mac may take a second or more; one that sends none in this time
 * sends no picture of the tab at all.
 */
export const FIRST_FRAME_MS = 2000;

/** Said when every frame the tab sent at the start was black, while the tab itself shows something. */
export const BLACK_PICTURE = 'The browser sent a black picture of the tab';

/** A pixel no brighter than this, in every channel, is black: the tab's frames at the start. */
export const DARK_LEVEL = 8;

/** The tab's own picture (taken another way) shows something only when a pixel is brighter than this: a near black page is a black page. */
export const LIT_LEVEL = 24;

/** How long after a black first frame the recorder waits for one that is not black, before it asks whether the tab itself is black. */
export const DARK_WAIT_MS = 500;

/** True when every pixel of `data` (RGBA, as getImageData gives it) is no brighter than `level` in each of red, green and blue. */
export function allDark(data: Uint8ClampedArray, level: number): boolean {
  for (let i = 0; i < data.length; i += 4) {
    if (data[i]! > level || data[i + 1]! > level || data[i + 2]! > level) return false;
  }
  return true;
}

/** An encoder that fails within this long of starting failed to start: the next format is tried. */
export const FORMAT_TRY_MS = 1000;

/**
 * The format to try next when the encoder of format `i` (of `count`) fails
 * `sinceStart` ms after it started, or null when the recording fails
 * instead. Only an encoder that failed as it started, before any video came,
 * goes again: later, starting again would throw away the video so far
 * without a word.
 */
export function nextFormat(i: number, count: number, sinceStart: number, hasData: boolean): number | null {
  if (hasData || sinceStart > FORMAT_TRY_MS || i + 1 >= count) return null;
  return i + 1;
}

/** What `first` gives within `ms`, or null. */
export function firstWithin<T>(first: Promise<T>, ms: number): Promise<T | null> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  return Promise.race([first, new Promise<null>((resolve) => (timer = setTimeout(() => resolve(null), ms)))]).finally(() => clearTimeout(timer));
}

/** The file type without codecs, for the data URL: video/mp4 or video/webm. */
export const fileType = (type: string) => type.split(';')[0]!;

/**
 * Why a recording ended without a video. left: the page that recorded went
 * away (reloaded or another page, the next page can tell which: reloaded or
 * navigated). stopped: the browser stopped it, or the recorder lost it.
 * replaced: CreativeVault ended it, because another tab started recording.
 * refused: the browser would not lend the tab, as after the extension was
 * updated. busy: another capture holds the tab. blank: the browser lent the
 * tab but sent no picture of it, or only a black one. declined: the person did not share the tab
 * when the browser asked. updated: this copy of the content script lost its
 * extension.
 */
export type RecordingEnd =
  | 'left'
  | 'reloaded'
  | 'navigated'
  | 'stopped'
  | 'replaced'
  | 'refused'
  | 'busy'
  | 'blank'
  | 'declined'
  | 'empty'
  | 'too-large'
  | 'unsupported'
  | 'updated'
  | 'failed';

/** The reason in what the browser, the recorder or the background said. */
export function endReason(error: string): RecordingEnd {
  if (/context invalidated/i.test(error)) return 'updated';
  if (/cannot record video/i.test(error)) return 'unsupported';
  if (/active stream/i.test(error)) return 'busy';
  if (/no picture|black picture/i.test(error)) return 'blank';
  if (/not shared/i.test(error)) return 'declined';
  if (/not been invoked|activeTab|cannot be captured|cannot capture|permission|not allowed/i.test(error)) return 'refused';
  if (/empty/i.test(error)) return 'empty';
  if (/exceeded|too large|too big/i.test(error)) return 'too-large';
  if (/nothing is recording|did not answer|lost|could not establish|receiving end|port closed/i.test(error)) return 'stopped';
  return 'failed';
}

/** What the page says when a recording kept nothing: what happened, and what to do. */
export function endWords(reason: RecordingEnd): { title: string; detail: string } {
  switch (reason) {
    case 'left':
      return { title: 'Recording stopped', detail: 'The page reloaded or went to another page, so nothing was kept.' };
    case 'reloaded':
      return { title: 'Recording stopped', detail: 'The page reloaded, so nothing was kept.' };
    case 'navigated':
      return { title: 'Recording stopped', detail: 'The page went to another page, so nothing was kept.' };
    case 'stopped':
      return { title: 'Recording stopped', detail: 'The browser stopped the recording, so nothing was kept. Record it again.' };
    case 'replaced':
      return { title: 'Recording stopped', detail: 'A recording started in another tab, so nothing was kept here.' };
    case 'refused':
      return { title: 'Couldn’t record this tab', detail: 'The browser would not lend the tab. Refresh the page, then start capturing again.' };
    case 'busy':
      return { title: 'Couldn’t record this tab', detail: 'Something else is recording this tab. Stop it, then record again.' };
    case 'blank':
      return { title: 'Couldn’t record this tab', detail: 'This browser does not let extensions record a tab.' };
    case 'declined':
      return { title: 'Nothing was recorded', detail: 'The tab was not shared, so nothing was recorded.' };
    case 'empty':
      return { title: 'Nothing was recorded', detail: 'The recording was empty. Record it again.' };
    case 'too-large':
      return { title: 'Couldn’t keep the recording', detail: 'The video was too large. Record it again, a little shorter.' };
    case 'unsupported':
      return { title: 'Couldn’t record this tab', detail: 'This browser can’t record video. Update it, then try again.' };
    case 'updated':
      return { title: 'Recording stopped', detail: 'CreativeVault was updated, so nothing was kept. Start capturing again.' };
    case 'failed':
      return { title: 'Couldn’t keep the recording', detail: 'Something went wrong, so nothing was kept. Record it again.' };
  }
}

/** Below this spread of brightness (standard deviation, 0 to 255) a frame is one colour: blank. */
export const BLANK_SPREAD = 4;

/**
 * True when a picture (RGBA, as getImageData gives it, small) is one colour,
 * give or take a video encoder's noise: a page still painting, a player still black.
 */
export function nearSolid(data: Uint8ClampedArray, spread = BLANK_SPREAD): boolean {
  let n = 0;
  let sum = 0;
  let squares = 0;
  for (let i = 0; i + 2 < data.length; i += 4) {
    const v = 0.2126 * data[i]! + 0.7152 * data[i + 1]! + 0.0722 * data[i + 2]!;
    n++;
    sum += v;
    squares += v * v;
  }
  if (!n) return true;
  const mean = sum / n;
  return Math.sqrt(Math.max(0, squares / n - mean * mean)) < spread;
}

/**
 * Which frame of a recording is its picture (preview.webp and screenshot.png
 * of a Motion save): the first frame written into the video, kept at once so
 * there is always one, then replaced by the first that is not blank when it
 * was. Each frame is offered as a small picture of itself; true means "keep
 * this frame as the poster".
 */
export class PosterChoice {
  /** A poster is kept. */
  taken = false;
  /** The poster shows something: later frames are not looked at. */
  done = false;

  offer(small: Uint8ClampedArray): boolean {
    if (this.done) return false;
    const blank = nearSolid(small);
    if (!this.taken || !blank) {
      this.taken = true;
      this.done = !blank;
      return true;
    }
    return false;
  }
}
