// Motion's recording (extension-popup-area-recording 4), with real video: the
// offscreen recorder, MediaRecorder and the saved file. Chrome lends a tab's
// picture only after the toolbar button was used on it, which Playwright
// cannot do, so the recorder gets a stand in for the tab: a 1280 × 800 window
// at 2x drawn frame by frame, which the test scrolls. Everything after the
// tab's frames is the extension's own code.

import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import type { BrowserContext, Page, Worker } from '@playwright/test';
import { test, expect, readLibrary } from './fixtures';

type Rect = { x: number; y: number; width: number; height: number };
type Got = { type: string; crop?: Rect; cover?: Rect[]; size?: { width: number; height: number }; mark?: { box: Rect; line: number; radius: number; clip: Rect } | null; at: number };

const hasFfmpeg = (() => {
  try {
    execFileSync('ffprobe', ['-version'], { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
})();

/**
 * The offscreen page in a window of its own, whose tab picture is a stand in:
 * a 1280 × 800 window at 2x (2560 × 1600 frames, 30 a second). Green all
 * over, and a 400 × 300 area at (100, 120) in the page with three bands, red,
 * blue and yellow from the top; `pageY` of the stand in moves the page. The
 * messages the recorder gets are kept in `got`, with the time each came
 * (Date.now), and `startDelay` holds the start back, as a slow tab does.
 * `frames` is what the tab sends: every frame (a page that repaints), only
 * the first one (a still page), none at all (a browser that lends the
 * tab and sends no picture of it), or only black ones (a browser whose tab
 * surfaces cannot be read back).
 */
async function standInRecorder(context: BrowserContext, worker: Worker): Promise<Page> {
  await worker.evaluate(async () => {
    // No real tab picture, and the stand in page is the recorder.
    Object.assign(chrome.tabCapture, { getMediaStreamId: async () => 'stand-in' });
    Object.assign(chrome.offscreen, { hasDocument: async () => true, closeDocument: async () => undefined });
  });
  const opened = context.waitForEvent('page', (p) => p.url().includes('/offscreen/index.html'));
  await worker.evaluate(() => chrome.windows.create({ url: chrome.runtime.getURL('offscreen/index.html'), focused: false }));
  const recorder = await opened;
  await recorder.waitForLoadState();
  await recorder.evaluate(() => {
    const w = window as unknown as { pageY: number; t0: number; got: unknown[]; startDelay: number; label: number | null; frames: 'all' | 'one' | 'none' | 'black' };
    w.pageY = 0;
    w.startDelay = 0;
    w.frames = 'all';
    // A dark label at this row of the window, as ours is for a moment over the area while the page scrolls.
    w.label = null;
    w.got = [];
    chrome.runtime.onMessage.addListener((m: { target?: string }) => {
      if (m?.target === 'offscreen') w.got.push({ ...m, at: Date.now() });
      return false;
    });
    const Generator = (globalThis as unknown as { MediaStreamTrackGenerator: new (i: { kind: 'video' }) => MediaStreamTrack & { writable: WritableStream<VideoFrame> } }).MediaStreamTrackGenerator;
    navigator.mediaDevices.getUserMedia = async () => {
      await new Promise((r) => setTimeout(r, w.startDelay));
      const track = new Generator({ kind: 'video' });
      const writer = track.writable.getWriter();
      const canvas = new OffscreenCanvas(2560, 1600);
      const ctx = canvas.getContext('2d')!;
      const t0 = (w.t0 = performance.now());
      let sent = 0;
      const timer = setInterval(() => {
        if (w.frames === 'none' || (w.frames === 'one' && sent)) return;
        sent++;
        ctx.fillStyle = w.frames === 'black' ? '#000000' : '#00c000';
        ctx.fillRect(0, 0, 2560, 1600);
        if (w.frames === 'black') {
          writer.write(new VideoFrame(canvas, { timestamp: Math.round((performance.now() - t0) * 1000) })).catch(() => clearInterval(timer));
          return;
        }
        const top = (120 - w.pageY) * 2;
        ['#ff0000', '#0000ff', '#ffff00'].forEach((colour, i) => {
          ctx.fillStyle = colour;
          ctx.fillRect(200, top + i * 200, 800, 200);
        });
        if (w.label !== null) {
          ctx.fillStyle = '#101010';
          ctx.fillRect(160, w.label * 2, 600, 56);
        }
        // Video time follows these timestamps.
        writer.write(new VideoFrame(canvas, { timestamp: Math.round((performance.now() - t0) * 1000) })).catch(() => clearInterval(timer));
      }, 33);
      return new MediaStream([track]);
    };
  });
  return recorder;
}

const got = (recorder: Page) => recorder.evaluate(() => (window as unknown as { got: Got[] }).got);

/** Frames and length of a video file, as a player reads them. */
function videoFrames(file: string): { frames: number; seconds: number } {
  const [frames, seconds] = execFileSync('ffprobe', ['-v', 'error', '-count_frames', '-select_streams', 'v:0', '-show_entries', 'stream=nb_read_frames:format=duration', '-of', 'default=nw=1:nk=1', file], { encoding: 'utf8' }).trim().split('\n').map(Number);
  return { frames: frames!, seconds: seconds! };
}

/** Width and height of a video file. */
function videoSize(file: string): { width: number; height: number } {
  const [width, height] = execFileSync('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height', '-of', 'csv=p=0', file], { encoding: 'utf8' }).trim().split(',').map(Number);
  return { width: width!, height: height! };
}

/** RGB at points (fractions of the width and height) of the frame shown at `seconds`. */
function frameAt(file: string, seconds: number, size: { width: number; height: number }, points: [number, number][]): number[][] {
  const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-ss', String(seconds), '-frames:v', '1', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 64 * 1024 * 1024 });
  return points.map(([fx, fy]) => {
    const i = (Math.min(size.height - 1, Math.round(fy * size.height)) * size.width + Math.min(size.width - 1, Math.round(fx * size.width))) * 3;
    return [raw[i]!, raw[i + 1]!, raw[i + 2]!];
  });
}

/** Draws an area in Motion with the mouse, in window coordinates. */
async function drawArea(page: Page, r: Rect) {
  await page.mouse.move(r.x, r.y);
  await page.mouse.down();
  await page.mouse.move(r.x + r.width, r.y + r.height, { steps: 10 });
  await page.mouse.up();
  await expect(page.getByTestId('cv-area-label')).toContainText(`Motion · ${r.width} × ${r.height}`);
}

const near = (want: number[]) => (px: number[]) => px.every((v, i) => Math.abs(v - want[i]!) < 70);
const isRed = near([255, 0, 0]);
const isBlue = near([0, 0, 255]);
const isYellow = near([255, 255, 0]);

test.describe('recording', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  test('the video is always exactly the area, however the page scrolls', async ({ context, worker, runDir }) => {
    const recorder = await standInRecorder(context, worker);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const at = (y: number): Rect => ({ x: 100, y, width: 400, height: 300 });
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: at(120), view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started, started.error).toMatchObject({ ok: true });
    // The page scrolls, and the crop follows a moment later, as the
    // background sends it: in Chrome the crop trails the page by the time a
    // message takes, so a few frames of the page at its new place are cut
    // with the crop from before. None of that may stay in the video.
    const scrollTo = async (pageY: number) => {
      await recorder.evaluate((y) => ((window as unknown as { pageY: number }).pageY = y), pageY);
      await recorder.waitForTimeout(80);
      await send({ target: 'offscreen', type: 'rec:crop', crop: at(120 - pageY) });
      // When this phase starts, in the video's time.
      return recorder.evaluate(() => (performance.now() - (window as unknown as { t0: number }).t0) / 1000);
    };
    const phases = [
      0, // all in the window
      220, // 100 px of it above the window
      1000, // all of it above
      -580, // 200 px of it below the window
      -700, // all of it below
    ];
    const starts: number[] = [];
    for (const [i, pageY] of phases.entries()) {
      starts.push(i ? await scrollTo(pageY) : 0);
      await recorder.waitForTimeout(1200);
    }
    const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; error?: string };
    expect(stopped, stopped.error).toMatchObject({ ok: true });
    const file = join(runDir, `video.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
    writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));

    const size = videoSize(file);
    expect(size).toEqual({ width: 800, height: 600 });
    // Near every edge and in each band, in the middle of each phase: red, blue
    // and yellow from the top, never the green around the area, never stretched.
    const points: [number, number][] = [];
    for (const x of [0.03, 0.5, 0.97]) for (const y of [0.03, 0.17, 0.5, 0.83, 0.97]) points.push([x, y]);
    const want = (y: number) => (y < 0.33 ? isRed : y < 0.67 ? isBlue : isYellow);
    for (const [i, pageY] of phases.entries()) {
      const px = frameAt(file, starts[i]! + 0.6, size, points);
      const wrong = points.map(([x, y], j) => (want(y)(px[j]!) ? null : `${x},${y} is ${px[j]}`)).filter(Boolean);
      expect(wrong, `scrolled to ${pageY}`).toEqual([]);
    }
  });

  test('while the page scrolls the video holds its last right picture: never our label, the page around, or the area cut late', async ({ context, worker, runDir }) => {
    const recorder = await standInRecorder(context, worker);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const at = (y: number): Rect => ({ x: 100, y, width: 400, height: 300 });
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: at(120), view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started, started.error).toMatchObject({ ok: true });
    let pageY = 0;
    const set = (values: { pageY?: number; label?: number | null }) => recorder.evaluate((v) => Object.assign(window, v), values);
    const wait = (ms: number) => recorder.waitForTimeout(ms);
    // The page moves at once; our label, still where it was, is over the
    // area for a moment, and the crop comes a few frames late.
    const move = async (by: number) => {
      pageY += by;
      await set({ pageY, label: 200 - pageY });
    };
    const crop = () => send({ target: 'offscreen', type: 'rec:crop', crop: at(120 - pageY) });
    await send({ target: 'offscreen', type: 'rec:hold' });
    await wait(1200);
    // A wheel turn: the page says so just before it moves.
    await send({ target: 'offscreen', type: 'rec:hold' });
    await move(60);
    await wait(100);
    await crop();
    await wait(60);
    await set({ label: null });
    await wait(1200);
    // A scrollbar dragged: only the scroll, and so the crop, says so, after the page moved.
    await move(60);
    await wait(70);
    await crop();
    await wait(60);
    await set({ label: null });
    await wait(1200);
    // Many small turns.
    for (let i = 0; i < 8; i++) {
      await send({ target: 'offscreen', type: 'rec:hold' });
      await move(-20);
      await wait(40);
      await crop();
    }
    await wait(60);
    await set({ label: null });
    await wait(1200);
    const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; error?: string };
    expect(stopped, stopped.error).toMatchObject({ ok: true });
    const file = join(runDir, `video.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
    writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));

    // Every frame, small: the bands where they belong, no label, no green.
    const W = 80;
    const H = 60;
    const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-vf', `scale=${W}:${H}:flags=area`, '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 256 * 1024 * 1024 });
    const frames = raw.length / (W * H * 3);
    // About 30 a second for about 4.5 seconds: none left out while held.
    expect(frames).toBeGreaterThan(100);
    const wrong: string[] = [];
    const want = (y: number) => (y < 0.33 ? isRed : y < 0.67 ? isBlue : isYellow);
    for (let k = 0; k < frames; k++) {
      const px = (fx: number, fy: number) => {
        const i = k * W * H * 3 + (Math.round(fy * (H - 1)) * W + Math.round(fx * (W - 1))) * 3;
        return [raw[i]!, raw[i + 1]!, raw[i + 2]!];
      };
      for (const fx of [0.05, 0.5, 0.95]) for (const fy of [0.05, 0.3, 0.37, 0.63, 0.7, 0.95]) if (!want(fy)(px(fx, fy))) wrong.push(`frame ${k} at ${fx},${fy}: ${px(fx, fy)}`);
    }
    expect(wrong.slice(0, 10), `${wrong.length} wrong points`).toEqual([]);
  });

  test('a wheel turn hides the red frame and holds the recorder before the page moves, a scroll key as it moves, and the frame comes back once it is still', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-big.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#tall').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const label = page.getByTestId('cv-area-label');
    const frame = page.getByTestId('cv-area');
    const hidden = async () => [await label.evaluate((el) => (el as HTMLElement).style.visibility), await frame.evaluate((el) => (el as HTMLElement).style.visibility)];
    const holds = async () => (await got(recorder)).filter((m) => m.type === 'rec:hold').length;
    const crops = async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').length;
    await expect(label).toContainText('Recording this area');
    // Nothing is held while nothing scrolls.
    await page.waitForTimeout(400);
    expect(await holds()).toBe(0);
    expect(await hidden()).toEqual(['', '']);
    // The page tells, while the wheel turn is still on its way to scrolling it.
    await page.evaluate(() => {
      const w = window as unknown as { seen: string[] };
      w.seen = [];
      const visibility = () => document.querySelector('[data-creativevault]')!.shadowRoot!.querySelector<HTMLElement>('[data-testid="cv-area-label"]')!.style.visibility;
      addEventListener('wheel', () => w.seen.push(`wheel ${scrollY} ${visibility()}`));
      addEventListener('scroll', () => w.seen.push(`scroll ${visibility()}`), { once: true });
    });
    await page.mouse.move(640, 400);
    await page.mouse.wheel(0, 100);
    await expect.poll(holds).toBe(1);
    // Hidden at the wheel turn, before the page moved.
    expect((await page.evaluate(() => (window as unknown as { seen: string[] }).seen))[0]).toBe('wheel 0 hidden');
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(0);
    // Shown again once the page is still.
    await expect.poll(hidden).toEqual(['', '']);
    // A scroll key: Chrome may scroll the window or a list the person clicked
    // into, which the page cannot tell before it happens, so the frame hides
    // as the window moves, and the crop it sends holds the recorder.
    const y = await page.evaluate(() => scrollY);
    const before = await crops();
    await page.evaluate(() => {
      const w = window as unknown as { seen: string[] };
      w.seen = [];
      const visibility = () => document.querySelector('[data-creativevault]')!.shadowRoot!.querySelector<HTMLElement>('[data-testid="cv-area-label"]')!.style.visibility;
      addEventListener('scroll', () => w.seen.push(`scroll ${visibility()}`), { once: true });
    });
    await page.keyboard.press('a');
    await page.keyboard.press('ArrowDown');
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(y);
    await expect.poll(crops).toBeGreaterThan(before);
    expect(await page.evaluate(() => (window as unknown as { seen: string[] }).seen)).toEqual(['scroll hidden']);
    await expect.poll(hidden).toEqual(['', '']);
    expect(await holds()).toBe(1);
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('scrolling a list inside the area, typing in it, or a part of it moving by itself, holds nothing and keeps the frame in sight', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-inner.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#area').hover({ position: { x: 595, y: 410 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 600 × 420');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(400);
    const told = async () => (await got(recorder)).filter((m) => m.type === 'rec:hold' || m.type === 'rec:crop').map((m) => m.type);
    const before = await told();
    // Whenever the frame or its label is hidden, the page notes it.
    await page.evaluate(() => {
      const root = document.querySelector('[data-creativevault]')!.shadowRoot!;
      const w = window as unknown as { hid: string[] };
      w.hid = [];
      const ids = ['cv-area', 'cv-area-label'];
      const watch = new MutationObserver(() => {
        for (const id of ids) if (root.querySelector<HTMLElement>(`[data-testid="${id}"]`)!.style.visibility === 'hidden') w.hid.push(id);
      });
      for (const id of ids) watch.observe(root.querySelector(`[data-testid="${id}"]`)!, { attributes: true, attributeFilter: ['style'] });
    });
    const scrollTop = (host: string | null, id: string) => page.evaluate(([host, id]) => (host ? document.getElementById(host)!.shadowRoot!.getElementById(id!)! : document.getElementById(id!)!).scrollTop, [host, id] as const);
    // A click on a row of the list, then the keys: Chrome scrolls the list, not the window.
    await page.mouse.click(200, 200);
    for (const key of ['ArrowDown', 'ArrowDown', 'ArrowDown', 'PageDown']) {
      await page.keyboard.press(key);
      await page.waitForTimeout(80);
    }
    await expect.poll(() => scrollTop(null, 'list')).toBeGreaterThan(100);
    // Typing, spaces too, in a field inside a shadow root.
    await page.mouse.click(500, 150);
    await page.keyboard.type('a b c');
    expect(await page.evaluate(() => document.getElementById('field-host')!.shadowRoot!.querySelector('input')!.value)).toBe('a b c');
    // The wheel over a list inside a shadow root.
    await page.mouse.move(500, 280);
    for (let i = 0; i < 3; i++) {
      await page.mouse.wheel(0, 100);
      await page.waitForTimeout(80);
    }
    await expect.poll(() => scrollTop('list-host', 'inner')).toBeGreaterThan(100);
    // A strip in the area slides sideways by itself, as a carousel does.
    for (let i = 0; i < 5; i++) {
      await page.evaluate(() => (document.getElementById('strip')!.scrollLeft += 60));
      await page.waitForTimeout(60);
    }
    await page.waitForTimeout(400);
    expect(await page.evaluate(() => scrollY)).toBe(0);
    expect(await page.evaluate(() => (window as unknown as { hid: string[] }).hid)).toEqual([]);
    expect(await told()).toEqual(before);
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('a part taller than the window, scrolled back a little, never has the bar over what is recorded', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-big.html`);
    await page.bringToFront();
    // The part starts 300 px down the page, so the window can scroll back above where it records.
    await page.evaluate(() => (document.getElementById('tall')!.style.marginTop = '300px'));
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#tall').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 800 × 2000');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    // Record scrolled the page by the least that fills the window with the part.
    const start = await page.evaluate(() => scrollY);
    expect(start).toBeGreaterThan(0);
    expect(start).toBeLessThan(300);
    const first = (await got(recorder)).find((m) => m.type === 'rec:start')!.crop!;
    const intersect = (a: Rect, b: Rect): Rect | null => {
      const x = Math.max(a.x, b.x);
      const y = Math.max(a.y, b.y);
      const width = Math.min(a.x + a.width, b.x + b.width) - x;
      const height = Math.min(a.y + a.height, b.y + b.height) - y;
      return width > 0 && height > 0 ? { x, y, width, height } : null;
    };
    const inside = (a: Rect, b: Rect) => a.x >= b.x && a.y >= b.y && a.x + a.width <= b.x + b.width && a.y + a.height <= b.y + b.height;
    for (const back of [10, 40, 70]) {
      await page.evaluate((y) => window.scrollTo({ top: y, behavior: 'instant' }), start - back);
      await page.waitForTimeout(600);
      const last = (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)!;
      expect(last.crop!.y).toBe(first.y + back);
      // The bar, with its shadow (32 px each side, 20 above, 44 below).
      const bar = (await motionBar.boundingBox())!;
      const shadow = { x: bar.x - 32, y: bar.y - 20, width: bar.width + 64, height: bar.height + 64 };
      for (const [name, box] of [['bar', shadow], ['label', (await page.getByTestId('cv-area-label').boundingBox())!]] as const) {
        const over = intersect(box, last.crop!);
        // Over the area only where the recorder is told to keep the last picture.
        if (over) expect((last.cover ?? []).some((c) => inside(over, c)), `${name} at ${JSON.stringify(box)} over ${JSON.stringify(last.crop)}, cover ${JSON.stringify(last.cover)}`).toBe(true);
      }
    }
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('what our bar or label covers of the area keeps its last right picture in the video', async ({ context, worker, runDir }) => {
    const recorder = await standInRecorder(context, worker);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const at = (y: number): Rect => ({ x: 100, y, width: 400, height: 300 });
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: at(120), view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started, started.error).toMatchObject({ ok: true });
    await recorder.waitForTimeout(1000);
    // A dark bar comes over the top band of the area and stays; the page says where, a moment later.
    await recorder.evaluate(() => ((window as unknown as { label: number }).label = 180));
    await recorder.waitForTimeout(60);
    await send({ target: 'offscreen', type: 'rec:crop', crop: at(120), cover: [{ x: 78, y: 178, width: 304, height: 32 }] });
    await recorder.waitForTimeout(1500);
    const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; error?: string };
    expect(stopped, stopped.error).toMatchObject({ ok: true });
    const file = join(runDir, `video.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
    writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));
    const W = 80;
    const H = 60;
    const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-vf', `scale=${W}:${H}:flags=area`, '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 256 * 1024 * 1024 });
    const frames = raw.length / (W * H * 3);
    expect(frames).toBeGreaterThan(60);
    const wrong: string[] = [];
    for (let k = 0; k < frames; k++) {
      // The area's columns 0 to 280 and rows 58 to 90 of 300 are under the bar: red, as they were.
      for (const fx of [0.02, 0.3, 0.6]) for (const fy of [0.2, 0.25, 0.3]) {
        const i = k * W * H * 3 + (Math.round(fy * (H - 1)) * W + Math.round(fx * (W - 1))) * 3;
        const px = [raw[i]!, raw[i + 1]!, raw[i + 2]!];
        if (!isRed(px)) wrong.push(`frame ${k} at ${fx},${fy}: ${px}`);
      }
    }
    expect(wrong.slice(0, 10), `${wrong.length} wrong points`).toEqual([]);
  });

  test('the recording look is on screen before the recorder starts', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    // When the frame turns red, and when that is on screen.
    await page.evaluate(() => {
      const box = document.querySelector('[data-creativevault]')!.shadowRoot!.querySelector('[data-testid="cv-area"]')!;
      const w = window as unknown as { red: number | null };
      w.red = null;
      new MutationObserver(() => {
        if (w.red === null && box.hasAttribute('data-recording')) requestAnimationFrame(() => requestAnimationFrame(() => (w.red = Date.now())));
      }).observe(box, { attributes: true });
    });
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const start = (await got(recorder)).find((m) => m.type === 'rec:start')!;
    const red = await page.evaluate(() => (window as unknown as { red: number | null }).red);
    expect(red).not.toBeNull();
    expect(red!).toBeLessThanOrEqual(start.at);
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('a recording keeps its very first frames', async ({ context, worker, runDir }) => {
    const recorder = await standInRecorder(context, worker);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: { x: 100, y: 120, width: 400, height: 300 }, view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started, started.error).toMatchObject({ ok: true });
    const t0 = await recorder.evaluate(() => (window as unknown as { t0: number }).t0);
    await recorder.waitForTimeout(1500);
    const t1 = await recorder.evaluate(() => performance.now());
    const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; error?: string };
    expect(stopped, stopped.error).toMatchObject({ ok: true });
    const file = join(runDir, `first.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
    writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));
    const count = execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-vf', 'scale=8:6', '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 64 * 1024 * 1024 }).length / (8 * 6 * 3);
    // The stand in sends a frame every 33 ms from t0.
    expect(count).toBeGreaterThanOrEqual(Math.floor((t1 - t0) / 33) - 3);
  });

  test('a window resized or zoomed under the recording holds only while it changes, then the crop follows it', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const label = page.getByTestId('cv-area-label');
    const hidden = () => label.evaluate((el) => (el as HTMLElement).style.visibility);
    const holds = async () => (await got(recorder)).filter((m) => m.type === 'rec:hold').length;
    await page.waitForTimeout(300);
    const before = await holds();
    // The window as a zoom or a resize leaves it, and as it stays.
    const cdp = await context.newCDPSession(page);
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1080, height: 700, deviceScaleFactor: 2, mobile: false });
    // The frame hides while it changes, and shows again once it is still, while it stays changed.
    await expect.poll(hidden).toBe('');
    await page.waitForTimeout(800);
    expect(await hidden()).toBe('');
    // Held for the change, not for as long as it lasts.
    expect(await holds()).toBeLessThanOrEqual(before + 2);
    const last = (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1) as Got & { view?: { width: number; height: number } };
    expect(last.view).toEqual({ width: 1080, height: 700 });
    await cdp.send('Emulation.clearDeviceMetricsOverride');
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('a still area, of which the tab sends one frame, makes a whole video at 30 frames a second', async ({ context, worker, runDir }) => {
    const recorder = await standInRecorder(context, worker);
    await recorder.evaluate(() => ((window as unknown as { frames: string }).frames = 'one'));
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    for (const ms of [3000, 600]) {
      const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: { x: 100, y: 120, width: 400, height: 300 }, view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
      expect(started, started.error).toMatchObject({ ok: true });
      await recorder.waitForTimeout(ms);
      const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; ms: number; error?: string };
      expect(stopped, stopped.error).toMatchObject({ ok: true });
      const file = join(runDir, `still-${ms}.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
      writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));
      const { frames, seconds } = videoFrames(file);
      // The whole length, at 30 a second, though the tab sent one frame.
      expect(Math.abs(seconds - stopped.ms / 1000), `${seconds} s long, recorded ${stopped.ms} ms`).toBeLessThan(0.25);
      expect(Math.abs(frames - (stopped.ms / 1000) * 30), `${frames} frames in ${stopped.ms} ms`).toBeLessThanOrEqual(4);
      // The red band, where the area's top is.
      expect(isRed(frameAt(file, seconds / 2, videoSize(file), [[0.5, 0.1]])[0]!)).toBe(true);
    }
  });

  test('a tab of which the browser sends no picture: the recorder says so within 2 seconds, never an empty video later', async ({ context, worker }) => {
    const recorder = await standInRecorder(context, worker);
    await recorder.evaluate(() => ((window as unknown as { frames: string }).frames = 'none'));
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const t = Date.now();
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: { x: 100, y: 120, width: 400, height: 300 }, view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started).toEqual({ ok: false, error: 'The browser sent no picture of the tab' });
    expect(Date.now() - t).toBeLessThan(3000);
  });

  test('a tab of which the browser sends only black frames: the recorder says so at the start, so the background can look at the tab another way', async ({ context, worker }) => {
    const recorder = await standInRecorder(context, worker);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const start = { target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: { x: 100, y: 120, width: 400, height: 300 }, view: { width: 1280, height: 800 }, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 };
    await recorder.evaluate(() => ((window as unknown as { frames: string }).frames = 'black'));
    const t = Date.now();
    expect(await send(start)).toMatchObject({ ok: true, dark: true });
    expect(Date.now() - t).toBeLessThan(2000);
    await send({ target: 'offscreen', type: 'rec:cancel' });
    // A tab that shows its page is never dark, and starts at once.
    await recorder.evaluate(() => ((window as unknown as { frames: string }).frames = 'all'));
    const u = Date.now();
    expect(await send(start)).toMatchObject({ ok: true, dark: false });
    expect(Date.now() - u).toBeLessThan(400);
    await send({ target: 'offscreen', type: 'rec:cancel' });
  });

  test('a part bigger than the window records what the window shows, and saves that', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    // The tab is slow to start, and the page scrolls meanwhile.
    await recorder.evaluate(() => ((window as unknown as { startDelay: number }).startDelay = 1000));
    await page.goto(`${server.origin}/record-big.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#tall').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 800 × 2000');
    await motionBar.locator('[data-item="record"]').click();
    // Only the window can be recorded: the part of the part it shows, all 800
    // columns, and its rows but for room at the top for the red label (42 px)
    // and at the bottom for the bar (88 px), so neither is in the video.
    const rows = await page.evaluate(() => window.innerHeight);
    expect(rows).toBeLessThan(2000);
    const cut = rows - 42 - 88;
    const frame = () => page.getByTestId('cv-area').evaluate((el) => ({ width: parseFloat((el as HTMLElement).style.width), height: parseFloat((el as HTMLElement).style.height) }));
    // The red frame is that rectangle, just outside it.
    await expect.poll(frame).toEqual({ width: 812, height: cut + 12 });
    const outside = async (y: number) => {
      const rect = { x: 240, y, width: 800, height: cut };
      for (const id of ['cv-area-label', 'cv-motion-bar']) {
        const box = (await page.getByTestId(id).boundingBox())!;
        const overlaps = box.x < rect.x + rect.width && box.x + box.width > rect.x && box.y < rect.y + rect.height && box.y + box.height > rect.y;
        expect(overlaps, `${id} at ${JSON.stringify(box)} is outside ${JSON.stringify(rect)}`).toBe(false);
      }
    };
    await outside(42);
    // The page scrolls before the recorder has started.
    await expect(motionBar.locator('[data-item="stop"]')).toHaveCount(0);
    await page.evaluate(() => window.scrollTo(0, 100));
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const start = (await got(recorder)).find((m) => m.type === 'rec:start')!;
    expect(start.crop).toEqual({ x: 240, y: 42, width: 800, height: cut });
    expect(start.size).toEqual({ width: 1600, height: cut * 2 });
    // The recorder hears where our red frame is drawn, which it finds in the tab's picture.
    expect(start.mark).toEqual({ box: { x: 234, y: 36, width: 812, height: cut + 12 }, line: 2, radius: 4, clip: { x: 0, y: 0, width: 1280, height: rows } });
    // The crop follows that scroll as soon as it records, with no other scroll.
    await expect.poll(async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.crop).toEqual({ x: 240, y: -58, width: 800, height: cut });
    expect(await frame()).toEqual({ width: 812, height: cut + 12 });
    // And the frame with it, where the page draws it.
    const drawn = await page.getByTestId('cv-area').boundingBox();
    expect((await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.mark?.box).toEqual({ x: drawn!.x, y: drawn!.y, width: drawn!.width, height: drawn!.height });
    await outside(-58);
    // Scrolling moves that rectangle, not the whole part.
    await page.evaluate(() => window.scrollTo(0, 300));
    await expect.poll(async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.crop).toEqual({ x: 240, y: -258, width: 800, height: cut });
    await outside(-258);
    await page.waitForTimeout(1000);
    await motionBar.locator('[data-item="stop"]').click();
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.type('Insp');
    await expect(picker.getByRole('option')).toHaveCount(1);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('motion');
    // The save describes the rectangle recorded.
    expect(item!.save.box).toMatchObject({ width: 800, height: cut });
    const video = item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!;
    expect(item!.save.motion?.video).toBe(video);
    expect(videoSize(join(item!.dir, video))).toEqual({ width: 1600, height: cut * 2 });
    expect(readFileSync(join(item!.dir, video)).length).toBeGreaterThan(0);
  });
});

test.describe('a recording while the page changes', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  /** Motion on record-area.html: the area drawn over the box, recording. */
  async function recordBox(page: Page, server: { origin: string }, startPicker: (p: Page) => Promise<void>) {
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    return motionBar;
  }

  test('pushState, replaceState and a #hash change keep the recording, and Stop and save keeps its video', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    const motionBar = await recordBox(page, server, startPicker);
    // A site opening a shot, a video or a section without loading a new page.
    await page.evaluate(() => history.pushState({}, '', '/record-area.html?shot=1'));
    await page.waitForTimeout(400);
    await page.evaluate(() => history.replaceState({}, '', '/record-area.html?shot=2'));
    await page.waitForTimeout(400);
    await page.evaluate(() => (location.hash = 'more'));
    await page.waitForTimeout(800);
    // Still recording, and the recorder heard nothing that ends it.
    await expect(page.getByTestId('cv-area-label')).toContainText('Recording this area');
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    expect((await got(recorder)).map((m) => m.type)).not.toContain('rec:cancel');
    await motionBar.locator('[data-item="stop"]').click();
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.type('Insp');
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('motion');
    const video = item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f));
    expect(video, item!.files.join(', ')).toBeTruthy();
    expect(item!.save.motion?.video).toBe(video);
    expect(readFileSync(join(item!.dir, video!)).length).toBeGreaterThan(0);
  });

  test('a reload mid recording keeps nothing, and the page says so at once', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    await recordBox(page, server, startPicker);
    await page.waitForTimeout(500);
    await page.reload();
    const notice = page.getByTestId('cv-notice');
    await expect(notice).toContainText('Recording stopped', { timeout: 5000 });
    await expect(notice).toContainText('The page reloaded, so nothing was kept.');
    const types = (await got(recorder)).map((m) => m.type);
    expect(types).toContain('rec:cancel');
    expect(types).not.toContain('rec:stop');
    expect(readLibrary(library)).toEqual([]);
  });

  test('when Chrome stops lending the tab, the bar ends at once and says so', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    const motionBar = await recordBox(page, server, startPicker);
    // The recorder tells the background the tab's picture ended.
    await recorder.evaluate(() => chrome.runtime.sendMessage({ target: 'background', type: 'rec:lost' }));
    const notice = page.getByTestId('cv-notice');
    await expect(notice).toContainText('The browser stopped the recording, so nothing was kept.');
    await expect(motionBar).toHaveCount(0);
    await expect(page.getByTestId('cv-area-label')).not.toBeVisible();
    expect(readLibrary(library)).toEqual([]);
  });
});

test.describe('a browser that sends no picture of the tab', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  test('the page asks to share this tab, records it itself, and saves a playable video of the area', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    await recorder.evaluate(() => ((window as unknown as { frames: string }).frames = 'none'));
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await expect(page.getByTestId('cv-area-label')).toContainText('Recording this area');
    await page.waitForTimeout(2500);
    await motionBar.locator('[data-item="stop"]').click();
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.type('Insp');
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    // The background's recorder was asked once, and let go of: the page recorded instead.
    expect((await got(recorder)).map((m) => m.type)).toEqual(['rec:start']);
    const [item] = readLibrary(library);
    const video = item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!;
    expect(video, item!.files.join(', ')).toBeTruthy();
    const file = join(item!.dir, video);
    expect(videoSize(file)).toEqual({ width: 800, height: 600 });
    const { frames, seconds } = videoFrames(file);
    expect(seconds).toBeGreaterThan(2);
    expect(Math.abs(frames - seconds * 30), `${frames} frames in ${seconds} s`).toBeLessThanOrEqual(4);
    // The area itself: red on the left, blue on the right.
    const [left, right] = frameAt(file, seconds / 2, { width: 800, height: 600 }, [[0.2, 0.1], [0.8, 0.9]]);
    expect(near([224, 0, 0])(left!), `left is ${left}`).toBe(true);
    expect(near([0, 0, 224])(right!), `right is ${right}`).toBe(true);
    // Never our frame's line or our label along its edges, where they would come in, nor the dark bar anywhere,
    // in any frame: the area is red #E00000 and blue, with a white square sliding across it, whose edges blend,
    // and which leaves a sliver of the red between itself and the white page as it reaches the area's left edge.
    // A line or label of ours runs along a third of an edge at least, in one of its outer 12 rows or columns.
    const ours: string[] = [];
    allFrames(file, { width: 800, height: 600 }).forEach((f, k) => {
      const red = (x: number, y: number) => {
        const i = (y * 800 + x) * 3;
        const [r, g, b] = [f[i]!, f[i + 1]!, f[i + 2]!];
        return r > 150 && ((g > 35 && g < 120 && b > 25 && b < 110) || (r < 205 && g < 30 && b < 30));
      };
      let line = 0;
      for (let d = 0; d < 12; d++) {
        const rows = [d, 599 - d].map((y) => Array.from({ length: 800 }, (_, x) => red(x, y)).filter(Boolean).length);
        const cols = [d, 799 - d].map((x) => Array.from({ length: 600 }, (_, y) => red(x, y)).filter(Boolean).length);
        line = Math.max(line, ...rows.map((n) => n / 800), ...cols.map((n) => n / 600));
      }
      let dark = 0;
      for (let i = 0; i < f.length; i += 3) if (Math.max(f[i]!, f[i + 1]!, f[i + 2]!) < 50) dark++;
      if (line > 1 / 3 || dark > 60) ours.push(`frame ${k}: red along ${Math.round(line * 100)} percent of an edge, ${dark} dark pixels`);
    });
    expect(ours.slice(0, 5), `${ours.length} frames show our UI`).toEqual([]);
  });
});

test.describe('recording with classic scrollbars', () => {
  test.use({ scrollbars: true });

  test('a part wider and taller than the window is cut where the scrollbars start', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-wide.html`);
    await page.bringToFront();
    const sizes = await page.evaluate(() => ({ inner: { width: innerWidth, height: innerHeight }, page: { width: document.documentElement.clientWidth, height: document.documentElement.clientHeight } }));
    // The page's scrollbars take room beside it.
    expect(sizes.page.width).toBeLessThan(sizes.inner.width);
    expect(sizes.page.height).toBeLessThan(sizes.inner.height);
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#wide').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 1400 × 2000');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const start = (await got(recorder)).find((m) => m.type === 'rec:start')! as Got & { view: { width: number; height: number } };
    // No scrollbar strip in the video; the frames are still the whole window.
    expect(start.crop).toEqual({ x: 0, y: 42, width: sizes.page.width, height: sizes.page.height - 42 - 88 });
    expect(start.view).toEqual(sizes.inner);
    // Cancel goes back to the whole part, still chosen.
    await motionBar.locator('[data-item="cancel"]').click();
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 1400 × 2000');
  });
});

