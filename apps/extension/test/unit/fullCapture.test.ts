// Full size capture of a part taller than the window (glass-folders-and-capture 2):
// the clip in page coordinates, the scale Chrome is asked for, and the
// debugger that is lent for one capture and always let go.

import { NO_INSETS, captureScale, pageClip, scaleRect } from '../../src/shared/crop';
import {
  OTHER_CLIENT,
  attachForCapture,
  captureFull,
  captureWithDebugger,
  detachAfterCapture,
  forgetDebugger,
  fullCaptureCounts,
  otherClientOn,
  setRespectOtherClients,
  type DebuggerApi,
  type Schedule,
  type TabsApi,
  type Wait,
} from '../../src/background/screenshot';
import { TAB_LEFT } from '../../src/shared/messages';

// Nothing here waits on a real clock: every wait and timer is a manual clock below. A test that
// still hangs fails within a second instead of holding up the run.
vi.setConfig({ testTimeout: 1000, hookTimeout: 1000 });

/** A clock the test runs by hand: what is scheduled, and the waits asked for, each done at once. */
function manualClock() {
  const scheduled: { fn: () => void; ms: number; cancelled: boolean }[] = [];
  const waits: number[] = [];
  const schedule: Schedule = (fn, ms) => {
    const job = { fn, ms, cancelled: false };
    scheduled.push(job);
    return () => {
      job.cancelled = true;
    };
  };
  const wait: Wait = async (ms) => {
    waits.push(ms);
  };
  return { scheduled, waits, schedule, wait };
}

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

