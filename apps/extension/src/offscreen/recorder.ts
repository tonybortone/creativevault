// The recorder for Motion (extension-popup-area-recording 4), in an offscreen
// document because a service worker cannot use MediaRecorder. It takes the
// tab Chrome lends through chrome.tabCapture, crops every frame to the area
// on a canvas at the video's size, and records that: only the area, no
// sound. The background starts it, moves the crop when the page scrolls,
// and stops or cancels it. It stops by itself a moment after 30 seconds, in
// case nothing else does.

import { AreaPainter, RECORD_SECONDS, VideoOutput, fileType, recordingType, sameRect } from '../shared/recording';
import type { Rect } from '../shared/messages';

/** Chrome's insertable streams; not in the DOM typings yet. */
declare class MediaStreamTrackProcessor<T> {
  constructor(init: { track: MediaStreamTrack });
  readonly readable: ReadableStream<T>;
}
declare class MediaStreamTrackGenerator extends MediaStreamTrack {
  constructor(init: { kind: 'video' });
  readonly writable: WritableStream<VideoFrame>;
}

export type RecorderMessage =
  | { target: 'offscreen'; type: 'rec:start'; streamId: string; crop: Rect; view: { width: number; height: number }; dpr: number; size: { width: number; height: number }; bitrate: number }
  | { target: 'offscreen'; type: 'rec:crop'; crop: Rect }
  | { target: 'offscreen'; type: 'rec:hold' }
  | { target: 'offscreen'; type: 'rec:stop' }
  | { target: 'offscreen'; type: 'rec:cancel' };

export type RecordingReply = { ok: true; data: string; type: string; bytes: number; ms: number } | { ok: false; error: string };

interface Session {
  stream: MediaStream;
  recorder: MediaRecorder;
  chunks: Blob[];
  type: string;
  started: number;
  stopped: Promise<void>;
  backstop: ReturnType<typeof setTimeout>;
  /** The page scrolled: the crop follows, and the video holds its last right picture until it is still. */
  move(crop: Rect): void;
  /** The page is about to scroll: the video holds its last right picture until it is still. */
  hold(): void;
  /** Puts the frames still waiting into the video. */
  finish(): Promise<void>;
  /** Throws the frames still waiting away. */
  drop(): void;
}

let session: Session | null = null;