/**
 * Where a browser puts the page inside the tab's picture: the picture's size
 * in pixels, and the page's place and scale in it (picture pixels for each
 * window CSS pixel, each way). A dark bar of the browser's may sit above it.
 */
type Placement = { picture: { width: number; height: number }; x: number; y: number; sx: number; sy: number; bar?: number; card?: boolean };

/**
 * A stand in for a browser that draws the page somewhere else in the tab's
 * picture than exactly over all of it, as Dia does (the page inset in a
 * rounded card, with bars of its own), or a sharing bar above the page. The
 * page is a 1280 × 800 window: green, with the area at (100, 120), 400 × 300,
 * in three bands, blue, yellow and cyan from the top, and a square of a
 * paler yellow sliding along the yellow band, 4 px each frame, so that a
 * video that stops moving shows; around it, where the page shows them, our
 * red frame (where the page's mark says), our red label above it and our
 * dark Motion bar at the bottom. Around the page in the picture, the
 * browser's grey, and its dark bar. `place` is the placement from the start;
 * `later`, when set, from `laterMs` into the recording. `border` draws a grey
 * line 1 px wide just inside the area's edges, as an element's border.
 */
async function browserPicture(recorder: Page, place: Placement, later?: { place: Placement; ms: number }, border = false) {
  await recorder.evaluate(
    ({ place, later, border }) => {
      const w = window as unknown as { t0: number; got: Array<{ type: string; crop?: Rect; mark?: { box: Rect; line: number } | null }> };
      const Generator = (globalThis as unknown as { MediaStreamTrackGenerator: new (i: { kind: 'video' }) => MediaStreamTrack & { writable: WritableStream<VideoFrame> } }).MediaStreamTrackGenerator;
      navigator.mediaDevices.getUserMedia = async () => {
        const track = new Generator({ kind: 'video' });
        const writer = track.writable.getWriter();
        const canvases = new Map<string, OffscreenCanvas>();
        const t0 = (w.t0 = performance.now());
        let tick = 0;
        const timer = setInterval(() => {
          tick++;
          const now = performance.now() - t0;
          const p = later && now >= later.ms ? later.place : place;
          const key = `${p.picture.width}x${p.picture.height}`;
          if (!canvases.has(key)) canvases.set(key, new OffscreenCanvas(p.picture.width, p.picture.height));
          const canvas = canvases.get(key)!;
          const ctx = canvas.getContext('2d')!;
          // Window CSS pixels to the picture.
          const box = (r: Rect): [number, number, number, number] => [p.x + r.x * p.sx, p.y + r.y * p.sy, r.width * p.sx, r.height * p.sy];
          ctx.setTransform(1, 0, 0, 1, 0, 0);
          ctx.fillStyle = '#808080';
          ctx.fillRect(0, 0, canvas.width, canvas.height);
          if (p.bar) {
            ctx.fillStyle = '#1a1a1a';
            ctx.fillRect(0, 0, canvas.width, p.bar);
          }
          ctx.save();
          ctx.beginPath();
          if (p.card) ctx.roundRect(...box({ x: 0, y: 0, width: 1280, height: 800 }), 10 * p.sx);
          else ctx.rect(...box({ x: 0, y: 0, width: 1280, height: 800 }));
          ctx.clip();
          ctx.fillStyle = '#00c000';
          ctx.fillRect(...box({ x: 0, y: 0, width: 1280, height: 800 }));
          ['#0000ff', '#ffff00', '#00ffff'].forEach((colour, i) => {
            ctx.fillStyle = colour;
            ctx.fillRect(...box({ x: 100, y: 120 + i * 100, width: 400, height: 100 }));
          });
          ctx.fillStyle = '#ffff30';
          ctx.fillRect(...box({ x: 110 + ((tick * 4) % 360), y: 250, width: 20, height: 40 }));
          if (border) {
            ctx.fillStyle = '#808080';
            for (const r of [{ x: 100, y: 120, width: 400, height: 1 }, { x: 100, y: 419, width: 400, height: 1 }, { x: 100, y: 120, width: 1, height: 300 }, { x: 499, y: 120, width: 1, height: 300 }]) ctx.fillRect(...box(r));
          }
          // Our UI, as the page draws it: the frame where the page last said, the label above it, the bar below.
          const said = w.got.filter((m) => m.type === 'rec:start' || m.type === 'rec:crop').at(-1);
          const crop = said?.crop ?? { x: 100, y: 120, width: 400, height: 300 };
          const mark = said?.mark ?? { box: { x: crop.x - 3, y: crop.y - 3, width: crop.width + 6, height: crop.height + 6 }, line: 2 };
          ctx.setTransform(p.sx, 0, 0, p.sy, p.x, p.y);
          ctx.strokeStyle = '#ff3b30';
          ctx.lineWidth = mark.line;
          ctx.beginPath();
          ctx.roundRect(mark.box.x + mark.line / 2, mark.box.y + mark.line / 2, mark.box.width - mark.line, mark.box.height - mark.line, 4);
          ctx.stroke();
          ctx.fillStyle = '#b90501';
          ctx.beginPath();
          ctx.roundRect(mark.box.x, mark.box.y - 32, 230, 24, 8);
          ctx.fill();
          ctx.fillStyle = '#1c1c1e';
          ctx.beginPath();
          ctx.roundRect(440, 800 - 24 - 48, 400, 48, 24);
          ctx.fill();
          ctx.restore();
          writer.write(new VideoFrame(canvas, { timestamp: Math.round((performance.now() - t0) * 1000) })).catch(() => clearInterval(timer));
        }, 33);
        return new MediaStream([track]);
      };
    },
    { place, later, border },
  );
}

