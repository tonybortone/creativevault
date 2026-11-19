// Why a recording ended without a video, and the line the page shows for it:
// the real reason, never one line for every problem.

import { endReason, endWords, type RecordingEnd } from '../../src/shared/recording';

describe('why a recording kept nothing', () => {
  it('reads the reason from what Chrome, the recorder or the background said', () => {
    expect(endReason('Extension has not been invoked for the current page (see activeTab permission). Chrome pages cannot be captured.')).toBe('refused');
    // Another capture holds the tab: refreshing the page would not help.
    expect(endReason('Cannot capture a tab with an active stream.')).toBe('busy');
    expect(endReason('This browser cannot record video')).toBe('unsupported');
    // The browser lent the tab but sent no picture of it.
    expect(endReason('The browser sent no picture of the tab')).toBe('blank');
    expect(endReason('The tab was not shared')).toBe('declined');
    expect(endReason('The recording is empty')).toBe('empty');
    expect(endReason('Message length exceeded maximum allowed length.')).toBe('too-large');
    expect(endReason('Nothing is recording on this tab')).toBe('stopped');
    expect(endReason('Nothing is recording')).toBe('stopped');
    expect(endReason('Could not establish connection. Receiving end does not exist.')).toBe('stopped');
    expect(endReason('Error: Extension context invalidated.')).toBe('updated');
    expect(endReason('Something nobody expected')).toBe('failed');
  });

  it('says what happened and what to do, in short plain lines', () => {
    const all: RecordingEnd[] = ['left', 'reloaded', 'navigated', 'stopped', 'replaced', 'refused', 'busy', 'blank', 'declined', 'empty', 'too-large', 'unsupported', 'updated', 'failed'];
    for (const reason of all) {
      const { title, detail } = endWords(reason);
      expect(title.length, reason).toBeGreaterThan(0);
      expect(detail.length, reason).toBeLessThan(90);
      // No dashes as punctuation in what the person reads.
      expect(`${title} ${detail}`, reason).not.toMatch(/[–—]| - /);
    }
    expect(endWords('reloaded').detail).toMatch(/reloaded/);
    expect(endWords('navigated').detail).toMatch(/another page/);
    // Words true in every Chromium browser, not only in Chrome.
    for (const reason of all) expect(`${endWords(reason).title} ${endWords(reason).detail}`, reason).not.toMatch(/Chrome/);
    expect(endWords('stopped').detail).toMatch(/The browser stopped the recording/);
    expect(endWords('refused').detail).toMatch(/Refresh the page/);
    // A recording CreativeVault itself ended, because another tab started one, says so.
    expect(endWords('replaced').detail).toMatch(/another tab/);
    // Busy is not cured by a refresh.
    expect(endWords('busy').detail).not.toMatch(/Refresh/);
    expect(endWords('blank').detail).toBe('This browser does not let extensions record a tab.');
    expect(endWords('empty').detail).toMatch(/empty/);
    // Only a video too large asks for a shorter one.
    for (const reason of all) expect(endWords(reason).detail.includes('shorter'), reason).toBe(reason === 'too-large');
  });
});
