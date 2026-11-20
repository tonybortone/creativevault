// Motion's recording, from the background (extension-popup-area-recording 4):
// Chrome lends this tab's picture through chrome.tabCapture (the person
// started capturing on it, which lets the extension in), and the offscreen
// document records it, cropped to the area. One recording at a time.
//
// A recording belongs to the document that started it. The page may change
// its address without leaving that document (history.pushState,
// replaceState, a #hash: a site opening a shot or the next video), and the
// document, its content script and the tab's picture all go on: so does the
// recording. It ends, keeping nothing, only when the document goes away:
// the tab closes, reloads or loads another page. Chrome reports all of these
// as the tab loading, so the background asks the document whether it is
// still there, and the page also says so itself as it goes (pagehide).
//
// Chrome can stop the service worker and start it again at any time, while
// the offscreen recorder goes on: which tab records is kept in
// chrome.storage.session too, and picked up again when the worker starts.
//
// When the background ends or loses a recording, it tells the page, so the
// bar ends at once with the reason, instead of counting on.
//
// Starts, stops and ends run one at a time, in the order they came: a start
// that fails and closes the recorder never closes one a newer start opened.
//
// A recorder whose frames were all black at the start may be recording a
// black page, or a browser may send a black picture of the tab (its tab
// surfaces cannot be read back). The background then takes the tab's picture
// another way (captureVisibleTab): when that shows something, or cannot be
// taken, the browser sent no real picture, and the page offers sharing.

import type { Rect } from '../shared/messages';
import { BLACK_PICTURE, LIT_LEVEL, RECORD_SECONDS, allDark, endReason, recordingBitrate, recordingSize, type RecordingEnd } from '../shared/recording';
import type { RecorderMessage, RecordingReply } from '../offscreen/recorder';
import type { FrameMark } from '../shared/calibrate';

const OFFSCREEN = 'offscreen/index.html';
const STORE_KEY = 'recording';

/** The recording now: its tab, the document that started it, and when. */
export interface Live {
  tabId: number;
  documentId?: string;
  started: number;
}

export type StartReply = { ok: true; type: string; maxMs: number } | { ok: false; error: string; reason: RecordingEnd };
export type StopReply = RecordingReply | { ok: false; error: string; reason: RecordingEnd };

/** What the recording needs from Chrome; tests give their own. */
export interface RecordingDeps {
  streamId(tabId: number): Promise<string>;
  hasRecorder(): Promise<boolean>;
  openRecorder(): Promise<void>;
  closeRecorder(): Promise<void>;
  toRecorder<T>(message: RecorderMessage): Promise<T>;
  /** Is that document (the tab's top frame when there is no id) still there, with our content script? */
  answers(tabId: number, documentId?: string): Promise<boolean>;
  /** Tells that document its recording ended, and why. */
  tell(tabId: number, documentId: string | undefined, reason: RecordingEnd): Promise<void>;
  /** The page that recorded went away: the tab's next page says why, when Chrome lets the extension in. */
  tellNextPage(tabId: number): void;
  /** Does the tab's own picture, taken another way, show something? null when it cannot be taken. */
  pageShows(tabId: number): Promise<boolean | null>;
  load(): Promise<Live | null>;
  save(live: Live | null): Promise<void>;
  now(): number;
}

const isLive = (v: unknown): v is Live => typeof v === 'object' && v !== null && typeof (v as Live).tabId === 'number' && typeof (v as Live).started === 'number';

export function chromeRecordingDeps(tellNextPage: (tabId: number) => void): RecordingDeps {
  const where = (documentId?: string) => (documentId ? { documentId } : { frameId: 0 });
  return {
    streamId: (tabId) => chrome.tabCapture.getMediaStreamId({ targetTabId: tabId }),
    hasRecorder: () => chrome.offscreen.hasDocument(),
    openRecorder: () =>
      chrome.offscreen.createDocument({ url: OFFSCREEN, reasons: [chrome.offscreen.Reason.USER_MEDIA], justification: 'Records the area of the tab the person chose to record, for a Motion save.' }),
    closeRecorder: () => chrome.offscreen.closeDocument(),
    toRecorder: <T>(message: RecorderMessage) => chrome.runtime.sendMessage(message) as Promise<T>,
    answers: async (tabId, documentId) => {
      try {
        const reply = await chrome.tabs.sendMessage(tabId, { type: 'cv:ping' }, where(documentId));
        return (reply as { ok?: boolean } | undefined)?.ok === true;
      } catch {
        return false;
      }
    },
    tell: async (tabId, documentId, reason) => {
      await chrome.tabs.sendMessage(tabId, { type: 'rec:ended', reason }, where(documentId));
    },
    tellNextPage,
    pageShows: async (tabId) => {
      try {
        const tab = await chrome.tabs.get(tabId);
        if (!tab.active) return null;
        const url = await chrome.tabs.captureVisibleTab(tab.windowId, { format: 'jpeg', quality: 60 });
        const bitmap = await createImageBitmap(await (await fetch(url)).blob());
        const small = new OffscreenCanvas(32, 18);
        const ctx = small.getContext('2d', { willReadFrequently: true })!;
        ctx.drawImage(bitmap, 0, 0, small.width, small.height);
        bitmap.close();
        return !allDark(ctx.getImageData(0, 0, small.width, small.height).data, LIT_LEVEL);
      } catch (e) {
        console.warn('CreativeVault: the tab could not be looked at', e);
        return null;
      }
    },
    load: async () => {
      const { [STORE_KEY]: stored } = await chrome.storage.session.get(STORE_KEY);
      return isLive(stored) ? stored : null;
    },
    save: (live) => (live ? chrome.storage.session.set({ [STORE_KEY]: live }) : chrome.storage.session.remove(STORE_KEY)),
    now: () => Date.now(),
  };
}