/**
 * Where the stand in's sliding square is in each frame of the video (the
 * middle of its pixels along x, or -1), and the longest run of frames in
 * which it did not move: a video that stopped.
 */
function stillest(frames: Buffer[], size: { width: number; height: number }): { run: number; at: number; last: number } {
  const xs = frames.map((f) => {
    let sum = 0;
    let n = 0;
    for (let y = Math.round(size.height * 0.45); y < size.height * 0.6; y += 2)
      for (let x = 0; x < size.width; x++) {
        const i = (y * size.width + x) * 3;
        if (f[i]! > 200 && f[i + 1]! > 200 && f[i + 2]! > 28 && f[i + 2]! < 110) {
          sum += x;
          n++;
        }
      }
    return n > 20 ? sum / n : -1;
  });
  let run = 1;
  let at = 0;
  let still = 1;
  for (let k = 1; k < xs.length; k++) {
    still = Math.abs(xs[k]! - xs[k - 1]!) < 1 ? still + 1 : 1;
    if (still > run) [run, at] = [still, k - still + 1];
  }
  return { run, at, last: still };
}

/** Every frame of a video at full size, as RGB. */
function allFrames(file: string, size: { width: number; height: number }): Buffer[] {
  const raw = execFileSync('ffmpeg', ['-v', 'error', '-i', file, '-fps_mode', 'passthrough', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-'], { maxBuffer: 1024 * 1024 * 1024 });
  const one = size.width * size.height * 3;
  return Array.from({ length: raw.length / one }, (_, k) => raw.subarray(k * one, (k + 1) * one));
}

/**
 * The pixels of each frame of a video of the stand in's area (blue, yellow
 * and cyan bands from the top) that are anything else: our red frame or
 * label, a dark bar, the green page around the area, or the browser's grey.
 * Every pixel of the outermost 12 rows and columns, and every fourth one
 * inside; a few rows either side of a band's edge may be between two bands.
 */
function notTheArea(frames: Buffer[], size: { width: number; height: number }): string[] {
  const bands = [[0, 0, 255], [255, 255, 0], [0, 255, 255]];
  const wrong: string[] = [];
  frames.forEach((f, k) => {
    let bad = 0;
    let first = '';
    for (let y = 0; y < size.height; y++) {
      const band = Math.min(2, Math.floor((y / size.height) * 3));
      const between = Math.abs((y / size.height) * 3 - Math.round((y / size.height) * 3)) * (size.height / 3) < 4 && y > 4 && y < size.height - 4;
      const rim = y < 12 || y >= size.height - 12;
      for (let x = 0; x < size.width; x += rim || x < 12 || x >= size.width - 12 ? 1 : 4) {
        if (between) continue;
        const i = (y * size.width + x) * 3;
        const px = [f[i]!, f[i + 1]!, f[i + 2]!];
        if (px.every((v, c) => Math.abs(v - bands[band]![c]!) < 60)) continue;
        bad++;
        first ||= `${x},${y} is ${px}`;
      }
    }
    if (bad) wrong.push(`frame ${k}: ${bad} pixels, first ${first}`);
  });
  return wrong;
}

test.describe('a browser that draws the page elsewhere in the tab picture', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  const area = { x: 100, y: 120, width: 400, height: 300 };
  const view = { width: 1280, height: 800 };
  /** The frame as the page says it draws it: 6 px outside the area, a 2 px line. */
  const mark = (crop: Rect) => ({ box: { x: crop.x - 6, y: crop.y - 6, width: crop.width + 12, height: crop.height + 12 }, line: 2, radius: 4, clip: { x: 0, y: 0, ...view } });

  async function recordIn(context: BrowserContext, worker: Worker, runDir: string, name: string, place: Placement, later?: { place: Placement; ms: number }, ms = 2500, border = false) {
    const recorder = await standInRecorder(context, worker);
    await browserPicture(recorder, place, later, border);
    const send = (message: object) => worker.evaluate((m) => chrome.runtime.sendMessage(m), message);
    const started = (await send({ target: 'offscreen', type: 'rec:start', streamId: 'stand-in', crop: area, mark: mark(area), view, dpr: 2, size: { width: 800, height: 600 }, bitrate: 5_000_000 })) as { ok: boolean; error?: string };
    expect(started, started.error).toMatchObject({ ok: true });
    await recorder.waitForTimeout(ms);
    const stopped = (await send({ target: 'offscreen', type: 'rec:stop' })) as { ok: boolean; data: string; type: string; error?: string };
    expect(stopped, stopped.error).toMatchObject({ ok: true });
    const file = join(runDir, `${name}.${stopped.type === 'video/mp4' ? 'mp4' : 'webm'}`);
    writeFileSync(file, Buffer.from(stopped.data.split(',')[1]!, 'base64'));
    const size = videoSize(file);
    expect(size).toEqual({ width: 800, height: 600 });
    const frames = allFrames(file, size);
    expect(frames.length).toBeGreaterThan((ms / 1000) * 25);
    // The square keeps sliding: never a video that stops for a second, nor at its end.
    const still = stillest(frames, size);
    expect(still.run, `the video stands still for ${still.run} frames from frame ${still.at} of ${frames.length}`).toBeLessThanOrEqual(30);
    expect(still.last).toBeLessThan(10);
    return border ? frames : notTheArea(frames, size);
  }

  test('the page 40 px lower inside the picture, under a bar: the video is only the area, never our label or frame', async ({ context, worker, runDir }) => {
    const wrong = await recordIn(context, worker, runDir, 'bar-above', { picture: { width: 2560, height: 1600 }, x: 0, y: 80, sx: 2, sy: 2, bar: 80 });
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });

  test('the page inset in a rounded card, smaller, under the browser’s bars, as Dia draws it: the video is only the area', async ({ context, worker, runDir }) => {
    const wrong = await recordIn(context, worker, runDir, 'card', { picture: { width: 2560, height: 1600 }, x: 36, y: 92, sx: 1.9, sy: 1.9, bar: 76, card: true });
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });

  test('a bar that comes over the top of the page 1 s into the recording and pushes it down: the video is only the area, all along', async ({ context, worker, runDir }) => {
    const before: Placement = { picture: { width: 2560, height: 1600 }, x: 0, y: 0, sx: 2, sy: 2 };
    const after: Placement = { ...before, y: 80, bar: 80 };
    const wrong = await recordIn(context, worker, runDir, 'bar-later', before, { place: after, ms: 1000 }, 3000);
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });

  test('an element’s border just inside the area’s edges, in Chrome: the video keeps it on every side', async ({ context, worker, runDir }) => {
    const frames = (await recordIn(context, worker, runDir, 'border', { picture: { width: 2560, height: 1600 }, x: 0, y: 0, sx: 2, sy: 2 }, undefined, 2500, true)) as Buffer[];
    const size = { width: 800, height: 600 };
    const luma = (f: Buffer, x: number, y: number) => {
      const i = (y * size.width + x) * 3;
      return 0.299 * f[i]! + 0.587 * f[i + 1]! + 0.114 * f[i + 2]!;
    };
    // The border is the outer 2 px of the video, grey (128) on every side: blue, yellow and cyan are 29, 226 and 179.
    const wrong: string[] = [];
    frames.forEach((f, k) => {
      const sides = {
        top: Array.from({ length: 760 }, (_, i) => luma(f, 20 + i, 0)),
        bottom: Array.from({ length: 760 }, (_, i) => luma(f, 20 + i, 599)),
        left: Array.from({ length: 560 }, (_, i) => luma(f, 0, 20 + i)),
        right: Array.from({ length: 560 }, (_, i) => luma(f, 799, 20 + i)),
      };
      for (const [side, ls] of Object.entries(sides)) {
        const off = ls.filter((l) => Math.abs(l - 128) > 35).length;
        if (off > ls.length * 0.1) wrong.push(`frame ${k}: ${off} of ${ls.length} on the ${side} are not the border`);
      }
    });
    expect(wrong.slice(0, 8), `${wrong.length} sides lost the border`).toEqual([]);
  });

  test('a picture taller than the window with a bar above the page, as Chrome shows while a tab is shared: the video is only the area', async ({ context, worker, runDir }) => {
    const wrong = await recordIn(context, worker, runDir, 'taller', { picture: { width: 2560, height: 1700 }, x: 0, y: 100, sx: 2, sy: 2, bar: 100 });
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });
});

test.describe('keys while Motion records', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  test('R records, and Esc stops the recording and saves it, as Stop and save does', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await page.keyboard.press('r');
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    // The tip of Stop and save names its keys.
    await motionBar.locator('[data-item="stop"]').hover();
    await expect(motionBar.locator('.cv-bar-tip')).toHaveText(/Stop and save\s*S\s*↵\s*Esc/);
    await page.mouse.move(900, 500);
    await page.waitForTimeout(1200);
    await page.keyboard.press('Escape');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    const told = (await got(recorder)).map((m) => m.type);
    expect(told).toContain('rec:stop');
    expect(told).not.toContain('rec:cancel');
    await page.keyboard.press('1');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('motion');
    const video = item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!;
    expect(videoFrames(join(item!.dir, video)).seconds).toBeGreaterThan(0.8);
  });

  test('S on the bar stops and saves; while the focus is in a field of the page, S and Esc are the field’s', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.evaluate(() => {
      const input = document.createElement('input');
      input.id = 'field';
      Object.assign(input.style, { position: 'absolute', left: '700px', top: '200px' });
      document.body.append(input);
    });
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await page.keyboard.press('Enter');
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    // The page is the person's while it records: they type in its field.
    await page.locator('#field').click();
    await page.keyboard.type('save');
    await page.keyboard.press('Escape');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(300);
    expect(await page.locator('#field').inputValue()).toBe('save');
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    expect((await got(recorder)).map((m) => m.type)).not.toContain('rec:stop');
    // On the bar, S stops and saves.
    await motionBar.locator('[data-item="stop"]').focus();
    await page.keyboard.press('s');
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    expect((await got(recorder)).map((m) => m.type)).toContain('rec:stop');
  });

  test('while it records, Return on a button of the page presses that button, S on the page is the page’s, and Esc stops and saves', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.evaluate(() => {
      const w = window as unknown as { menu: number; keys: string[] };
      w.menu = 0;
      w.keys = [];
      const button = document.createElement('button');
      button.id = 'menu';
      button.textContent = 'Open menu';
      Object.assign(button.style, { position: 'absolute', left: '700px', top: '200px' });
      button.addEventListener('click', () => w.menu++);
      document.body.append(button);
      addEventListener('keydown', (e) => w.keys.push(e.key));
    });
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    // The person Tabs to the page's button, as when recording a menu opening, and presses Return.
    await page.locator('#menu').focus();
    await page.keyboard.press('Enter');
    expect(await page.evaluate(() => (window as unknown as { menu: number }).menu)).toBe(1);
    await page.keyboard.press('s');
    // A click on the page (a canvas game, say), then S again.
    await page.mouse.click(900, 600);
    await page.keyboard.press('s');
    await page.keyboard.press('Enter');
    await page.waitForTimeout(300);
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    expect((await got(recorder)).map((m) => m.type)).not.toContain('rec:stop');
    expect(await page.evaluate(() => (window as unknown as { keys: string[] }).keys)).toEqual(['Enter', 's', 's', 'Enter']);
    await page.keyboard.press('Escape');
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    expect((await got(recorder)).map((m) => m.type)).toContain('rec:stop');
  });

  test('T saves a part’s timing without recording', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#box').hover({ position: { x: 200, y: 20 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar.locator('[data-item="save-timing"]')).toHaveAttribute('aria-keyshortcuts', 'T');
    await page.keyboard.press('t');
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    expect((await got(recorder)).map((m) => m.type)).not.toContain('rec:start');
    const [item] = readLibrary(library);
    expect(item!.files.some((f) => /^motion\./.test(f))).toBe(false);
  });
});

