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
type Got = { type: string; crop?: Rect; size?: { width: number; height: number } };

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
 * messages the recorder gets are kept in `got`, and `startDelay` holds the
 * start back, as a slow tab does.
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
    const w = window as unknown as { pageY: number; t0: number; got: unknown[]; startDelay: number; label: number | null };
    w.pageY = 0;
    w.startDelay = 0;
    // A dark label at this row of the window, as ours is for a moment over the area while the page scrolls.
    w.label = null;
    w.got = [];
    chrome.runtime.onMessage.addListener((m: { target?: string }) => {
      if (m?.target === 'offscreen') w.got.push(m);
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
      const timer = setInterval(() => {
        ctx.fillStyle = '#00c000';
        ctx.fillRect(0, 0, 2560, 1600);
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

  test('a wheel turn or a scroll key hides the red frame and holds the recorder before the page moves, and the frame comes back once it is still', async ({ context, worker, page, server, startPicker }) => {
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
    await expect(label).toContainText('Recording this area');
    await expect.poll(holds).toBe(1);
    expect(await hidden()).toEqual(['', '']);
    // The page tells, while the wheel turn is still on its way to scrolling it.
    await page.evaluate(() => {
      const w = window as unknown as { seen: string[] };
      w.seen = [];
      addEventListener('wheel', () => w.seen.push(`${scrollY} ${document.querySelector('[data-creativevault]')!.shadowRoot!.querySelector<HTMLElement>('[data-testid="cv-area-label"]')!.style.visibility}`));
    });
    await page.mouse.move(640, 400);
    await page.mouse.wheel(0, 100);
    await expect.poll(holds).toBe(2);
    // Hidden at the wheel turn, before the page moved.
    expect(await page.evaluate(() => (window as unknown as { seen: string[] }).seen)).toEqual(['0 hidden']);
    await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(0);
    // Shown again once the page is still.
    await expect.poll(hidden).toEqual(['', '']);
    // A scroll key does the same; a key that does not scroll does nothing.
    await page.keyboard.press('a');
    await page.keyboard.press('ArrowDown');
    await expect.poll(holds).toBe(3);
    await expect.poll(hidden).toEqual(['', '']);
    await motionBar.locator('[data-item="cancel"]').click();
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
    // columns, and its rows but for room at the top for the red label (39 px)
    // and at the bottom for the bar (88 px), so neither is in the video.
    const rows = await page.evaluate(() => window.innerHeight);
    expect(rows).toBeLessThan(2000);
    const cut = rows - 39 - 88;
    const frame = () => page.getByTestId('cv-area').evaluate((el) => ({ width: parseFloat((el as HTMLElement).style.width), height: parseFloat((el as HTMLElement).style.height) }));
    // The red frame is that rectangle, just outside it.
    await expect.poll(frame).toEqual({ width: 806, height: cut + 6 });
    const outside = async (y: number) => {
      const rect = { x: 240, y, width: 800, height: cut };
      for (const id of ['cv-area-label', 'cv-motion-bar']) {
        const box = (await page.getByTestId(id).boundingBox())!;
        const overlaps = box.x < rect.x + rect.width && box.x + box.width > rect.x && box.y < rect.y + rect.height && box.y + box.height > rect.y;
        expect(overlaps, `${id} at ${JSON.stringify(box)} is outside ${JSON.stringify(rect)}`).toBe(false);
      }
    };
    await outside(39);
    // The page scrolls before the recorder has started.
    await expect(motionBar.locator('[data-item="stop"]')).toHaveCount(0);
    await page.evaluate(() => window.scrollTo(0, 100));
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    const start = (await got(recorder)).find((m) => m.type === 'rec:start')!;
    expect(start.crop).toEqual({ x: 240, y: 39, width: 800, height: cut });
    expect(start.size).toEqual({ width: 1600, height: cut * 2 });
    // The crop follows that scroll as soon as it records, with no other scroll.
    await expect.poll(async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.crop).toEqual({ x: 240, y: -61, width: 800, height: cut });
    expect(await frame()).toEqual({ width: 806, height: cut + 6 });
    await outside(-61);
    // Scrolling moves that rectangle, not the whole part.
    await page.evaluate(() => window.scrollTo(0, 300));
    await expect.poll(async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.crop).toEqual({ x: 240, y: -261, width: 800, height: cut });
    await outside(-261);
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
    expect(start.crop).toEqual({ x: 0, y: 39, width: sizes.page.width, height: sizes.page.height - 39 - 88 });
    expect(start.view).toEqual(sizes.inner);
    // Cancel goes back to the whole part, still chosen.
    await motionBar.locator('[data-item="cancel"]').click();
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 1400 × 2000');
  });
});
