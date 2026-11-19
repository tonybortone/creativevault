// The background's side of a Motion recording: which tab and page it belongs
// to, what ends it, what survives, what it tells the page, and how it comes
// back after Chrome restarts the service worker.

import { Recordings, type Live, type RecordingDeps } from '../../src/background/recording';
import type { RecordingEnd } from '../../src/shared/recording';

const crop = { x: 10, y: 20, width: 300, height: 200 };
const view = { width: 1280, height: 800 };
const video = { ok: true as const, data: 'data:video/mp4;base64,AAAA', type: 'video/mp4', bytes: 3, ms: 3000 };

interface Fake {
  deps: RecordingDeps;
  sent: string[];
  told: { tabId: number; documentId?: string; reason: RecordingEnd }[];
  nextPage: number[];
  stored: { value: Live | null };
  recorder: { open: boolean; stop: unknown };
  pages: Map<string, boolean>;
  streamError: string | null;
  /** streamId fails with streamError this many times, then works. */
  streamErrors: number;
  startReply: unknown;
  /** Replies to rec:start, one each, before startReply. */
  startReplies: unknown[];
  /** What the tab's own picture (captureVisibleTab) shows: lit, black, or nothing to tell. */
  shows: boolean | null;
  order: string[];
}

/** A Chrome of our own: the recorder, the pages that answer, and chrome.storage.session. */
function fake(stored: Live | null = null, recorderOpen = false): Fake {
  const f: Fake = {
    sent: [],
    told: [],
    nextPage: [],
    stored: { value: stored },
    recorder: { open: recorderOpen, stop: video },
    pages: new Map(),
    streamError: null,
    streamErrors: Infinity,
    startReply: { ok: true, type: 'video/mp4' },
    startReplies: [],
    shows: true,
    order: [],
    deps: undefined as unknown as RecordingDeps,
  };
  f.deps = {
    streamId: async () => {
      f.order.push('streamId');
      if (f.streamError && f.streamErrors-- > 0) throw new Error(f.streamError);
      return 'stream';
    },
    hasRecorder: async () => f.recorder.open,
    openRecorder: async () => void (f.order.push('open'), (f.recorder.open = true)),
    closeRecorder: async () => void (f.order.push('close'), (f.recorder.open = false)),
    toRecorder: async <T>(m: { type: string }) => {
      f.sent.push(m.type);
      if (m.type === 'rec:start') return (f.startReplies.length ? f.startReplies.shift() : f.startReply) as T;
      if (m.type === 'rec:stop') return f.recorder.stop as T;
      return { ok: true } as T;
    },
    answers: async (_tabId, documentId) => f.pages.get(documentId ?? '') ?? false,
    tell: async (tabId, documentId, reason) => void f.told.push({ tabId, documentId, reason }),
    tellNextPage: (tabId) => void f.nextPage.push(tabId),
    pageShows: async () => (f.order.push('peek'), f.shows),
    load: async () => f.stored.value,
    save: async (live) => void (f.stored.value = live),
    now: () => 1000,
  };
  return f;
}

async function recording(f = fake()) {
  const r = new Recordings(f.deps);
  f.pages.set('doc-a', true);
  expect(await r.start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: true, type: 'video/mp4' });
  return r;
}

