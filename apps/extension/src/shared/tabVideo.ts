// Records a stream of the tab's picture as Motion's video: every frame cut to
// the area on a canvas at the video's size, and the video written at a
// steady 30 frames a second, whether or not the tab sent a new frame
// (VideoOutput). The offscreen recorder runs it on the tab Chrome lends
// through chrome.tabCapture; the page runs it itself on a tab the person
// shared, when the browser sends no picture through tabCapture.
//
// It waits for the tab's first frame before it says it records: a browser
// that sends none in FIRST_FRAME_MS sends no picture of the tab at all, and
// the start says so at once instead of an empty video at the stop. Asked to
// (checkDark), it also says whether every frame at the start was black, so
// that the background can tell a black page from a browser that sends a
// black picture of the tab.
//
// Where the page is in the tab's picture is not assumed: the recorder finds
// our red frame in it, at the start and whenever it may have moved, and cuts
// where the frame says the area is (shared/calibrate).

import { AreaPainter, PosterChoice, DARK_LEVEL, HOLD_BEFORE_MS, DARK_WAIT_MS, FIRST_FRAME_MS, OUTPUT_DELAY_MS, RECORD_SECONDS, VIDEO_FPS, VideoOutput, allDark, colourEdges, edgeStrip, fileType, fixEdgeColour, firstWithin, nextFormat, recordingTypes, sameRect, sameRects } from './recording';
import type { Rect } from './messages';
import { PREVIEW_QUALITY, previewSize } from './crop';
import { Calibration, calibrateFrame, type FrameMark, type Pixels } from './calibrate';

/** Chrome's insertable streams; not in the DOM typings yet. */
declare class MediaStreamTrackProcessor<T> {
  constructor(init: { track: MediaStreamTrack });
  readonly readable: ReadableStream<T>;
}
declare class MediaStreamTrackGenerator extends MediaStreamTrack {
  constructor(init: { kind: 'video' });
  readonly writable: WritableStream<VideoFrame>;
}

type Size = { width: number; height: number };

export interface TabVideoOptions {
  /** The area in the window, CSS pixels. */
  crop: Rect;
  /** The window's CSS size. */
  view: Size;
  /** Where the page draws our red frame, which tells where the page is in the tab's frames; null while it is hidden. */
  mark?: FrameMark | null;
  /** The video's size in pixels. */
  size: Size;
  bitrate: number;
  firstFrameMs?: number;
  /** Look at the frames at the start: were they all black? */
  checkDark?: boolean;
}

/** The recording's own picture: a frame written into the video (PosterChoice), as preview.webp and screenshot.png. */
export interface TabVideoPoster {
  preview: Blob;
  screenshot: Blob;
  width: number;
  height: number;
}

export type TabVideoResult = { ok: true; blob: Blob; type: string; ms: number; poster?: TabVideoPoster } | { ok: false; error: string };

export interface TabVideo {
  /** The format it records in. */
  readonly type: string;
  /**
   * The page scrolled, our UI moved, or the window changed size: the crop,
   * what our UI covers, the window and our frame follow (a mark left out is
   * as it was), and the video holds its last right picture until it is still.
   */
  move(crop: Rect, cover: Rect[], view?: Size, mark?: FrameMark | null): void;
  /** The page is about to scroll: the video holds its last right picture until it is still. */
  hold(): void;
  /** The video so far. Its frames still waiting go in first, at their own pace. */
  stop(): Promise<TabVideoResult>;
  /** Throws the recording away. */
  cancel(): void;
}

/** Said when the tab's first frame does not come. */
export const NO_PICTURE = 'The browser sent no picture of the tab';

const stopTracks = (stream: MediaStream) => {
  for (const t of stream.getTracks()) t.stop();
};

/**
 * Starts recording `stream` (a video of the whole window) cut to the area.
 * `lost` hears when the stream ends by itself, or the recorder fails while
 * it records (with the reason). The stream is the recording's from here on:
 * it stops its tracks when it ends, or when it cannot start.
 */
