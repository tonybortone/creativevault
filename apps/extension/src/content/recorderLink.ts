// Where a Motion recording runs, as the page sees it. Most of the time in the
// background's offscreen recorder, on the tab the browser lends through
// chrome.tabCapture. A browser may lend the tab and send no picture of it,
// though, or only a black one (the start says so within 2 seconds): then this page asks
// the browser to share this tab with it (getDisplayMedia, preferring this
// tab: the browser shows its own prompt, and while it records, its own
// sharing bar), and records it itself, the same way (shared/tabVideo). No
// permission of the extension's is needed for that.

import { send } from './instance';
import { NO_PICTURE, recordTab } from '../shared/tabVideo';
import { endReason, recordingBitrate, recordingSize, type RecordingEnd } from '../shared/recording';
import type { Rect } from '../shared/messages';
import type { FrameMark } from '../shared/calibrate';
import type { StopReply } from '../background/recording';

type Size = { width: number; height: number };

export interface RecorderLink {
  /** The recording runs in this page, on a tab the person shared. */
  readonly here: boolean;
  /** Where the area is in the window (as the screen shows it), what our UI covers of it, the window's size, and where our red frame is drawn (null while hidden). */
  crop(crop: Rect, cover: Rect[], view: Size, mark: FrameMark | null): void;
  /** The page is about to scroll: the video holds its last right picture. */
  hold(): void;
  stop(): Promise<StopReply>;
  cancel(): void;
}

/** The background's recorder, on the tab chrome.tabCapture lends. */
export const backgroundRecorder: RecorderLink = {
  here: false,
  crop: (crop, cover, view, mark) => void send({ type: 'rec:crop', crop, cover, view, mark }).catch(() => undefined),
  hold: () => void send({ type: 'rec:hold' }).catch(() => undefined),
  stop: () => send<StopReply>({ type: 'rec:stop' }).catch((e: unknown) => ({ ok: false as const, error: String(e), reason: 'stopped' as const })),
  cancel: () => void send({ type: 'rec:cancel' }).catch(() => undefined),
};

/** Said when the person did not share the tab. */
export const NOT_SHARED = 'The tab was not shared';

export type SharedStart = { ok: true; link: RecorderLink } | { ok: false; error: string; reason: RecordingEnd | 'again' };

/** Can this page ask to share the tab at all? Its Permissions Policy may not let it. */
function mayShare(doc: Document): boolean {
  const policy = (doc as Document & { permissionsPolicy?: { allowsFeature(f: string): boolean }; featurePolicy?: { allowsFeature(f: string): boolean } }).permissionsPolicy ?? (doc as Document & { featurePolicy?: { allowsFeature(f: string): boolean } }).featurePolicy;
  try {
    return policy ? policy.allowsFeature('display-capture') : true;
  } catch {
    return true;
  }
}

/**
 * Records this tab, shared by the person, cut to `crop` (window CSS
 * pixels); `mark` is where our red frame is drawn, which the recorder finds
 * in the shared picture (the browser may show its sharing bar in it). Called while the Record press still counts as the person's
 * (the browser asks only then): `again` when it no longer did, so that the
 * next press of Record asks at once. `lost` hears when sharing stops (the
 * browser's Stop sharing) or the recorder fails, with why.
 */
export async function recordSharedTab(crop: Rect, dpr: number, lost: (error?: string) => void, mark: () => FrameMark | null = () => null): Promise<SharedStart> {
  const devices = navigator.mediaDevices as (MediaDevices & { getDisplayMedia?: MediaDevices['getDisplayMedia'] }) | undefined;
  if (typeof devices?.getDisplayMedia !== 'function' || !mayShare(document)) return { ok: false, error: NO_PICTURE, reason: 'blank' };
  let stream: MediaStream;
  try {
    stream = await devices.getDisplayMedia({
      video: { displaySurface: 'browser', frameRate: 30 },
      audio: false,
      preferCurrentTab: true,
      selfBrowserSurface: 'include',
      surfaceSwitching: 'exclude',
      monitorTypeSurfaces: 'exclude',
    } as DisplayMediaStreamOptions);
  } catch (e) {
    const name = e instanceof DOMException ? e.name : '';
    console.warn('CreativeVault: sharing the tab failed', e);
    if (name === 'NotAllowedError') return { ok: false, error: NOT_SHARED, reason: 'declined' };
    // The press of Record no longer counts as the person's: the next one asks at once.
    if (name === 'InvalidStateError') return { ok: false, error: String(e), reason: 'again' };
    return { ok: false, error: NO_PICTURE, reason: 'blank' };
  }
  const surface = stream.getVideoTracks()[0]?.getSettings().displaySurface;
  if (surface && surface !== 'browser') {
    for (const t of stream.getTracks()) t.stop();
    return { ok: false, error: NOT_SHARED, reason: 'declined' };
  }
  // The window and our frame as they are now: the browser's sharing bar may have changed the window's size meanwhile.
  const view = { width: window.innerWidth, height: window.innerHeight };
  const started = await recordTab(stream, { crop, mark: mark(), view, size: recordingSize(crop, dpr), bitrate: recordingBitrate() }, lost);
  if (!started.ok) return { ok: false, error: started.error, reason: endReason(started.error) };
  const video = started.video;
  return {
    ok: true,
    link: {
      here: true,
      crop: (rect, cover, size, frame) => video.move(rect, cover, size, frame),
      hold: () => video.hold(),
      stop: async () => {
        const done = await video.stop();
        if (!done.ok) return { ...done, reason: endReason(done.error) };
        const data = await new Promise<string>((resolve, reject) => {
          const reader = new FileReader();
          reader.onload = () => resolve(String(reader.result));
          reader.onerror = () => reject(reader.error);
          reader.readAsDataURL(done.blob);
        });
        return { ok: true, data, type: done.type, bytes: done.blob.size, ms: done.ms };
      },
      cancel: () => video.cancel(),
    },
  };
}
