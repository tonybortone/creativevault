// Full size capture of a part taller than the window (glass-folders-and-capture 2):
// the clip in page coordinates, the scale Chrome is asked for, and the
// debugger that is lent for one capture and always let go.

import { NO_INSETS, captureScale, pageClip } from '../../src/shared/crop';
import { attachForCapture, captureFull, captureWithDebugger, detachAfterCapture, forgetDebugger, fullCaptureCounts, type DebuggerApi } from '../../src/background/screenshot';

const view = { width: 1440, height: 813 };

describe('pageClip', () => {
  it('is the part in page coordinates: where it is in the window plus the scroll, whole down the page', () => {
    // The notion.com hero: 108 px from the top of the window, taller than the window.
    expect(pageClip({ x: 0, y: 108, width: 1440, height: 1149.4 }, NO_INSETS, { x: 0, y: 0 }, view, 12000)).toEqual({ x: 0, y: 108, width: 1440, height: 1149.4 });
    // The same part with the page scrolled 500 px: its place on the page does not change.
    expect(pageClip({ x: 0, y: -392, width: 1440, height: 1149.4 }, NO_INSETS, { x: 0, y: 500 }, view, 12000)).toEqual({ x: 0, y: 108, width: 1440, height: 1149.4 });
  });

  it('keeps the shadow, the same on opposite sides, and cuts across at the page edges', () => {
    const pad = { top: 12, right: 12, bottom: 12, left: 12 };
    expect(pageClip({ x: 120, y: 40, width: 600, height: 2000 }, pad, { x: 0, y: 300 }, view, 12000)).toEqual({ x: 108, y: 328, width: 624, height: 2024 });
    // Wider than the page: across it stops at the page's edges, as a part that fits does.
    expect(pageClip({ x: -20, y: 0, width: 1500, height: 2000 }, NO_INSETS, { x: 0, y: 0 }, view, 12000)).toEqual({ x: 0, y: 0, width: 1440, height: 2000 });
    // Scrolled across: the page coordinate adds scrollX.
    expect(pageClip({ x: 100, y: 0, width: 400, height: 2000 }, NO_INSETS, { x: 250, y: 0 }, view, 12000)).toMatchObject({ x: 350, width: 400 });
  });

  it('never starts above the document, and stops at the longest capture', () => {
    const pad = { top: 20, right: 20, bottom: 20, left: 20 };
    expect(pageClip({ x: 100, y: 10, width: 400, height: 2000 }, pad, { x: 0, y: 0 }, view, 12000)).toEqual({ x: 80, y: 0, width: 440, height: 2030 });
    expect(pageClip({ x: 0, y: 0, width: 1440, height: 30000 }, NO_INSETS, { x: 0, y: 0 }, view, 12000).height).toBe(12000);
  });
});

describe('captureScale', () => {
  it('is 1, so Chrome draws at the device pixel ratio, unless a side would pass the canvas limit', () => {
    expect(captureScale({ x: 0, y: 0, width: 1440, height: 1149 }, 2, 16000)).toBe(1);
    expect(captureScale({ x: 0, y: 0, width: 1440, height: 12000 }, 2, 16000)).toBeCloseTo(16000 / 24000, 6);
    expect(captureScale({ x: 0, y: 0, width: 9000, height: 2000 }, 2, 16000)).toBeCloseTo(16000 / 18000, 6);
    // No ratio from the page: counted as 1.
    expect(captureScale({ x: 0, y: 0, width: 1000, height: 1000 }, 0, 16000)).toBe(1);
  });
});

/** A chrome.debugger that records its calls; attach throws `refuse` when set, the capture throws `fail`. */
function fakeDebugger(refuse?: string, fail?: string) {
  const calls: { method: string; tabId?: number; params?: unknown }[] = [];
  const api = {
    attach: async (target: chrome.debugger.Debuggee, version: string) => {
      calls.push({ method: `attach ${version}`, tabId: target.tabId });
      if (refuse) throw new Error(refuse);
    },
    detach: async (target: chrome.debugger.Debuggee) => {
      calls.push({ method: 'detach', tabId: target.tabId });
    },
    sendCommand: async (target: chrome.debugger.Debuggee, method: string, params?: object) => {
      calls.push({ method, tabId: target.tabId, params });
      if (method === 'Page.captureScreenshot' && fail) throw new Error(fail);
      return method === 'Page.captureScreenshot' ? { data: 'iVBORw0KGgo=' } : {};
    },
  } as unknown as DebuggerApi;
  return { api, calls };
}

