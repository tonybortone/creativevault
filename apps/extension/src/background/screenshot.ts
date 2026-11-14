// Screenshots: capture the visible tab, crop to the element, and stitch
// several captures when the element is taller than the window.
// Chrome allows two captureVisibleTab calls per second, so calls are spaced.

import type { Rect, ShotReply } from '../shared/messages';

const MIN_GAP_MS = 520;
const PREVIEW_WIDTH = 600;
/** Canvas side limit in Chrome is 32767, area limit about 268 million pixels; stay well below. */
const MAX_SIDE = 16000;

let lastCapture = 0;

async function captureTab(windowId: number): Promise<ImageBitmap> {
  const wait = lastCapture + MIN_GAP_MS - Date.now();
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  lastCapture = Date.now();
  const dataUrl = await chrome.tabs.captureVisibleTab(windowId, { format: 'png' });
  const blob = await (await fetch(dataUrl)).blob();
  return createImageBitmap(blob);
}

async function blobToDataUrl(blob: Blob): Promise<string> {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  return `data:${blob.type};base64,${btoa(binary)}`;
}

async function encode(canvas: OffscreenCanvas): Promise<ShotReply> {
  const png = await canvas.convertToBlob({ type: 'image/png' });
  const scale = Math.min(1, PREVIEW_WIDTH / canvas.width);
  const preview = new OffscreenCanvas(Math.max(1, Math.round(canvas.width * scale)), Math.max(1, Math.round(canvas.height * scale)));
  const pctx = preview.getContext('2d')!;
  pctx.imageSmoothingQuality = 'high';
  pctx.drawImage(canvas, 0, 0, preview.width, preview.height);
  const webp = await preview.convertToBlob({ type: 'image/webp', quality: 0.82 });
  return {
    ok: true,
    screenshot: await blobToDataUrl(png),
    preview: await blobToDataUrl(webp),
    bytes: png.size + webp.size,
    width: canvas.width,
    height: canvas.height,
  };
}

/** Image pixels per CSS pixel, from the capture itself (covers zoom and Retina). */
function scaleOf(bitmap: ImageBitmap, viewportWidth: number, dpr: number): number {
  return viewportWidth > 0 ? bitmap.width / viewportWidth : dpr;
}

function clampClip(clip: Rect, bitmap: ImageBitmap, scale: number) {
  const sx = Math.max(0, Math.round(clip.x * scale));
  const sy = Math.max(0, Math.round(clip.y * scale));
  const sw = Math.max(1, Math.min(bitmap.width - sx, Math.round(clip.width * scale)));
  const sh = Math.max(1, Math.min(bitmap.height - sy, Math.round(clip.height * scale)));
  return { sx, sy, sw, sh };
}

export async function singleShot(windowId: number, clip: Rect, viewportWidth: number, dpr: number): Promise<ShotReply> {
  try {
    const bitmap = await captureTab(windowId);
    const scale = scaleOf(bitmap, viewportWidth, dpr);
    const { sx, sy, sw, sh } = clampClip(clip, bitmap, scale);
    const canvas = new OffscreenCanvas(sw, sh);
    canvas.getContext('2d')!.drawImage(bitmap, sx, sy, sw, sh, 0, 0, sw, sh);
    bitmap.close();
    return encode(canvas);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

interface Session {
  canvas: OffscreenCanvas;
  ctx: OffscreenCanvasRenderingContext2D;
  /** Output pixels per CSS pixel. */
  outScale: number;
  dpr: number;
}

const sessions = new Map<number, Session>();

export function beginStitch(tabId: number, width: number, height: number, dpr: number) {
  const fit = Math.min(1, MAX_SIDE / (width * dpr), MAX_SIDE / (height * dpr));
  const outScale = dpr * fit;
  const canvas = new OffscreenCanvas(Math.max(1, Math.round(width * outScale)), Math.max(1, Math.round(height * outScale)));
  sessions.set(tabId, { canvas, ctx: canvas.getContext('2d')!, outScale, dpr });
}

export async function stitchPart(tabId: number, windowId: number, clip: Rect, destY: number, viewportWidth: number): Promise<{ ok: boolean; error?: string }> {
  const session = sessions.get(tabId);
  if (!session) return { ok: false, error: 'No capture in progress' };
  try {
    const bitmap = await captureTab(windowId);
    const scale = scaleOf(bitmap, viewportWidth, session.dpr);
    const { sx, sy, sw, sh } = clampClip(clip, bitmap, scale);
    const k = session.outScale / scale;
    session.ctx.drawImage(bitmap, sx, sy, sw, sh, 0, Math.round(destY * session.outScale), Math.round(sw * k), Math.round(sh * k));
    bitmap.close();
    return { ok: true };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

/** Drops a stitch that failed half way. */
export function cancelStitch(tabId: number): void {
  sessions.delete(tabId);
}

export async function endStitch(tabId: number): Promise<ShotReply> {
  const session = sessions.get(tabId);
  sessions.delete(tabId);
  if (!session) return { ok: false, error: 'No capture in progress' };
  return encode(session.canvas);
}
