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
 * blue and yellow from the top; `window.scrollTo` of the stand in moves the
 * page. The messages the recorder gets are kept in `got`.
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
    const w = window as unknown as { pageY: number; paused: boolean; t0: number; got: unknown[] };
    w.pageY = 0;
    w.paused = false;
    w.got = [];
    chrome.runtime.onMessage.addListener((m: { target?: string }) => {
      if (m?.target === 'offscreen') w.got.push(m);
      return false;
    });
    const Generator = (globalThis as unknown as { MediaStreamTrackGenerator: new (i: { kind: 'video' }) => MediaStreamTrack & { writable: WritableStream<VideoFrame> } }).MediaStreamTrackGenerator;
    navigator.mediaDevices.getUserMedia = async () => {
      const track = new Generator({ kind: 'video' });
      const writer = track.writable.getWriter();
      const canvas = new OffscreenCanvas(2560, 1600);
      const ctx = canvas.getContext('2d')!;
      const t0 = (w.t0 = performance.now());
      const timer = setInterval(() => {
        if (w.paused) return;
        ctx.fillStyle = '#00c000';
        ctx.fillRect(0, 0, 2560, 1600);
        const top = (120 - w.pageY) * 2;
        ['#ff0000', '#0000ff', '#ffff00'].forEach((colour, i) => {
          ctx.fillStyle = colour;
          ctx.fillRect(200, top + i * 200, 800, 200);
        });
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
    // The page scrolls, and the crop follows, as the background sends it. The
    // stand in holds its frames meanwhile, so no frame of the page at one
    // place is cut at the other (in Chrome the crop trails the page by the
    // time a message takes).
    const scrollTo = async (pageY: number) => {
      await recorder.evaluate(() => ((window as unknown as { paused: boolean }).paused = true));
      await recorder.waitForTimeout(150);
      await send({ target: 'offscreen', type: 'rec:crop', crop: at(120 - pageY) });
      // When this phase starts, in the video's time.
      return recorder.evaluate((y) => {
        const w = window as unknown as { pageY: number; paused: boolean; t0: number };
        Object.assign(w, { pageY: y, paused: false });
        return (performance.now() - w.t0) / 1000;
      }, pageY);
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

  test('a part bigger than the window records what the window shows, and saves that', async ({ context, worker, page, server, startPicker, library }) => {
    const recorder = await standInRecorder(context, worker);
    await page.goto(`${server.origin}/record-big.html`);
    await page.bringToFront();
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#tall').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 800 × 2000');
    await motionBar.locator('[data-item="record"]').click();
    await expect(motionBar.locator('[data-item="stop"]')).toBeVisible();
    // Only the window can be recorded: the part of the part it shows (all
    // 800 columns, as many rows as the window has), at 2x, not all 2000 rows squeezed.
    const rows = await page.evaluate(() => window.innerHeight);
    expect(rows).toBeLessThan(2000);
    const start = (await got(recorder)).find((m) => m.type === 'rec:start')!;
    expect(start.crop).toEqual({ x: 240, y: 0, width: 800, height: rows });
    expect(start.size).toEqual({ width: 1600, height: rows * 2 });
    // The red frame is that rectangle, just outside it.
    const frame = await page.getByTestId('cv-area').evaluate((el) => ({ width: parseFloat((el as HTMLElement).style.width), height: parseFloat((el as HTMLElement).style.height) }));
    expect(frame).toEqual({ width: 806, height: rows + 6 });
    // Scrolling moves that rectangle, not the whole part.
    await page.evaluate(() => window.scrollTo(0, 300));
    await expect.poll(async () => (await got(recorder)).filter((m) => m.type === 'rec:crop').at(-1)?.crop).toEqual({ x: 240, y: -300, width: 800, height: rows });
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
    expect(item!.save.box).toMatchObject({ width: 800, height: rows });
    const video = item!.files.find((f) => /^motion\.(mp4|webm)$/.test(f))!;
    expect(item!.save.motion?.video).toBe(video);
    expect(videoSize(join(item!.dir, video))).toEqual({ width: 1600, height: rows * 2 });
    expect(readFileSync(join(item!.dir, video)).length).toBeGreaterThan(0);
  });
});
