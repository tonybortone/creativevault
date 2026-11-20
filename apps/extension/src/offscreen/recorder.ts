// The recorder for Motion (extension-popup-area-recording 4), in an offscreen
// document because a service worker cannot use MediaRecorder. It takes the
// tab Chrome lends through chrome.tabCapture and records it cut to the area,
// at a steady 30 frames a second, no sound (shared/tabVideo). The background
// starts it, moves the crop when the page scrolls or the window changes
// size, and stops or cancels it. It stops by itself a moment after 30
// seconds, in case nothing else does, and tells the background when the
// tab's picture ends by itself, or the recorder fails.
//
// It says it records only once the tab's first frame came: a browser that
// lends the tab but sends no picture of it hears so at once. It also says
// when every frame at the start was black (dark), and the background then
// looks at the tab another way, to tell a black page from a black picture.

import { recordTab, type TabVideo } from '../shared/tabVideo';
import type { Rect } from '../shared/messages';
import type { FrameMark } from '../shared/calibrate';

export type RecorderMessage =
  | { target: 'offscreen'; type: 'rec:start'; streamId: string; crop: Rect; mark?: FrameMark | null; view: { width: number; height: number }; dpr: number; size: { width: number; height: number }; bitrate: number }
  | { target: 'offscreen'; type: 'rec:crop'; crop: Rect; cover?: Rect[]; view?: { width: number; height: number }; mark?: FrameMark | null }
  | { target: 'offscreen'; type: 'rec:hold' }
  | { target: 'offscreen'; type: 'rec:stop' }
  | { target: 'offscreen'; type: 'rec:cancel' };

export type RecordingReply = { ok: true; data: string; type: string; bytes: number; ms: number } | { ok: false; error: string };

let session: TabVideo | null = null;
/** Each start, so a start that ends after a newer one began leaves it alone. */
let starts = 0;

async function start(message: Extract<RecorderMessage, { type: 'rec:start' }>): Promise<{ ok: true; type: string; dark: boolean } | { ok: false; error: string }> {
  cancel();
  const mine = ++starts;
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
  let video: TabVideo | null = null;
  const started = await recordTab(stream, { crop: message.crop, mark: message.mark ?? null, view: message.view, size: message.size, bitrate: message.bitrate, checkDark: true }, (error) => {
    // The browser stopped lending the tab (it crashed, or another capture
    // took it), or the recorder failed: nothing is kept, and the background
    // tells the page at once.
    if (!video || session !== video) return;
    cancel();
    void chrome.runtime.sendMessage({ type: 'rec:lost', ...(error ? { error } : {}) }).catch(() => undefined);
  });
  if (!started.ok) {
    console.warn('CreativeVault:', started.error);
    return started;
  }
  if (mine !== starts) {
    started.video.cancel();
    return { ok: false, error: 'Nothing is recording' };
  }
  session = video = started.video;
  return { ok: true, type: started.video.type, dark: started.dark };
}

async function stop(): Promise<RecordingReply> {
  const s = session;
  if (!s) return { ok: false, error: 'Nothing is recording' };
  session = null;
  const video = await s.stop();
  if (!video.ok) {
    console.warn('CreativeVault:', video.error);
    return video;
  }
  const data = await new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(video.blob);
  });
  return { ok: true, data, type: video.type, bytes: video.blob.size, ms: video.ms };
}

function cancel() {
  const s = session;
  if (!s) return;
  session = null;
  s.cancel();
}

chrome.runtime.onMessage.addListener((message: RecorderMessage, _sender, reply) => {
  // Messages for the background, from the pages, come here too: only ours.
  if (message?.target !== 'offscreen') return false;
  switch (message.type) {
    case 'rec:start':
      start(message).then(reply, (e: unknown) => reply({ ok: false, error: e instanceof Error ? e.message : String(e) }));
      return true;
    case 'rec:crop':
      session?.move(message.crop, message.cover ?? [], message.view, message.mark);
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
      starts++;
      cancel();
      reply({ ok: true });
      return false;
  }
  return false;
});