export async function recordTab(stream: MediaStream, options: TabVideoOptions, lost: (error?: string) => void): Promise<{ ok: true; video: TabVideo; dark: boolean } | { ok: false; error: string }> {
  const track = stream.getVideoTracks()[0];
  if (!track || typeof MediaStreamTrackProcessor === 'undefined' || typeof MediaStreamTrackGenerator === 'undefined' || typeof VideoFrame === 'undefined') {
    stopTracks(stream);
    return { ok: false, error: 'This browser cannot record video' };
  }
  const { width, height } = options.size;
  const types = recordingTypes((t) => MediaRecorder.isTypeSupported(t), options.size);
  if (!types.length) {
    stopTracks(stream);
    return { ok: false, error: 'This browser cannot record video' };
  }
  let ended = false;
  let pump: ReturnType<typeof setInterval> | undefined;
  let backstop: ReturnType<typeof setTimeout> | undefined;
  const canvas = new OffscreenCanvas(width, height);
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  // Two copies of the video: one known to be right, and one waiting to be.
  const copies = [new OffscreenCanvas(width, height), new OffscreenCanvas(width, height)];
  let trusted = 0;
  const painter = new AreaPainter(
    {
      hold: () => {
        const spare = copies[1 - trusted]!.getContext('2d')!;
        spare.clearRect(0, 0, width, height);
        spare.drawImage(canvas, 0, 0);
      },
      trust: () => (trusted = 1 - trusted),
      restore: (keep, holes) => {
        ctx.save();
        ctx.beginPath();
        ctx.rect(0, 0, width, height);
        if (keep) ctx.rect(keep.x, keep.y, keep.width, keep.height);
        ctx.clip('evenodd');
        ctx.clearRect(0, 0, width, height);
        ctx.drawImage(copies[trusted]!, 0, 0);
        ctx.restore();
        for (const h of holes) {
          ctx.clearRect(h.x, h.y, h.width, h.height);
          ctx.drawImage(copies[trusted]!, h.x, h.y, h.width, h.height, h.x, h.y, h.width, h.height);
        }
      },
    },
    options.view,
    options.size,
  );
  // Where the page is in the tab's frames: found from our frame, in pixels read from them.
  const calibration = new Calibration(options.view, options.mark ?? null);
  const reading = new OffscreenCanvas(1, 1);
  const readingCtx = reading.getContext('2d')!;
  const read = (frame: VideoFrame, size: Size, r: Rect): Pixels => {
    if (reading.width !== size.width || reading.height !== size.height) {
      reading.width = size.width;
      reading.height = size.height;
    }
    readingCtx.imageSmoothingEnabled = false;
    readingCtx.drawImage(frame, r.x, r.y, r.width, r.height, r.x, r.y, r.width, r.height);
    return { data: readingCtx.getImageData(r.x, r.y, r.width, r.height).data, ...r };
  };
  const processor = new MediaStreamTrackProcessor<VideoFrame>({ track });
  const generator = new MediaStreamTrackGenerator({ kind: 'video' });
  const writer = generator.writable.getWriter();
  let written: Promise<unknown> = Promise.resolve();
  // The picture the video shows now. Every frame of the video is drawn
  // afresh from it, with its own time: the video runs on at 30 a second.
  const last = new OffscreenCanvas(width, height);
  const lastCtx = last.getContext('2d')!;
  // The save's picture: a frame written into the video, the first that is not blank.
  const poster = new OffscreenCanvas(width, height);
  const posterCtx = poster.getContext('2d')!;
  const posterProbe = new OffscreenCanvas(32, 32);
  const posterProbeCtx = posterProbe.getContext('2d', { willReadFrequently: true })!;
  const posterChoice = new PosterChoice();
  const offerPoster = () => {
    if (posterChoice.done) return;
    posterProbeCtx.clearRect(0, 0, 32, 32);
    posterProbeCtx.drawImage(last, 0, 0, 32, 32);
    if (!posterChoice.offer(posterProbeCtx.getImageData(0, 0, 32, 32).data)) return;
    posterCtx.clearRect(0, 0, width, height);
    posterCtx.drawImage(last, 0, 0);
  };
  const output = new VideoOutput<VideoFrame>((at) => painter.held(at), {
    keep: (frame) => {
      lastCtx.clearRect(0, 0, width, height);
      lastCtx.drawImage(frame, 0, 0, width, height);
    },
    emit: (timestamp) => {
      try {
        offerPoster();
      } catch (e) {
        // No picture of its own: the save falls back to a screenshot.
        console.warn('CreativeVault: could not keep a frame for the picture', e);
      }
      const frame = new VideoFrame(last, { timestamp });
      written = writer.write(frame).catch(() => frame.close());
    },
    close: (frame) => frame.close(),
  });
  const crop = { now: options.crop, cover: [] as Rect[] };
  // What our UI covers keeps its picture while the frame is drawn around it.
  const kept = new OffscreenCanvas(width, height);
  const keptCtx = kept.getContext('2d')!;
  let firstFrame: () => void = () => undefined;
  const first = new Promise<true>((resolve) => (firstFrame = () => resolve(true)));
  // While the start is checked, each frame of the whole tab is looked at,
  // small, until one is not black.
  let checking = Boolean(options.checkDark);
  let litFrame: () => void = () => undefined;
  const lit = new Promise<true>((resolve) => (litFrame = () => resolve(true)));
  const probe = checking ? new OffscreenCanvas(32, 18) : null;
  const probeCtx = probe?.getContext('2d', { willReadFrequently: true }) ?? null;
  const look = (frame: VideoFrame) => {
    if (!checking || !probe || !probeCtx) return;
    probeCtx.drawImage(frame, 0, 0, probe.width, probe.height);
    if (allDark(probeCtx.getImageData(0, 0, probe.width, probe.height).data, DARK_LEVEL)) return;
    checking = false;
    litFrame();
  };
  // Every frame of the tab, cut to the area and drawn at the video's size.
  // Only the part of the area in the window is drawn, where it belongs in
  // the video; what has scrolled out of the window keeps its last picture
  // known to be right, instead of being stretched or replaced (AreaPainter).
  const reader = processor.readable.getReader();
  const draw = (frame: VideoFrame) => {
    const now = performance.now();
    const size = { width: frame.displayWidth, height: frame.displayHeight };
    if (!size.width || !size.height) return;
    look(frame);
    // Our frame elsewhere, or missing: the video keeps its last right picture,
    // from the last frame in which the frame was where it should be.
    try {
      calibrateFrame(calibration, now, size, (r) => read(frame, size, r), painter, HOLD_BEFORE_MS);
    } catch (e) {
      // Reading the frame failed: it is cut with the mapping as it is.
      console.warn('CreativeVault: could not look for the frame', e);
    }
    const place = calibration.placement(size);
    painter.frame(
      now,
      crop.now,
      size,
      (source, dest, holes) => {
        for (const h of holes) {
          keptCtx.clearRect(h.x, h.y, h.width, h.height);
          keptCtx.drawImage(canvas, h.x, h.y, h.width, h.height, h.x, h.y, h.width, h.height);
        }
        ctx.drawImage(frame, source.x, source.y, source.width, source.height, dest.x, dest.y, dest.width, dest.height);
        // The outer two pixels of the tab's frame at each edge have some of their colour from outside the area:
        // where they are as bright as the two inside them, they take those ones' colour (see fixEdgeColour).
        for (const edge of colourEdges(source, dest, size, place.margin)) {
          const strip = edgeStrip(edge);
          const pixels = ctx.getImageData(strip.x, strip.y, strip.width, strip.height);
          fixEdgeColour(pixels.data, strip, edge);
          ctx.putImageData(pixels, strip.x, strip.y);
        }
        for (const h of holes) {
          ctx.clearRect(h.x, h.y, h.width, h.height);
          ctx.drawImage(kept, h.x, h.y, h.width, h.height, h.x, h.y, h.width, h.height);
        }
      },
      crop.cover,
      place,
    );
    output.push(now, new VideoFrame(canvas, { timestamp: Math.round(now * 1000) }));
    firstFrame();
  };
  const loop = (async () => {
    for (;;) {
      const { value: frame, done } = await reader.read();
      if (done || !frame) return;
      try {
        draw(frame);
      } finally {
        frame.close();
      }
    }
  })();
  // Drawing a frame failed (the canvas was lost, say): the recording cannot go on, and says why.
  loop.catch((e: unknown) => {
    if (ended) return;
    console.warn('CreativeVault: the recorder stopped drawing', e);
    lost(`The recorder failed: ${e instanceof Error ? e.message : String(e)}`);
  });
  // The tab's picture ended by itself: the browser stopped lending it, or the person stopped sharing it.
  track.addEventListener('ended', () => {
    if (!ended) lost();
  });

  const free = () => {
    ended = true;
    clearInterval(pump);
    clearTimeout(backstop);
    void reader.cancel().catch(() => undefined);
    output.close();
    stopTracks(stream);
    generator.stop();
    checking = false;
    for (const c of [canvas, last, kept, reading, poster, posterProbe, ...copies, ...(probe ? [probe] : [])]) c.width = c.height = 0;
  };

  if (!(await firstWithin(first, options.firstFrameMs ?? FIRST_FRAME_MS))) {
    free();
    return { ok: false, error: NO_PICTURE };
  }

  // The video's frames, 30 a second, the last right picture at each moment.
  // The timer may run late in a window in the background: the output then
  // writes every frame it owes, each with its own time.
  pump = setInterval(() => output.tick(performance.now()), 1000 / VIDEO_FPS / 2);
  // MediaRecorder, in the best format this browser records. One whose
  // encoder fails as it starts, before it gave any video, goes again in the
  // next format, and the video starts from then. One that fails later ends
  // the recording, with why: starting again would lose the video so far.
  const recorded = new MediaStream([generator]);
  let chunks: Blob[] = [];
  let recorder!: MediaRecorder;
  let stopped!: Promise<void>;
  let started = performance.now();
  const record = (i: number) => {
    const type = types[i]!;
    const r = new MediaRecorder(recorded, { mimeType: type, videoBitsPerSecond: options.bitrate });
    chunks = [];
    r.ondataavailable = (e) => {
      if (r === recorder && e.data.size) chunks.push(e.data);
    };
    stopped = new Promise<void>((resolve) => r.addEventListener('stop', () => resolve(), { once: true }));
    r.addEventListener('error', (e) => {
      if (r !== recorder || ended) return;
      const message = (e as Event & { error?: DOMException }).error?.message ?? 'MediaRecorder failed';
      console.warn(`CreativeVault: recording as ${type} failed: ${message}`);
      const next = nextFormat(i, types.length, performance.now() - started, chunks.length > 0);
      if (next !== null) return record(next);
      lost(`The recorder failed: ${message}`);
    });
    recorder = r;
    started = performance.now();
    r.start(1000);
  };
  record(0);
  // Stopping: no new frames, and the video's frames still owed go in at
  // their own pace, as they would have, and only then does the recorder
  // stop. MediaRecorder leaves out frames that come all at once just before it stops.
  let finishing: Promise<number> | null = null;
  const finish = () =>
    (finishing ??= (async () => {
      const end = performance.now();
      await reader.cancel().catch(() => undefined);
      while (performance.now() - OUTPUT_DELAY_MS < end && performance.now() < end + OUTPUT_DELAY_MS + 500) await new Promise((r) => setTimeout(r, 1000 / VIDEO_FPS));
      clearInterval(pump);
      output.flush(end);
      await written;
      await new Promise((r) => setTimeout(r, 100));
      return end;
    })());
  // Nothing stopped it in time: it stops itself, and the next stop picks the video up.
  backstop = setTimeout(() => void finish().then(() => recorder.state !== 'inactive' && recorder.stop()), RECORD_SECONDS * 1000 + 1500);

  const video: TabVideo = {
    get type() {
      return recorder.mimeType || types[0]!;
    },
    move: (rect, cover, view, mark) => {
      const now = performance.now();
      if (view) {
        painter.setView(view, now);
        calibration.setView(view);
      }
      if (mark !== undefined) calibration.setMark(mark);
      if (sameRect(rect, crop.now) && sameRects(cover, crop.cover)) return;
      crop.now = rect;
      crop.cover = cover;
      painter.scrolling(now);
    },
    hold: () => painter.scrolling(performance.now()),
    stop: async () => {
      if (ended) return { ok: false, error: 'Nothing is recording' };
      const end = await finish();
      // The 30 second backstop may have stopped it meanwhile.
      if ((recorder.state as RecordingState) !== 'inactive') recorder.stop();
      await stopped;
      const counts = output.counts();
      const type = fileType(recorder.mimeType || types[0]!);
      const blob = new Blob(chunks, { type });
      chunks = [];
      const picture = blob.size && posterChoice.taken ? await encodePoster(poster).catch(() => undefined) : undefined;
      free();
      if (!blob.size) return { ok: false, error: `The recording is empty (frames ${counts.in} in, ${counts.written} written)` };
      // The video may start a moment after the recorder did, with the first right picture.
      return { ok: true, blob, type, ms: Math.round(Math.min(end - started, (counts.written * 1000) / VIDEO_FPS)), ...(picture ? { poster: picture } : {}) };
    },
    cancel: () => {
      if (ended) return;
      free();
      if (recorder.state !== 'inactive') recorder.stop();
      chunks = [];
    },
  };
  // Every frame so far black: a moment more for one that is not, as a page may paint late.
  const dark = Boolean(options.checkDark) && !(await firstWithin(lit, DARK_WAIT_MS));
  checking = false;
  return { ok: true, video, dark };
}