test.describe('Record and the page’s scroll', () => {
  /** Notes every scroll of the window from now on: where it was at each event. */
  const watchScroll = (page: Page) =>
    page.evaluate(() => {
      const w = window as unknown as { scrolls: number[] };
      w.scrolls = [];
      addEventListener('scroll', () => w.scrolls.push(scrollY));
    });
  const scrolls = (page: Page) => page.evaluate(() => (window as unknown as { scrolls: number[] }).scrolls);

  test('Record never moves the page when the area is in view, even a part taller than the window', async ({ context, worker, page, server, startPicker }) => {
    await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-scroll.html`);
    await page.evaluate(() => window.scrollTo({ top: 1800, behavior: 'instant' }));
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    // The tall part fills the window, 200 px of it above.
    await page.locator('#tall').hover({ position: { x: 400, y: 600 }, force: true });
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 800 × 2000');
    await watchScroll(page);
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(300);
    expect(await page.evaluate(() => scrollY)).toBe(1800);
    expect(await scrolls(page)).toEqual([]);
    await motionBar.locator('[data-item="cancel"]').click();
    // An area drawn in view: the same.
    await page.evaluate(() => window.scrollTo({ top: 500, behavior: 'instant' }));
    await motionBar.locator('[data-item="cancel"]').click();
    await expect(motionBar).toHaveCount(0);
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    await watchScroll(page);
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(300);
    expect(await page.evaluate(() => scrollY)).toBe(500);
    expect(await scrolls(page)).toEqual([]);
    await motionBar.locator('[data-item="cancel"]').click();
  });

  test('a part the window cuts: one instant scroll, the least that brings it in, never smooth', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-scroll.html`);
    // The part starts 50 px above the window.
    await page.evaluate(() => window.scrollTo({ top: 670, behavior: 'instant' }));
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#box').hover({ position: { x: 200, y: 200 }, force: true });
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 400 × 300');
    await watchScroll(page);
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(400);
    // Up by 50, in one step, although the page scrolls smoothly by itself.
    expect(await scrolls(page)).toEqual([620]);
    expect(await page.evaluate(() => scrollY)).toBe(620);
    expect((await got(recorder)).find((m) => m.type === 'rec:start')!.crop).toEqual({ x: 100, y: 0, width: 400, height: 300 });
    await motionBar.locator('[data-item="cancel"]').click();
  });
});