describe('the debugger, lent for one capture', () => {
  it('attaches, captures beyond the window from the surface with the clip and scale, and lets go', async () => {
    const { api, calls } = fakeDebugger();
    expect(await attachForCapture(7, api)).toEqual({ ok: true });
    const clip = { x: 0, y: 108, width: 1440, height: 12000 };
    expect(await captureFull(7, clip, 2, api)).toBe('iVBORw0KGgo=');
    await detachAfterCapture(7, api);
    expect(calls).toEqual([
      { method: 'attach 1.3', tabId: 7 },
      {
        method: 'Page.captureScreenshot',
        tabId: 7,
        params: { format: 'png', captureBeyondViewport: true, fromSurface: true, clip: { x: 0, y: 108, width: 1440, height: 12000, scale: 16000 / 24000 } },
      },
      { method: 'detach', tabId: 7 },
    ]);
  });

  it('refused (DevTools or another debugger on the tab): says so, so the page stitches, and never detaches what it did not attach', async () => {
    const before = fullCaptureCounts.refused;
    const { api, calls } = fakeDebugger('Another debugger is already attached to the tab with id: 8.');
    expect(await attachForCapture(8, api)).toEqual({ ok: false, error: 'Another debugger is already attached to the tab with id: 8.' });
    expect(fullCaptureCounts.refused).toBe(before + 1);
    await detachAfterCapture(8, api);
    await expect(captureFull(8, { x: 0, y: 0, width: 10, height: 10 }, 1, api)).rejects.toThrow('lost its debugger');
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3']);
  });

  it('lets go once only, and not at all after Chrome let the tab go itself', async () => {
    const { api, calls } = fakeDebugger();
    await attachForCapture(9, api);
    await detachAfterCapture(9, api);
    await detachAfterCapture(9, api);
    expect(calls.filter((c) => c.method === 'detach')).toHaveLength(1);
    await attachForCapture(10, api);
    // The bar's Cancel: Chrome detached already, so the capture fails and the page stitches.
    forgetDebugger(10);
    await expect(captureFull(10, { x: 0, y: 0, width: 10, height: 10 }, 1, api)).rejects.toThrow('lost its debugger');
    await detachAfterCapture(10, api);
    expect(calls.filter((c) => c.method === 'detach' && c.tabId === 10)).toHaveLength(0);
  });

  it('one capture at a time on a tab: a second one is refused and stitches', async () => {
    const { api } = fakeDebugger();
    expect(await attachForCapture(12, api)).toEqual({ ok: true });
    expect(await attachForCapture(12, api)).toMatchObject({ ok: false });
    await detachAfterCapture(12, api);
  });

  it('lets the tab go by itself when a capture never says it is done', async () => {
    vi.useFakeTimers();
    try {
      const { api, calls } = fakeDebugger();
      await attachForCapture(11, api);
      await vi.advanceTimersByTimeAsync(30000);
      expect(calls.filter((c) => c.method === 'detach' && c.tabId === 11)).toHaveLength(1);
    } finally {
      vi.useRealTimers();
    }
  });
});

describe('captureWithDebugger', () => {
  const clip = { x: 0, y: 108, width: 1440, height: 1149 };
  const viewport = { width: 1440, height: 813 };

  it('holds the window at the size the person saw, captures, then puts the size back and lets go', async () => {
    const { api, calls } = fakeDebugger();
    expect(await captureWithDebugger(20, clip, 2, viewport, api)).toBe('iVBORw0KGgo=');
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3', 'Emulation.setDeviceMetricsOverride', 'Page.captureScreenshot', 'Emulation.clearDeviceMetricsOverride', 'detach']);
    // Chrome's debugging bar makes the window shorter; the page is laid out at 813 px as it was seen, at the device's own ratio.
    expect(calls[1]!.params).toEqual({ width: 1440, height: 813, deviceScaleFactor: 0, mobile: false });
  });

  it('a capture that fails still puts the size back and lets go, then says so, so the page stitches', async () => {
    const { api, calls } = fakeDebugger(undefined, 'Unable to capture screenshot');
    await expect(captureWithDebugger(21, clip, 2, viewport, api)).rejects.toThrow('Unable to capture screenshot');
    expect(calls.map((c) => c.method).slice(-2)).toEqual(['Emulation.clearDeviceMetricsOverride', 'detach']);
  });

  it('refused: nothing is sent to the tab and nothing is let go', async () => {
    const { api, calls } = fakeDebugger('Cannot attach to this target.');
    await expect(captureWithDebugger(22, clip, 2, viewport, api)).rejects.toThrow('Cannot attach to this target.');
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3']);
  });
});