export class Recordings {
  private live: Live | null = null;
  /** The last start, stop or end, which the next waits for. */
  private turn: Promise<unknown> = Promise.resolve();
  /** The recording kept in storage, picked up once as the worker starts. Every call waits for it. */
  private readonly ready: Promise<void>;

  constructor(private readonly deps: RecordingDeps) {
    this.ready = this.restore();
  }

  private async restore() {
    const stored = await this.deps.load().catch(() => null);
    if (!stored) return;
    if (await this.deps.hasRecorder().catch(() => false)) {
      this.live = stored;
      return;
    }
    // The recorder went with the worker: the page hears it at once.
    await this.deps.save(null).catch(() => undefined);
    await this.deps.tell(stored.tabId, stored.documentId, 'stopped').catch(() => undefined);
  }

  /** Runs `work` after every start, stop and end before it. */
  private inTurn<T>(work: () => Promise<T>): Promise<T> {
    const run = this.turn.then(work, work);
    this.turn = run.catch(() => undefined);
    return run;
  }

  start(tabId: number, documentId: string | undefined, crop: Rect, view: { width: number; height: number }, dpr: number, mark: FrameMark | null = null): Promise<StartReply> {
    return this.inTurn(() => this.startNow(tabId, documentId, crop, view, dpr, mark));
  }

  private async startNow(tabId: number, documentId: string | undefined, crop: Rect, view: { width: number; height: number }, dpr: number, mark: FrameMark | null): Promise<StartReply> {
    await this.ready;
    const prior = this.live;
    // A recording in another tab ends: CreativeVault ended it, and its page says so.
    if (prior) await this.end(prior, prior.tabId === tabId ? null : 'replaced');
    try {
      const reply = await this.startRecorder(tabId, crop, view, dpr, mark);
      if (!reply?.ok) {
        const error = reply?.error ?? 'The recorder did not answer';
        await this.deps.closeRecorder().catch(() => undefined);
        return { ok: false, error, reason: endReason(error) };
      }
      // Every frame black at the start: a black page, or no real picture of the tab.
      if (reply.dark && (await this.deps.pageShows(tabId).catch(() => null)) !== false) {
        console.warn('CreativeVault:', BLACK_PICTURE);
        await this.deps.toRecorder({ target: 'offscreen', type: 'rec:cancel' }).catch(() => undefined);
        await this.deps.closeRecorder().catch(() => undefined);
        return { ok: false, error: BLACK_PICTURE, reason: 'blank' };
      }
      this.live = { tabId, documentId, started: this.deps.now() };
      await this.deps.save(this.live).catch(() => undefined);
      return { ok: true, type: reply.type, maxMs: RECORD_SECONDS * 1000 };
    } catch (e) {
      const error = e instanceof Error ? e.message : String(e);
      await this.deps.closeRecorder().catch(() => undefined);
      return { ok: false, error, reason: endReason(error) };
    }
  }

  /**
   * The recorder first, then the tab's stream id, which lasts only a moment.
   * A tab still held by a capture (one of ours that did not let go) is let go
   * by closing the recorder, and asked for once more.
   */
  private async startRecorder(tabId: number, crop: Rect, view: { width: number; height: number }, dpr: number, mark: FrameMark | null, again = true): Promise<{ ok: true; type: string; dark?: boolean } | { ok: false; error: string }> {
    if (!(await this.deps.hasRecorder())) await this.deps.openRecorder();
    let streamId: string;
    try {
      streamId = await this.deps.streamId(tabId);
    } catch (e) {
      if (!again || endReason(e instanceof Error ? e.message : String(e)) !== 'busy') throw e;
      await this.deps.closeRecorder().catch(() => undefined);
      return this.startRecorder(tabId, crop, view, dpr, mark, false);
    }
    return this.deps.toRecorder<{ ok: true; type: string; dark?: boolean } | { ok: false; error: string }>({ target: 'offscreen', type: 'rec:start', streamId, crop, mark, view, dpr, size: recordingSize(crop, dpr), bitrate: recordingBitrate() });
  }