test.describe('a view that shrinks at the top just after Record', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  test('as Dia or Chrome’s sharing bar do: the page never scrolls, the crop follows, and the video is only the area', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    // The tab's picture while it is shared: the page 40 px lower, under the browser's bar.
    await browserPicture(recorder, { picture: { width: 2560, height: 1600 }, x: 0, y: 80, sx: 2, sy: 2, bar: 80 });
    await page.goto(`${server.origin}/record-scroll.html`);
    await page.evaluate(() => window.scrollTo({ top: 500, behavior: 'instant' }));
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    await page.evaluate(() => {
      const w = window as unknown as { scrolls: number[] };
      w.scrolls = [];
      addEventListener('scroll', () => w.scrolls.push(scrollY));
    });
    const motionBar = page.getByTestId('cv-motion-bar');
    const cdp = await context.newCDPSession(page);
    await motionBar.locator('[data-item="record"]').click();
    // The view loses 40 px at once, as the browser starts sharing the tab.
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 760, deviceScaleFactor: 2, mobile: false });
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(2500);
    expect(await page.evaluate(() => innerHeight)).toBe(760);
    expect(await page.evaluate(() => scrollY)).toBe(500);
    expect(await page.evaluate(() => (window as unknown as { scrolls: number[] }).scrolls)).toEqual([]);
    // The crop follows the window as it is now.
    const last = (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1) as Got & { view?: { width: number; height: number } };
    expect(last.view).toEqual({ width: 1280, height: 760 });
    expect(last.crop).toEqual({ x: 100, y: 120, width: 400, height: 300 });
    await motionBar.locator('[data-item="stop"]').click();
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    await cdp.send('Emulation.clearDeviceMetricsOverride');
    const [item] = readLibrary(library);
    const file = join(item!.dir, item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!);
    const size = videoSize(file);
    expect(size).toEqual({ width: 800, height: 600 });
    const wrong = notTheArea(allFrames(file, size), size);
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });
});

