// Motion's recording, from the background (extension-popup-area-recording 4):
// Chrome lends this tab's picture through chrome.tabCapture (the person
// started capturing on it, which lets the extension in), and the offscreen
// document records it, cropped to the area. One recording at a time. If the
// tab closes, navigates or reloads while it records, the recording is
// thrown away: nothing is kept.

import type { Rect } from '../shared/messages';
import { RECORD_SECONDS, recordingBitrate, recordingSize } from '../shared/recording';
import type { RecorderMessage, RecordingReply } from '../offscreen/recorder';

const OFFSCREEN = 'offscreen/index.html';
let recordingTab: number | null = null;

async function ensureRecorder() {
  if (await chrome.offscreen.hasDocument()) return;
  await chrome.offscreen.createDocument({ url: OFFSCREEN, reasons: [chrome.offscreen.Reason.USER_MEDIA], justification: 'Records the area of the tab the person chose to record, for a Motion save.' });
}

const toRecorder = <T>(message: RecorderMessage) => chrome.runtime.sendMessage(message) as Promise<T>;

export async function startRecording(tabId: number, crop: Rect, view: { width: number; height: number }, dpr: number): Promise<{ ok: true; type: string; maxMs: number } | { ok: false; error: string }> {
  try {
    if (recordingTab !== null) await cancelRecording();
    const streamId = await chrome.tabCapture.getMediaStreamId({ targetTabId: tabId });
    await ensureRecorder();
    const reply = await toRecorder<{ ok: true; type: string } | { ok: false; error: string }>({ target: 'offscreen', type: 'rec:start', streamId, crop, view, dpr, size: recordingSize(crop, dpr), bitrate: recordingBitrate() });
    if (!reply?.ok) return reply ?? { ok: false, error: 'The recorder did not answer' };
    recordingTab = tabId;
    return { ok: true, type: reply.type, maxMs: RECORD_SECONDS * 1000 };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

/** The area moved in the window (the page scrolled), or our UI moved over it: the crop and the cover follow. */
export async function moveRecording(tabId: number, crop: Rect, cover: Rect[] = []) {
  if (recordingTab !== tabId) return;
  await toRecorder({ target: 'offscreen', type: 'rec:crop', crop, cover }).catch(() => undefined);
}

/** The window is about to scroll, or our bar moved: the recorder holds its last right picture until things are still. */
export async function holdRecording(tabId: number) {
  if (recordingTab !== tabId) return;
  await toRecorder({ target: 'offscreen', type: 'rec:hold' }).catch(() => undefined);
}

export async function stopRecording(tabId: number): Promise<RecordingReply> {
  if (recordingTab !== tabId) return { ok: false, error: 'Nothing is recording on this tab' };
  recordingTab = null;
  const reply = await toRecorder<RecordingReply>({ target: 'offscreen', type: 'rec:stop' }).catch((e: unknown) => ({ ok: false as const, error: String(e) }));
  await chrome.offscreen.closeDocument().catch(() => undefined);
  return reply ?? { ok: false, error: 'The recorder did not answer' };
}

export async function cancelRecording(tabId?: number) {
  if (recordingTab === null || (tabId !== undefined && recordingTab !== tabId)) return;
  recordingTab = null;
  await toRecorder({ target: 'offscreen', type: 'rec:cancel' }).catch(() => undefined);
  await chrome.offscreen.closeDocument().catch(() => undefined);
}

/** The tab went away or loaded another page while it recorded: keep nothing. */
export function watchRecordingTab() {
  chrome.tabs.onRemoved.addListener((tabId) => void cancelRecording(tabId));
  chrome.tabs.onUpdated.addListener((tabId, change) => {
    if (change.status === 'loading' || change.url) void cancelRecording(tabId);
  });
}