describe('a recording and its page', () => {
  it('survives every same document navigation: pushState, replaceState, a #hash, a frame loading', async () => {
    const f = fake();
    const r = await recording(f);
    // Chrome reports these as the tab loading, or its address changing, while the document stays.
    await r.tabUpdated(7, { status: 'loading' });
    await r.tabUpdated(7, { url: 'https://dribbble.com/shots/1' });
    await r.tabUpdated(7, { status: 'complete' });
    expect(f.sent).toEqual(['rec:start']);
    expect(f.told).toEqual([]);
    expect(await r.stop(7)).toEqual(video);
    expect(f.sent).toEqual(['rec:start', 'rec:stop']);
  });

  it('ends, keeping nothing, once the document that recorded no longer answers (a reload, another page)', async () => {
    const f = fake();
    const r = await recording(f);
    f.pages.set('doc-a', false);
    await r.tabUpdated(7, { status: 'loading' });
    expect(f.sent).toEqual(['rec:start', 'rec:cancel']);
    expect(f.recorder.open).toBe(false);
    expect(f.stored.value).toBeNull();
    // The page that recorded is gone: the next page of the tab says why.
    expect(f.nextPage).toEqual([7]);
    expect(await r.stop(7)).toMatchObject({ ok: false, reason: 'stopped' });
  });

  it('ends when the page says it is going away, and says so on the next page', async () => {
    const f = fake();
    const r = await recording(f);
    await r.cancel(7, { documentId: 'doc-a', left: true });
    expect(f.sent).toEqual(['rec:start', 'rec:cancel']);
    expect(f.nextPage).toEqual([7]);
    // The page ended it itself already (it was hidden first): the next page still says why.
    await r.cancel(7, { documentId: 'doc-a', left: true });
    expect(f.nextPage).toEqual([7, 7]);
  });

  it('ignores the tabs it does not record, and a cancel from another document of the tab', async () => {
    const f = fake();
    const r = await recording(f);
    await r.tabUpdated(8, { status: 'loading' });
    await r.tabRemoved(8);
    await r.cancel(8, {});
    await r.cancel(7, { documentId: 'doc-old' });
    expect(f.sent).toEqual(['rec:start']);
    expect(await r.stop(8)).toMatchObject({ ok: false });
    expect(await r.stop(7)).toEqual(video);
  });

  it('ends quietly when its tab closes, or when the person cancels', async () => {
    const f = fake();
    const r = await recording(f);
    await r.tabRemoved(7);
    expect(f.sent).toEqual(['rec:start', 'rec:cancel']);
    expect(f.told).toEqual([]);
    expect(f.nextPage).toEqual([]);
    const g = fake();
    const s = await recording(g);
    await s.cancel(7, { documentId: 'doc-a' });
    expect(g.sent).toEqual(['rec:start', 'rec:cancel']);
    expect(g.told).toEqual([]);
    expect(g.nextPage).toEqual([]);
  });
});

describe('what the page is told', () => {
  it('when the recorder loses the tab picture, the page hears it at once', async () => {
    const f = fake();
    const r = await recording(f);
    await r.lost();
    expect(f.told).toEqual([{ tabId: 7, documentId: 'doc-a', reason: 'stopped' }]);
    expect(f.recorder.open).toBe(false);
  });

  it('when another tab starts recording, the first page hears that, not that the browser stopped it', async () => {
    const f = fake();
    const r = await recording(f);
    expect(await r.start(9, 'doc-b', crop, view, 2)).toMatchObject({ ok: true });
    expect(f.told).toEqual([{ tabId: 7, documentId: 'doc-a', reason: 'replaced' }]);
    expect(f.stored.value).toMatchObject({ tabId: 9, documentId: 'doc-b' });
  });

  it('a start Chrome refuses says why, in words the page can show', async () => {
    const f = fake();
    f.streamError = 'Extension has not been invoked for the current page (see activeTab permission). Chrome pages cannot be captured.';
    const r = new Recordings(f.deps);
    expect(await r.start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: false, reason: 'refused' });
    expect(f.stored.value).toBeNull();
  });

  it('opens the recorder before it asks for the tab, whose id lasts only a moment', async () => {
    const f = fake();
    await recording(f);
    expect(f.order.slice(0, 2)).toEqual(['open', 'streamId']);
  });

  it('a tab still held by a capture of ours is let go and asked for again, once', async () => {
    const f = fake();
    f.streamError = 'Cannot capture a tab with an active stream.';
    f.streamErrors = 1;
    const r = new Recordings(f.deps);
    expect(await r.start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: true });
    expect(f.order).toEqual(['open', 'streamId', 'close', 'open', 'streamId']);
    // Held by something else: it says so, and never tells the person to refresh.
    const g = fake();
    g.streamError = 'Cannot capture a tab with an active stream.';
    expect(await new Recordings(g.deps).start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: false, reason: 'busy' });
    expect(g.recorder.open).toBe(false);
  });

  it('a browser that lends the tab but sends no picture of it says so at once, and the recorder closes', async () => {
    const f = fake();
    f.startReply = { ok: false, error: 'The browser sent no picture of the tab' };
    const r = new Recordings(f.deps);
    expect(await r.start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: false, reason: 'blank' });
    expect(f.recorder.open).toBe(false);
    expect(f.stored.value).toBeNull();
  });

  it('a recorder whose tab picture is black, while the tab itself shows something, sends no picture: blank, and the recorder closes', async () => {
    const f = fake();
    f.startReply = { ok: true, type: 'video/mp4', dark: true };
    const r = new Recordings(f.deps);
    expect(await r.start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: false, reason: 'blank', error: 'The browser sent a black picture of the tab' });
    expect(f.sent).toContain('rec:cancel');
    expect(f.recorder.open).toBe(false);
    expect(f.stored.value).toBeNull();
    // Nothing to compare with (the browser would not show the tab another way): blank too, and the page offers sharing.
    const g = fake();
    g.startReply = { ok: true, type: 'video/mp4', dark: true };
    g.shows = null;
    expect(await new Recordings(g.deps).start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: false, reason: 'blank' });
  });

  it('a black page is a black page: when the tab itself is black too, it records', async () => {
    const f = fake();
    f.startReply = { ok: true, type: 'video/mp4', dark: true };
    f.shows = false;
    expect(await new Recordings(f.deps).start(7, 'doc-a', crop, view, 2)).toMatchObject({ ok: true });
    expect(f.recorder.open).toBe(true);
    // A picture that is not black is never checked again.
    const g = fake();
    await recording(g);
    expect(g.order).not.toContain('peek');
  });

  it('starts one at a time: a start that fails never closes the recorder a newer start opened', async () => {
    const f = fake();
    let answerFirst!: (v: unknown) => void;
    f.startReplies = [new Promise((r) => (answerFirst = r))];
    const r = new Recordings(f.deps);
    const first = r.start(7, 'doc-a', crop, view, 2);
    await new Promise((res) => setTimeout(res, 10));
    // Cancelled, the area drawn again, and Record pressed while the first still waits for a picture.
    const second = r.start(7, 'doc-a', crop, view, 2);
    await new Promise((res) => setTimeout(res, 10));
    answerFirst({ ok: false, error: 'The browser sent no picture of the tab' });
    expect(await first).toMatchObject({ ok: false, reason: 'blank' });
    expect(await second).toMatchObject({ ok: true });
    expect(f.recorder.open).toBe(true);
    expect(f.stored.value).toMatchObject({ tabId: 7 });
  });

  it('a stop that finds an empty or too large video says which', async () => {
    const f = fake();
    f.recorder.stop = { ok: false, error: 'The recording is empty' };
    expect(await (await recording(f)).stop(7)).toMatchObject({ ok: false, reason: 'empty' });
    const g = fake();
    g.recorder.stop = { ok: false, error: 'Message length exceeded maximum allowed length.' };
    expect(await (await recording(g)).stop(7)).toMatchObject({ ok: false, reason: 'too-large' });
  });
});