test.describe('a page whose layout follows the window’s height, when the view shrinks just after Record', () => {
  test.skip(!hasFfmpeg, 'Reading the video needs ffmpeg and ffprobe.');

  /** The card as the window shows it now. */
  const cardInWindow = (page: Page) =>
    page.evaluate(() => {
      const r = document.querySelector('#card')!.getBoundingClientRect();
      return { x: r.x, y: r.y, width: r.width, height: r.height };
    });
  const lastCrop = async (recorder: Page) => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1) as Got & { view?: { width: number; height: number } };
  /** A window 1280 × 800, scrolled to 900: the card at (100, 120). */
  async function open(page: Page, context: BrowserContext, url: string) {
    const cdp = await context.newCDPSession(page);
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 800, deviceScaleFactor: 2, mobile: false });
    await page.goto(url);
    await page.evaluate(() => window.scrollTo({ top: 900, behavior: 'instant' }));
    expect(await cardInWindow(page)).toEqual({ x: 100, y: 120, width: 400, height: 300 });
    // The scroll event of that scroll comes a frame later: watch only after it.
    await page.evaluate(() => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))));
    await page.evaluate(() => {
      const w = window as unknown as { scrolls: number[] };
      w.scrolls = [];
      addEventListener('scroll', () => w.scrolls.push(scrollY));
    });
    return cdp;
  }
  const scrolls = (page: Page) => page.evaluate(() => (window as unknown as { scrolls: number[] }).scrolls);

  test('the browser keeps the card in place on screen (scroll anchoring): the crop stays on it, and the video is only the card', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    // The tab's picture while it is shared: the page 40 px lower, under the browser's bar.
    await browserPicture(recorder, { picture: { width: 2560, height: 1600 }, x: 0, y: 80, sx: 2, sy: 2, bar: 80 });
    const cdp = await open(page, context, `${server.origin}/record-vh.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    // An area drawn over the card, not the card itself.
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    // The view loses 40 px; the hero above the card, 100vh, loses them too.
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 760, deviceScaleFactor: 2, mobile: false });
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(2500);
    expect(await page.evaluate(() => innerHeight)).toBe(760);
    // The browser scrolled the page up 40 px so the card stays where it was on screen; our code scrolled nothing.
    expect(await scrolls(page)).toEqual([860]);
    expect(await cardInWindow(page)).toEqual({ x: 100, y: 120, width: 400, height: 300 });
    const last = await lastCrop(recorder);
    expect(last.view).toEqual({ width: 1280, height: 760 });
    expect(last.crop).toEqual({ x: 100, y: 120, width: 400, height: 300 });
    await motionBar.locator('[data-item="stop"]').click();
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    await cdp.send('Emulation.clearDeviceMetricsOverride');
    const [item] = readLibrary(library);
    const file = join(item!.dir, item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!);
    const size = videoSize(file);
    expect(size).toEqual({ width: 800, height: 600 });
    const wrong = notTheArea(allFrames(file, size), size);
    expect(wrong.slice(0, 8), `${wrong.length} frames show something else`).toEqual([]);
  });

  test('the card chosen as a part, on a page with scroll anchoring off: the card moves up 40 px on screen and the crop follows it', async ({ context, worker, page, server, startPicker }) => {
    const recorder = await standInRecorder(context, worker);
    const cdp = await open(page, context, `${server.origin}/record-vh.html?anchor=none`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#card').hover({ position: { x: 200, y: 150 }, force: true });
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 400 × 300');
    const motionBar = page.getByTestId('cv-motion-bar');
    await motionBar.locator('[data-item="record"]').click();
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 760, deviceScaleFactor: 2, mobile: false });
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    await page.waitForTimeout(1500);
    expect(await page.evaluate(() => scrollY)).toBe(900);
    expect(await scrolls(page)).toEqual([]);
    expect(await cardInWindow(page)).toEqual({ x: 100, y: 80, width: 400, height: 300 });
    expect((await lastCrop(recorder)).crop).toEqual({ x: 100, y: 80, width: 400, height: 300 });
    await motionBar.locator('[data-item="cancel"]').click();
    await cdp.send('Emulation.clearDeviceMetricsOverride');
  });
});

test.describe('a Motion save’s picture', () => {
  test.skip(!hasFfmpeg, 'Reading the pictures needs ffmpeg.');

  test('is a frame of the recording itself, not a screenshot of the page taken after Save to', async ({ context, worker, page, server, startPicker, library }) => {
    // The stand in's area is three bands, red, blue and yellow from the top; the
    // page itself shows red and blue side by side there, and turns grey before Save to.
    await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-area.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await drawArea(page, { x: 100, y: 120, width: 400, height: 300 });
    await page.keyboard.press('r');
    await expect(page.getByTestId('cv-motion-bar').locator('[data-item="stop"]')).toBeVisible();
    await page.mouse.move(900, 500);
    await page.waitForTimeout(1000);
    await page.keyboard.press('Escape');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.evaluate(() => document.getElementById('box')!.replaceChildren(Object.assign(document.createElement('div'), { style: 'flex:1;background:#808080' })));
    await page.keyboard.press('1');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('motion');
    // The recorded rectangle is the whole of screenshot.png, as for an Area.
    expect(item!.save.box).toEqual({ x: 0, y: 0, width: 400, height: 300, scrollX: 100, scrollY: 120, viewportWidth: 400, viewportHeight: 300 });
    const video = join(item!.dir, item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!);
    const size = videoSize(video);
    // The same as the video shows: a frame of it.
    const [videoTop, videoMiddle, videoBottom] = frameAt(video, 0.5, size, [[0.9, 0.12], [0.5, 0.5], [0.1, 0.75]]);
    expect([isRed(videoTop!), isBlue(videoMiddle!), isYellow(videoBottom!)]).toEqual([true, true, true]);
    for (const file of ['preview.webp', 'screenshot.png']) {
      expect(item!.files).toContain(file);
      const [topRight, middle, bottomLeft] = frameAt(join(item!.dir, file), 0, size, [[0.9, 0.12], [0.5, 0.5], [0.1, 0.75]]);
      expect(isRed(topRight!), `${file} top right ${topRight}`).toBe(true);
      expect(isBlue(middle!), `${file} middle ${middle}`).toBe(true);
      expect(isYellow(bottomLeft!), `${file} bottom left ${bottomLeft}`).toBe(true);
    }
  });
});