/** The poster frame as the save's two pictures: preview.webp at most PREVIEW_MAX_SIDE, screenshot.png at the video's size. */
async function encodePoster(frame: OffscreenCanvas): Promise<TabVideoPoster> {
  const size = previewSize(frame.width, frame.height);
  const small = new OffscreenCanvas(size.width, size.height);
  const ctx = small.getContext('2d')!;
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(frame, 0, 0, size.width, size.height);
  const [preview, screenshot] = await Promise.all([small.convertToBlob({ type: 'image/webp', quality: PREVIEW_QUALITY }), frame.convertToBlob({ type: 'image/png' })]);
  small.width = small.height = 0;
  return { preview, screenshot, width: frame.width, height: frame.height };
}

/** The poster as it travels to the page: data URLs, and their bytes. */
export interface RecordingPoster {
  preview: string;
  screenshot: string;
  bytes: number;
  width: number;
  height: number;
}

export function readDataUrl(blob: Blob): Promise<string> {
  return new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}

export async function posterReply(poster: TabVideoPoster): Promise<RecordingPoster> {
  const [preview, screenshot] = await Promise.all([readDataUrl(poster.preview), readDataUrl(poster.screenshot)]);
  return { preview, screenshot, bytes: poster.preview.size + poster.screenshot.size, width: poster.width, height: poster.height };
}