describe('a service worker Chrome restarted mid recording', () => {
  it('keeps the tab and the start time in chrome.storage.session while it records, and clears them after', async () => {
    const f = fake();
    const r = await recording(f);
    expect(f.stored.value).toEqual({ tabId: 7, documentId: 'doc-a', started: 1000 });
    await r.stop(7);
    expect(f.stored.value).toBeNull();
    const g = fake();
    const s = await recording(g);
    await s.cancel(7, { documentId: 'doc-a' });
    expect(g.stored.value).toBeNull();
  });

  it('picks the recording up from storage and the recorder still open: stop, crop and hold reach it', async () => {
    const f = fake({ tabId: 7, documentId: 'doc-a', started: 1000 }, true);
    const r = new Recordings(f.deps);
    await r.move(7, crop, []);
    await r.hold(7);
    expect(await r.stop(7)).toEqual(video);
    expect(f.sent).toEqual(['rec:crop', 'rec:hold', 'rec:stop']);
    expect(f.stored.value).toBeNull();
  });

  it('a cancel and a page going away reach it too', async () => {
    const f = fake({ tabId: 7, documentId: 'doc-a', started: 1000 }, true);
    const r = new Recordings(f.deps);
    await r.tabUpdated(7, { status: 'loading' });
    expect(f.sent).toEqual(['rec:cancel']);
    expect(f.nextPage).toEqual([7]);
    const g = fake({ tabId: 7, documentId: 'doc-a', started: 1000 }, true);
    await new Recordings(g.deps).cancel(7, { documentId: 'doc-a' });
    expect(g.sent).toEqual(['rec:cancel']);
  });

  it('with the recorder gone too, the page hears its recording stopped, and Stop says so', async () => {
    const f = fake({ tabId: 7, documentId: 'doc-a', started: 1000 }, false);
    const r = new Recordings(f.deps);
    expect(await r.stop(7)).toMatchObject({ ok: false, reason: 'stopped' });
    expect(f.told).toEqual([{ tabId: 7, documentId: 'doc-a', reason: 'stopped' }]);
    expect(f.stored.value).toBeNull();
    expect(f.sent).toEqual([]);
  });
});
