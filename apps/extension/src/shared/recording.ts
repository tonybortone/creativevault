// Recording an area in Motion (extension-popup-area-recording 4): the rules
// the page, the background and the offscreen recorder share. Pure, unit
// tested. The video is only the area: the tab's frames cropped to it, at the
// page's pixel density up to 2x, longest side at most 1600 px, 30 frames a
// second, no sound, under 20 MB, and it stops by itself at 30 seconds.

import type { Rect } from './messages';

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
 * How one frame of the tab is drawn on the video. The frame shows the window
 * (its CSS size is `view`), so the area scales by the frame's width over the
 * window's. Only the part of the area inside the frame is drawn (`source`, in
 * the frame's pixels), at the place and scale it has in the video (`dest`, in
 * the video's pixels); the rest of the video keeps what was drawn there last.
 * Null when none of the area is in the frame: the video keeps its last picture.
 */
export function cropInFrame(area: Rect, frame: Size, view: Size, video: Size): { source: Rect; dest: Rect } | null {
  const sx = frame.width / Math.max(1, view.width);
  const sy = frame.height / Math.max(1, view.height);
  // The area's edges in the frame's pixels, wherever they are.
  const left = area.x * sx;
  const top = area.y * sy;
  const right = (area.x + area.width) * sx;
  const bottom = (area.y + area.height) * sy;
  const clamp = (n: number, max: number) => Math.min(Math.max(0, Math.round(n)), max);
  const x1 = clamp(left, frame.width);
  const y1 = clamp(top, frame.height);
  const x2 = clamp(right, frame.width);
  const y2 = clamp(bottom, frame.height);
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
 * together (4:2:0), so an edge of the area on an odd row or column of the
 * frame takes half its colour from the page just outside the area. Each such
 * edge of the video (`to`, a pixel deep) takes its colour from the row or
 * column just inside it (`from`); its brightness, which is its own, stays.
 * `source` is the part of the frame drawn at `dest` on the video. An edge
 * where the frame ends has nothing outside it.
 */
export function colourEdges(source: Rect, dest: Rect, frame: Size): Array<{ to: Rect; from: Rect }> {
  const w = Math.max(1, Math.round(dest.width / Math.max(1, source.width)));
  const h = Math.max(1, Math.round(dest.height / Math.max(1, source.height)));
  const odd = (n: number) => Math.abs(n % 2) === 1;
  const out: Array<{ to: Rect; from: Rect }> = [];
  const row = (y: number, height: number) => ({ x: dest.x, y, width: dest.width, height });
  const column = (x: number, width: number) => ({ x, y: dest.y, width, height: dest.height });
  if (dest.height > 2 * h) {
    if (source.y > 0 && odd(source.y)) out.push({ to: row(dest.y, h), from: row(dest.y + h, h) });
    const bottom = source.y + source.height;
    if (bottom < frame.height && odd(bottom)) out.push({ to: row(dest.y + dest.height - h, h), from: row(dest.y + dest.height - 2 * h, h) });
  }
  if (dest.width > 2 * w) {
    if (source.x > 0 && odd(source.x)) out.push({ to: column(dest.x, w), from: column(dest.x + w, w) });
    const right = source.x + source.width;
    if (right < frame.width && odd(right)) out.push({ to: column(dest.x + dest.width - w, w), from: column(dest.x + dest.width - 2 * w, w) });
  }
  return out;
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

  constructor(
    private readonly canvases: VideoCanvases,
    private readonly view: Size,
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
    this.heldAt = null;
    this.movedAt = Math.max(this.movedAt, now);
    const from = now - this.before;
    const to = now + this.lag;
    const last = this.spans.at(-1);
    if (last && from <= last.to) last.to = Math.max(last.to, to);
    else this.spans.push({ from, to });
    // Old spans no frame can still ask about.
    while (this.spans.length > 1 && this.spans[0]!.to < now - 10_000) this.spans.shift();
  }

  /** Is the frame that reached the recorder at `at` held? Final once `at` is OUTPUT_DELAY_MS old. */
  held(at: number): boolean {
    return this.spans.some((s) => at >= s.from && at < s.to);
  }

  /**
   * One frame of the tab at `now` (ms), cut with the crop as the recorder has
   * it, with what our UI covers (window CSS pixels); `draw` puts its `source`
   * at `dest` on the video, all but `holes`, which keep what they have.
   */
  frame(now: number, crop: Rect, frame: Size, draw: (source: Rect, dest: Rect, holes: readonly Rect[]) => void, cover: readonly Rect[] = []) {
    const c = cropInFrame(crop, frame, this.view, this.video);
    const holes = coverInVideo(crop, cover, this.video);
    if (this.crop && (!sameRect(this.crop, crop) || !sameRects(this.holes, holes))) {
      this.canvases.restore(c?.dest ?? null, holes);
      this.scrolling(now);
    }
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
  /** Into the video. The sink owns the frame from then on. */
  send(frame: F): void;
  /** Remembers the frame's picture, the last one that went in. */
  keep(frame: F): void;
  /** A new frame of the picture kept last, with this timestamp. */
  repeat(timestamp: number): F;
  close(frame: F): void;
}

/**
 * The frames on their way into the video. Each waits OUTPUT_DELAY_MS, then
 * goes in as it is, or, when the painter says it is held, as the last
 * picture that went in (with its own timestamp, so the video's time runs
 * on). Held frames before any picture went in are left out.
 */
export class VideoOutput<F> {
  private queue: Array<{ at: number; frame: F; timestamp: number }> = [];
  /** A picture has gone in, and the sink keeps it. */
  private kept = false;

  constructor(
    private readonly held: (at: number) => boolean,
    private readonly sink: FrameSink<F>,
    private readonly delay = OUTPUT_DELAY_MS,
  ) {}

  /** A frame of the video drawn from the tab's frame that reached the recorder at `at` (ms). */
  push(at: number, frame: F, timestamp: number) {
    this.queue.push({ at, frame, timestamp });
  }

  /** How many frames are still on their way. */
  get waiting(): number {
    return this.queue.length;
  }

  /** Sends every frame that has waited long enough by `now`. */
  release(now: number) {
    while (this.queue.length && this.queue[0]!.at <= now - this.delay) this.out(this.queue.shift()!);
  }

  /** Sends every frame now: the recording stops. */
  flush() {
    while (this.queue.length) this.out(this.queue.shift()!);
  }

  /** Throws every frame away: the recording is cancelled. */
  close() {
    for (const { frame } of this.queue) this.sink.close(frame);
    this.queue = [];
  }

  private out({ at, frame, timestamp }: { at: number; frame: F; timestamp: number }) {
    if (!this.held(at)) {
      this.sink.keep(frame);
      this.kept = true;
      this.sink.send(frame);
      return;
    }
    this.sink.close(frame);
    if (this.kept) this.sink.send(this.sink.repeat(timestamp));
  }
}

/** The formats to record in, best first: MP4 (H.264), which the Mac plays, then WebM. */
export const RECORDING_TYPES = ['video/mp4;codecs=avc1.42E01F', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'] as const;

/** The first format this browser records, or null. */
export function recordingType(supported: (type: string) => boolean): string | null {
  return RECORDING_TYPES.find((t) => supported(t)) ?? null;
}

/** The file type without codecs, for the data URL: video/mp4 or video/webm. */
export const fileType = (type: string) => type.split(';')[0]!;

/**
 * Why a recording ended without a video. left: the page that recorded went
 * away (reloaded or another page, the next page can tell which: reloaded or
 * navigated). stopped: Chrome stopped it, or the recorder lost it. refused:
 * Chrome would not lend the tab, as after the extension was updated.
 * updated: this copy of the content script lost its extension.
 */
export type RecordingEnd = 'left' | 'reloaded' | 'navigated' | 'stopped' | 'refused' | 'empty' | 'too-large' | 'unsupported' | 'updated' | 'failed';

/** The reason in what Chrome, the recorder or the background said. */
export function endReason(error: string): RecordingEnd {
  if (/context invalidated/i.test(error)) return 'updated';
  if (/cannot record video/i.test(error)) return 'unsupported';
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
      return { title: 'Recording stopped', detail: 'Chrome stopped the recording, so nothing was kept. Record it again.' };
    case 'refused':
      return { title: 'Couldn’t record this tab', detail: 'Chrome would not lend the tab. Refresh the page, then start capturing again.' };
    case 'empty':
      return { title: 'Nothing was recorded', detail: 'The recording was empty. Record it again.' };
    case 'too-large':
      return { title: 'Couldn’t keep the recording', detail: 'The video was too large. Record it again, a little shorter.' };
    case 'unsupported':
      return { title: 'Couldn’t record this tab', detail: 'This Chrome can’t record video. Update Chrome, then try again.' };
    case 'updated':
      return { title: 'Recording stopped', detail: 'CreativeVault was updated, so nothing was kept. Start capturing again.' };
    case 'failed':
      return { title: 'Couldn’t keep the recording', detail: 'Something went wrong, so nothing was kept. Record it again.' };
  }
}