  /** The area moved in the window (the page scrolled), our UI moved over it, or the window changed size: the crop, the cover, the window and our frame follow. */
  async move(tabId: number, crop: Rect, cover: Rect[] = [], view?: { width: number; height: number }, mark?: FrameMark | null) {
    await this.ready;
    if (this.live?.tabId !== tabId) return;
    await this.deps.toRecorder({ target: 'offscreen', type: 'rec:crop', crop, cover, ...(view ? { view } : {}), ...(mark !== undefined ? { mark } : {}) }).catch(() => undefined);
  }

  /** The window is about to scroll, or our bar moved: the recorder holds its last right picture until things are still. */
  async hold(tabId: number) {
    await this.ready;
    if (this.live?.tabId !== tabId) return;
    await this.deps.toRecorder({ target: 'offscreen', type: 'rec:hold' }).catch(() => undefined);
  }

  stop(tabId: number): Promise<StopReply> {
    return this.inTurn(() => this.stopNow(tabId));
  }

  private async stopNow(tabId: number): Promise<StopReply> {
    await this.ready;
    const live = this.live;
    if (!live || live.tabId !== tabId) return { ok: false, error: 'Nothing is recording on this tab', reason: 'stopped' };
    this.live = null;
    await this.deps.save(null).catch(() => undefined);
    const reply = await this.deps.toRecorder<RecordingReply>({ target: 'offscreen', type: 'rec:stop' }).catch((e: unknown) => ({ ok: false as const, error: String(e) }));
    await this.deps.closeRecorder().catch(() => undefined);
    if (!reply) return { ok: false, error: 'The recorder did not answer', reason: 'stopped' };
    return reply.ok ? reply : { ...reply, reason: endReason(reply.error) };
  }

  /**
   * The page ends its recording: Cancel, Escape, the tab hidden, or the page
   * going away (left), whose next page then says why. Only the document that
   * recorded can end it.
   */
  cancel(tabId: number, from: { documentId?: string; left?: boolean }) {
    return this.inTurn(() => this.cancelNow(tabId, from));
  }

  private async cancelNow(tabId: number, from: { documentId?: string; left?: boolean }) {
    await this.ready;
    const live = this.live;
    if (live && live.tabId === tabId && (!from.documentId || !live.documentId || live.documentId === from.documentId)) await this.end(live, null);
    // The page says it went away while it recorded, also when it had ended the recording a moment before.
    if (from.left) this.deps.tellNextPage(tabId);
  }

  /** The tab closed: nothing is kept, and there is nobody to tell. */
  tabRemoved(tabId: number) {
    return this.inTurn(async () => {
      await this.ready;
      if (this.live?.tabId === tabId) await this.end(this.live, null);
    });
  }

  /**
   * Chrome says the tab is loading or changed its address. That is a new
   * page only when the document that recorded no longer answers.
   */
  async tabUpdated(tabId: number, change: { status?: string; url?: string }) {
    if (change.status === undefined && change.url === undefined) return;
    await this.inTurn(() => this.tabUpdatedNow(tabId));
  }

  private async tabUpdatedNow(tabId: number) {
    await this.ready;
    const live = this.live;
    if (!live || live.tabId !== tabId) return;
    if (await this.deps.answers(tabId, live.documentId)) return;
    if (this.live !== live) return;
    await this.end(live, null);
    this.deps.tellNextPage(tabId);
  }

  /** The recorder lost the tab's picture (the browser stopped lending it), or could not go on recording it. */
  lost(error?: string) {
    return this.inTurn(async () => {
      await this.ready;
      if (!this.live) return;
      await this.end(this.live, error ? endReason(error) : 'stopped');
    });
  }

  /** Throws the recording away; the page hears why when it did not end it itself. */
  private async end(live: Live, reason: RecordingEnd | null) {
    if (this.live === live) this.live = null;
    await this.deps.save(null).catch(() => undefined);
    await this.deps.toRecorder({ target: 'offscreen', type: 'rec:cancel' }).catch(() => undefined);
    await this.deps.closeRecorder().catch(() => undefined);
    if (reason) await this.deps.tell(live.tabId, live.documentId, reason).catch(() => undefined);
  }
}
