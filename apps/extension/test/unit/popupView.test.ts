// The mini popup (extension-popup-area-recording 1): every state is one status
// line, then Start capturing or one line with at most one action.

import { popupView } from '../../src/popup/view';
import type { PopupState } from '../../src/shared/messages';

const ready = (over: Partial<PopupState> = {}): PopupState => ({
  tabId: 1,
  url: 'https://www.w3schools.com/',
  domain: 'w3schools.com',
  favicon: null,
  capturable: true,
  reason: null,
  host: { ok: true, version: '1', freeSavesLeft: 12 } as PopupState['host'],
  firstRun: false,
  ...over,
});
const failing = (code: string, over: Partial<PopupState> = {}) => ready({ host: { ok: false, error: { code, message: '' } } as PopupState['host'], ...over });

describe('popupView', () => {
  it('ready: Start capturing with the shortcut, "Ready on" the site, the help and the app links', () => {
    expect(popupView(ready(), '⌃⇧C')).toEqual({
      status: { tone: 'ok', text: 'Ready on w3schools.com' },
      freeSaves: null,
      main: { kind: 'start', shortcut: '⌃⇧C' },
      help: true,
      app: true,
    });
    // No shortcut set: the button alone.
    expect(popupView(ready(), null).main).toEqual({ kind: 'start', shortcut: null });
  });

  it('says how many free saves are left only when few are', () => {
    expect(popupView(ready({ host: { ok: true, version: '1', freeSavesLeft: 6 } as PopupState['host'] }), null).freeSaves).toBeNull();
    expect(popupView(ready({ host: { ok: true, version: '1', freeSavesLeft: 5 } as PopupState['host'] }), null).freeSaves).toBe('5 free saves left');
    expect(popupView(ready({ host: { ok: true, version: '1', freeSavesLeft: 1 } as PopupState['host'] }), null).freeSaves).toBe('1 free save left');
    // Licensed: the app reports no count.
    expect(popupView(ready({ host: { ok: true, version: '1' } as PopupState['host'] }), null).freeSaves).toBeNull();
  });

  it('the 20 free saves used: the line and Open CreativeVault instead of the button', () => {
    const v = popupView(ready({ host: { ok: true, version: '1', freeSavesLeft: 0 } as PopupState['host'] }), '⌃⇧C');
    expect(v.status).toEqual({ tone: 'warn', text: 'Free saves used' });
    expect(v.main).toEqual({ kind: 'note', testid: 'host-warning', text: 'You’ve used your 20 free saves', action: { label: 'Open CreativeVault', does: 'open-library' } });
  });

  it.each([
    ['not_installed', 'App not found', 'Open the CreativeVault app once', null, false],
    ['not_allowed', 'App not connected', 'Chrome can’t reach CreativeVault', 'Open CreativeVault', true],
    ['other_copy', 'App not connected', 'This copy isn’t the one CreativeVault knows.', 'Open Chrome extensions', false],
    ['library_missing', 'Setup not finished', 'Finish setup in the CreativeVault app', 'Open CreativeVault', true],
    ['disconnected', 'App not answering', 'CreativeVault didn’t answer', 'Open CreativeVault', true],
  ])('%s: "%s", one line and at most one action', (code, status, text, action, app) => {
    const v = popupView(failing(code), '⌃⇧C');
    expect(v.status).toEqual({ tone: 'warn', text: status });
    expect(v.main).toMatchObject({ kind: 'note', testid: 'host-warning', text });
    expect(v.main.kind === 'note' && v.main.action?.label).toBe(action ?? undefined);
    expect(v.app).toBe(app);
  });

  it('a page Chrome keeps to itself: calm, no help, no button', () => {
    const v = popupView(ready({ url: 'https://chromewebstore.google.com/', capturable: false, reason: 'This page can’t be captured. Chrome doesn’t let extensions read its own pages, like Settings and the Web Store.' }), '⌃⇧C');
    expect(v.status).toEqual({ tone: 'info', text: 'This page can’t be captured' });
    expect(v.main).toEqual({ kind: 'note', testid: 'cannot-capture', text: 'Chrome doesn’t let extensions read its own pages, like Settings and the Web Store.', action: null });
    expect(v.help).toBe(false);
  });

  it('right after installing, on chrome://extensions: CreativeVault is ready, and how to start', () => {
    const v = popupView(ready({ url: 'chrome://extensions/', capturable: false, reason: 'This page can’t be captured. Chrome doesn’t let extensions read its own pages.' }), '⌃⇧C');
    expect(v.status.text).toBe('CreativeVault is ready');
    expect(v.main).toMatchObject({ text: 'Open any website and press ⌃⇧C.' });
    expect(popupView(ready({ url: 'chrome://extensions/', capturable: false, reason: 'x' }), null).main).toMatchObject({ text: 'Open any website and click this icon there.' });
  });

  it('keeps every line short enough for one line at 320 px', () => {
    const states = [ready(), failing('not_installed'), failing('other_copy'), failing('library_missing'), failing('disconnected'), ready({ host: { ok: true, version: '1', freeSavesLeft: 0 } as PopupState['host'] })];
    for (const s of states) {
      const v = popupView(s, '⌃⇧C');
      expect(v.status.text.length).toBeLessThanOrEqual(34);
      if (v.main.kind === 'note') expect(v.main.text.length).toBeLessThanOrEqual(48);
    }
  });
});