async function start(message: Extract<RecorderMessage, { type: 'rec:start' }>): Promise<{ ok: true; type: string } | { ok: false; error: string }> {
  cancel();
  const type = recordingType((t) => MediaRecorder.isTypeSupported(t));
  if (!type) return { ok: false, error: 'This Chrome cannot record video' };
  const stream = await navigator.mediaDevices.getUserMedia({
    audio: false,
    video: {
      mandatory: {
        chromeMediaSource: 'tab',
        chromeMediaSourceId: message.streamId,
        maxWidth: Math.round(message.view.width * message.dpr),
        maxHeight: Math.round(message.view.height * message.dpr),
        maxFrameRate: 30,
      },
    } as MediaTrackConstraints,
  });
  const track = stream.getVideoTracks()[0]!;
  const { width, height } = message.size;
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
      restore: (keep) => {
        ctx.save();
        ctx.beginPath();
        ctx.rect(0, 0, width, height);
        if (keep) ctx.rect(keep.x, keep.y, keep.width, keep.height);
        ctx.clip('evenodd');
        ctx.clearRect(0, 0, width, height);
        ctx.drawImage(copies[trusted]!, 0, 0);
        ctx.restore();
      },
    },
    message.view,
    message.size,
  );
  // The first frames may still show the page before it turned to recording
  // (the blue frame's handles reach just inside the area): held until the
  // page says its recording look is on screen (rec:hold).
  painter.scrolling(performance.now());
  const processor = new MediaStreamTrackProcessor<VideoFrame>({ track });
  const generator = new MediaStreamTrackGenerator({ kind: 'video' });
  const writer = generator.writable.getWriter();
  let written: Promise<unknown> = Promise.resolve();
  // The video's frames wait a moment before they go in, so that word of a
  // scroll can still hold the ones that came just before it (VideoOutput).
  // A held frame goes in as the last picture that did, drawn afresh: Chrome
  // leaves out frames that share their picture with the one before.
  const last = new OffscreenCanvas(width, height);
  const lastCtx = last.getContext('2d')!;
  const output = new VideoOutput<VideoFrame>((at) => painter.held(at), {
    send: (frame) => {
      written = writer.write(frame).catch(() => frame.close());
    },
    keep: (frame) => {
      lastCtx.clearRect(0, 0, width, height);
      lastCtx.drawImage(frame, 0, 0, width, height);
    },
    repeat: (timestamp) => new VideoFrame(last, { timestamp }),
    close: (frame) => frame.close(),
  });
  const crop = { now: message.crop };
  // Every frame of the tab, cut to the area and drawn at the video's size.
  // Only the part of the area in the window is drawn, where it belongs in
  // the video; what has scrolled out of the window keeps its last picture
  // known to be right, instead of being stretched or replaced (AreaPainter).
  const reader = processor.readable.getReader();
  void (async () => {
    for (;;) {
      const { value: frame, done } = await reader.read();
      if (done || !frame) return;
      const now = performance.now();
      painter.frame(now, crop.now, { width: frame.displayWidth, height: frame.displayHeight }, (source, dest) =>
        ctx.drawImage(frame, source.x, source.y, source.width, source.height, dest.x, dest.y, dest.width, dest.height),
      );
      const timestamp = frame.timestamp;
      frame.close();
      output.push(now, new VideoFrame(canvas, { timestamp }), timestamp);
      output.release(now);
    }
  })().catch(() => undefined);
  // Frames still go in when the tab sends none for a while.
  const releaser = setInterval(() => output.release(performance.now()), 1000 / 60);
  const recorder = new MediaRecorder(new MediaStream([generator]), { mimeType: type, videoBitsPerSecond: message.bitrate });
  const chunks: Blob[] = [];
  recorder.ondataavailable = (e) => e.data.size && chunks.push(e.data);
  const stopped = new Promise<void>((resolve) => recorder.addEventListener('stop', () => resolve(), { once: true }));
  recorder.start(1000);
  session = {
    stream,
    recorder,
    chunks,
    type,
    started: performance.now(),
    stopped,
    // Nothing stopped it in time: it stops itself, and the next stop picks the video up.
    backstop: setTimeout(() => recorder.state !== 'inactive' && (output.flush(), recorder.stop()), RECORD_SECONDS * 1000 + 1500),
    move: (rect) => {
      if (sameRect(rect, crop.now)) return;
      crop.now = rect;
      painter.scrolling(performance.now());
    },
    hold: () => painter.scrolling(performance.now()),
    finish: async () => {
      clearInterval(releaser);
      await reader.cancel().catch(() => undefined);
      output.flush();
      await written;
    },
    drop: () => {
      clearInterval(releaser);
      void reader.cancel().catch(() => undefined);
      output.close();
    },
  };
  return { ok: true, type };
}

function release(s: Session) {
  clearTimeout(s.backstop);
  for (const t of s.stream.getTracks()) t.stop();
}

async function stop(): Promise<RecordingReply> {
  const s = session;
  if (!s) return { ok: false, error: 'Nothing is recording' };
  session = null;
  const ms = Math.round(performance.now() - s.started);
  // The frames still waiting go in first.
  if (s.recorder.state !== 'inactive') {
    await s.finish();
    s.recorder.stop();
  } else s.drop();
  await s.stopped;
  release(s);
  const blob = new Blob(s.chunks, { type: fileType(s.type) });
  if (!blob.size) return { ok: false, error: 'The recording is empty' };
  const data = await new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
  return { ok: true, data, type: fileType(s.type), bytes: blob.size, ms };
}

function cancel() {
  const s = session;
  if (!s) return;
  session = null;
  s.drop();
  if (s.recorder.state !== 'inactive') s.recorder.stop();
  release(s);
}

chrome.runtime.onMessage.addListener((message: RecorderMessage, _sender, reply) => {
  // Messages for the background, from the pages, come here too: only ours.
  if (message?.target !== 'offscreen') return false;
  switch (message.type) {
    case 'rec:start':
      start(message).then(reply, (e: unknown) => reply({ ok: false, error: e instanceof Error ? e.message : String(e) }));
      return true;
    case 'rec:crop':
      session?.move(message.crop);
      reply({ ok: true });
      return false;
    case 'rec:hold':
      session?.hold();
      reply({ ok: true });
      return false;
    case 'rec:stop':
      stop().then(reply, (e: unknown) => reply({ ok: false, error: e instanceof Error ? e.message : String(e) }));
      return true;
    case 'rec:cancel':
      cancel();
      reply({ ok: true });
      return false;
  }
  return false;
});