describe('scaleRect, for browser zoom', () => {
  it('turns CSS pixels into the device independent pixels the protocol takes', () => {
    const clip = { x: 0, y: 108, width: 1440, height: 1149 };
    expect(scaleRect(clip, 1)).toEqual(clip);
    expect(scaleRect(clip, 0.9)).toEqual({ x: 0, y: 108 * 0.9, width: 1440 * 0.9, height: 1149 * 0.9 });
    expect(scaleRect(clip, 1.1)).toEqual({ x: 0, y: 108 * 1.1, width: 1440 * 1.1, height: 1149 * 1.1 });
    expect(scaleRect(clip, 1.5)).toEqual({ x: 0, y: 162, width: 2160, height: 1723.5 });
    // No zoom from Chrome: as 100 %.
    expect(scaleRect(clip, 0)).toEqual(clip);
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
function fakeDebugger(opts: { refuse?: string; fail?: string; targets?: { tabId?: number; attached: boolean }[]; onCommand?: (method: string) => void } = {}) {
  const calls: { method: string; tabId?: number; params?: unknown }[] = [];
  const api = {
    attach: async (target: chrome.debugger.Debuggee, version: string) => {
      calls.push({ method: `attach ${version}`, tabId: target.tabId });
      if (opts.refuse) throw new Error(opts.refuse);
    },
    detach: async (target: chrome.debugger.Debuggee) => {
      calls.push({ method: 'detach', tabId: target.tabId });
    },
    sendCommand: async (target: chrome.debugger.Debuggee, method: string, params?: object) => {
      calls.push({ method, tabId: target.tabId, params });
      opts.onCommand?.(method);
      if (method === 'Page.captureScreenshot' && opts.fail) throw new Error(opts.fail);
      return method === 'Page.captureScreenshot' ? { data: 'iVBORw0KGgo=' } : {};
    },
    getTargets: async () => opts.targets ?? [],
  } as unknown as DebuggerApi;
  return { api, calls };
}

/** chrome.tabs for one tab: in front of window 1 unless moved, at a size in device independent pixels and a zoom. */
function fakeTabs(tab: { width: number; height: number; zoom?: number }) {
  const state = { active: true, windowId: 1 };
  const tabs: TabsApi = {
    get: async () => ({ ...state, width: tab.width, height: tab.height }),
    getZoom: async () => tab.zoom ?? 1,
  };
  return { tabs, state };
}

describe('the debugger, lent for one capture', () => {
  it('attaches, captures beyond the window from the surface with the clip and scale, and lets go', async () => {
    const { api, calls } = fakeDebugger();
    expect(await attachForCapture(7, api, manualClock().schedule)).toEqual({ ok: true });
    const clip = { x: 0, y: 108, width: 1440, height: 12000 };
    expect(await captureFull(7, clip, 2, 1, api)).toBe('iVBORw0KGgo=');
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

  it('refused by Chrome: says so, so the page stitches, and never detaches what it did not attach', async () => {
    const before = fullCaptureCounts.refused;
    const { api, calls } = fakeDebugger({ refuse: 'Cannot attach to this target.' });
    expect(await attachForCapture(8, api, manualClock().schedule)).toEqual({ ok: false, error: 'Cannot attach to this target.' });
    expect(fullCaptureCounts.refused).toBe(before + 1);
    await detachAfterCapture(8, api);
    await expect(captureFull(8, { x: 0, y: 0, width: 10, height: 10 }, 1, 1, api)).rejects.toThrow('lost its debugger');
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3']);
  });

  it('lets go once only, and not at all after Chrome let the tab go itself', async () => {
    const { api, calls } = fakeDebugger();
    await attachForCapture(9, api, manualClock().schedule);
    await detachAfterCapture(9, api);
    await detachAfterCapture(9, api);
    expect(calls.filter((c) => c.method === 'detach')).toHaveLength(1);
    await attachForCapture(10, api, manualClock().schedule);
    // The bar's Cancel: Chrome detached already, so the capture fails and the page stitches.
    forgetDebugger(10);
    await expect(captureFull(10, { x: 0, y: 0, width: 10, height: 10 }, 1, 1, api)).rejects.toThrow('lost its debugger');
    await detachAfterCapture(10, api);
    expect(calls.filter((c) => c.method === 'detach' && c.tabId === 10)).toHaveLength(0);
  });

  it('one capture at a time on a tab: a second one is refused and stitches', async () => {
    const { api } = fakeDebugger();
    expect(await attachForCapture(12, api, manualClock().schedule)).toEqual({ ok: true });
    expect(await attachForCapture(12, api, manualClock().schedule)).toMatchObject({ ok: false });
    await detachAfterCapture(12, api);
  });

  it('lets the tab go by itself when a capture never says it is done', async () => {
    const clock = manualClock();
    const { api, calls } = fakeDebugger();
    await attachForCapture(11, api, clock.schedule);
    expect(clock.scheduled.map((j) => j.ms)).toEqual([30000]);
    // The 30 s are up.
    clock.scheduled[0]!.fn();
    await Promise.resolve();
    expect(calls.filter((c) => c.method === 'detach' && c.tabId === 11)).toHaveLength(1);
  });
});

describe('otherClientOn', () => {
  it('is true when DevTools or another client holds the tab', () => {
    expect(otherClientOn([{ tabId: 3, attached: true }], 3)).toBe(true);
    expect(otherClientOn([{ tabId: 3, attached: false }, { tabId: 4, attached: true }], 3)).toBe(false);
    expect(otherClientOn([{ attached: true }], 3)).toBe(false);
  });
});

describe('captureWithDebugger', () => {
  const clip = { x: 0, y: 108, width: 1440, height: 1149 };

  it('holds the window at the size the person saw, captures, then puts the size back and lets go', async () => {
    const { api, calls } = fakeDebugger();
    const { tabs } = fakeTabs({ width: 1440, height: 813 });
    const clock = manualClock();
    expect(await captureWithDebugger(20, 1, clip, 2, { api, tabs, wait: clock.wait, schedule: clock.schedule })).toBe('iVBORw0KGgo=');
    // A moment for the page to lay out at the held size, and the 30 s backstop, cancelled once let go.
    expect(clock.waits).toEqual([250]);
    expect(clock.scheduled.map((j) => [j.ms, j.cancelled])).toEqual([[30000, true]]);
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3', 'Emulation.setDeviceMetricsOverride', 'Page.captureScreenshot', 'Emulation.clearDeviceMetricsOverride', 'detach']);
    // The tab's own size before the debugging bar, at the device's own ratio.
    expect(calls[1]!.params).toEqual({ width: 1440, height: 813, deviceScaleFactor: 0, mobile: false });
  });

  // The window is 1280 by 720 device independent pixels at every zoom; the page sees fewer or more CSS pixels.
  for (const zoom of [0.9, 1.1, 1.5]) {
    it(`at ${Math.round(zoom * 100)} % zoom, holds the tab's real size and sends the clip in device independent pixels`, async () => {
      const { api, calls } = fakeDebugger();
      const { tabs } = fakeTabs({ width: 1280, height: 720, zoom });
      const css = { x: 0, y: 60, width: Math.round(1280 / zoom), height: 2000 };
      // The page's pixel ratio has the zoom in it: 2x screen times the zoom.
      await captureWithDebugger(30 + zoom * 10, 1, css, 2 * zoom, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule });
      expect(calls[1]!.params).toEqual({ width: 1280, height: 720, deviceScaleFactor: 0, mobile: false });
      const sent = (calls[2]!.params as { clip: { x: number; y: number; width: number; height: number; scale: number } }).clip;
      expect(sent.x).toBe(0);
      expect(sent.y).toBeCloseTo(60 * zoom, 6);
      expect(sent.width).toBeCloseTo(css.width * zoom, 6);
      expect(sent.height).toBeCloseTo(2000 * zoom, 6);
      // Output: device independent pixels times scale times the 2x screen, so CSS pixels times the page ratio, under the limit.
      expect(sent.scale).toBeCloseTo(captureScale(css, 2 * zoom, 16000), 6);
      expect(sent.height * sent.scale * 2).toBeLessThanOrEqual(16000.0001);
    });
  }

  it('stitches without attaching or touching the shared device size when DevTools or another client is on the tab', async () => {
    const before = fullCaptureCounts.refused;
    const { api, calls } = fakeDebugger({ targets: [{ tabId: 40, attached: true }] });
    const { tabs } = fakeTabs({ width: 1440, height: 813 });
    await expect(captureWithDebugger(40, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow(OTHER_CLIENT);
    expect(calls).toEqual([]);
    expect(fullCaptureCounts.refused).toBe(before + 1);
    // The end to end tests turn this off: Playwright is a client on every page it drives.
    setRespectOtherClients(false);
    try {
      expect(await captureWithDebugger(40, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).toBe('iVBORw0KGgo=');
    } finally {
      setRespectOtherClients(true);
    }
  });

  it('never attaches to a tab the person has left', async () => {
    const { api, calls } = fakeDebugger();
    const { tabs, state } = fakeTabs({ width: 1440, height: 813 });
    state.active = false;
    await expect(captureWithDebugger(41, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow(TAB_LEFT);
    state.active = true;
    state.windowId = 2;
    await expect(captureWithDebugger(41, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow(TAB_LEFT);
    expect(calls).toEqual([]);
  });

  it('a tab left while the page lays out is not captured, and its size and debugger are given back', async () => {
    const state = { active: true, windowId: 1 };
    const tabs: TabsApi = { get: async () => ({ ...state, width: 1440, height: 813 }), getZoom: async () => 1 };
    const { api, calls } = fakeDebugger({ onCommand: (m) => m === 'Emulation.setDeviceMetricsOverride' && (state.active = false) });
    await expect(captureWithDebugger(42, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow(TAB_LEFT);
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3', 'Emulation.setDeviceMetricsOverride', 'Emulation.clearDeviceMetricsOverride', 'detach']);
  });

  it('a capture that fails still puts the size back and lets go, then says so, so the page stitches', async () => {
    const { api, calls } = fakeDebugger({ fail: 'Unable to capture screenshot' });
    const { tabs } = fakeTabs({ width: 1440, height: 813 });
    await expect(captureWithDebugger(43, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow('Unable to capture screenshot');
    expect(calls.map((c) => c.method).slice(-2)).toEqual(['Emulation.clearDeviceMetricsOverride', 'detach']);
  });

  it('refused: nothing is sent to the tab and nothing is let go', async () => {
    const { api, calls } = fakeDebugger({ refuse: 'Cannot attach to this target.' });
    const { tabs } = fakeTabs({ width: 1440, height: 813 });
    await expect(captureWithDebugger(44, 1, clip, 2, { api, tabs, wait: manualClock().wait, schedule: manualClock().schedule })).rejects.toThrow('Cannot attach to this target.');
    expect(calls.map((c) => c.method)).toEqual(['attach 1.3']);
  });
});
