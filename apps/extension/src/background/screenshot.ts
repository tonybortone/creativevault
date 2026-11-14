// Screenshots: capture the visible tab, crop to the element, and stitch
// several captures when the element is taller than the window.
// Chrome allows two captureVisibleTab calls per second, so calls are spaced.

import { PREVIEW_QUALITY, previewSize } from '../shared/crop';
import { FAVICON_SIZE, fitSquare } from '../shared/favicon';
import type { Corners, FaviconReply, Rect, ShotReply } from '../shared/messages';

const MIN_GAP_MS = 520;
/** Canvas side limit in Chrome is 32767, area limit about 268 million pixels; stay well below. */
const MAX_SIDE = 16000;
/** A picture or icon that takes longer than this is skipped, so a slow server never blocks a save. */
const FETCH_TIMEOUT_MS = 8000;

/** An original image is kept at most this size, so a camera photo stays far below 50 MB as PNG. */
const MAX_ORIGINAL_SIDE = 4096;

interface EncodeOptions {
  /** Output pixels per CSS pixel. */
  scale: number;
  /** Rounded corners to cut out, in CSS pixels, when nothing paints outside the border box. */
  radii?: Corners;
  /** Only the top of the image goes into the preview: the first screen of a whole page, in CSS pixels. */
  previewHeight?: number;
}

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

/** Makes the corners outside the border radius transparent, so the card shows the element alone. */
function cutCorners(canvas: OffscreenCanvas, radii: Corners, scale: number) {
  if (!radii.some((r) => r > 0)) return;
  const ctx = canvas.getContext('2d')!;
  ctx.save();
  ctx.globalCompositeOperation = 'destination-in';
  ctx.beginPath();
  ctx.roundRect(0, 0, canvas.width, canvas.height, radii.map((r) => r * scale));
  ctx.fill();
  ctx.restore();
}

async function encode(canvas: OffscreenCanvas, options: EncodeOptions): Promise<ShotReply> {
  if (options.radii) cutCorners(canvas, options.radii, options.scale);
  const png = await canvas.convertToBlob({ type: 'image/png' });
  const sourceHeight = options.previewHeight ? Math.min(canvas.height, Math.max(1, Math.round(options.previewHeight * options.scale))) : canvas.height;
  const size = previewSize(canvas.width, sourceHeight);
  const preview = new OffscreenCanvas(size.width, size.height);
  const pctx = preview.getContext('2d')!;
  pctx.imageSmoothingEnabled = true;
  pctx.imageSmoothingQuality = 'high';
  pctx.drawImage(canvas, 0, 0, canvas.width, sourceHeight, 0, 0, size.width, size.height);
  const webp = await preview.convertToBlob({ type: 'image/webp', quality: PREVIEW_QUALITY });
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

export async function singleShot(windowId: number, clip: Rect, viewportWidth: number, dpr: number, radii?: Corners): Promise<ShotReply> {
  try {
    const bitmap = await captureTab(windowId);
    const scale = scaleOf(bitmap, viewportWidth, dpr);
    const { sx, sy, sw, sh } = clampClip(clip, bitmap, scale);
    const canvas = new OffscreenCanvas(sw, sh);
    canvas.getContext('2d')!.drawImage(bitmap, sx, sy, sw, sh, 0, 0, sw, sh);
    bitmap.close();
    return encode(canvas, { scale, radii });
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
  radii?: Corners;
  previewHeight?: number;
}

const sessions = new Map<number, Session>();

export function beginStitch(tabId: number, width: number, height: number, dpr: number, options: { radii?: Corners; previewHeight?: number } = {}) {
  const fit = Math.min(1, MAX_SIDE / (width * dpr), MAX_SIDE / (height * dpr));
  const outScale = dpr * fit;
  const canvas = new OffscreenCanvas(Math.max(1, Math.round(width * outScale)), Math.max(1, Math.round(height * outScale)));
  sessions.set(tabId, { canvas, ctx: canvas.getContext('2d')!, outScale, dpr, ...options });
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
  return encode(session.canvas, { scale: session.outScale, radii: session.radii, previewHeight: session.previewHeight });
}

/**
 * An image file from the page, at its own resolution, as screenshot and
 * preview. Works for the page's own origin (activeTab) and for image hosts
 * that allow cross origin reads; the caller falls back to a screenshot.
 */
export async function fetchImage(url: string): Promise<ShotReply> {
  try {
    if (!/^(https?|data):/i.test(url)) return { ok: false, error: 'Not a web image' };
    const response = await fetch(url, { credentials: 'omit', cache: 'force-cache', signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
    if (!response.ok) return { ok: false, error: `HTTP ${response.status}` };
    const blob = await response.blob();
    if (!blob.type.startsWith('image/') || blob.type === 'image/svg+xml') return { ok: false, error: `Cannot decode ${blob.type || 'this file'}` };
    const bitmap = await createImageBitmap(blob);
    const fit = Math.min(1, MAX_ORIGINAL_SIDE / Math.max(bitmap.width, bitmap.height));
    const canvas = new OffscreenCanvas(Math.max(1, Math.round(bitmap.width * fit)), Math.max(1, Math.round(bitmap.height * fit)));
    const ctx = canvas.getContext('2d')!;
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    return encode(canvas, { scale: 1 });
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

/**
 * The first of these icon URLs that loads, as a 128 px PNG, the image whole
 * and centred on a transparent square. SVG comes back as text for the page
 * to render. None when nothing loads.
 */
export async function fetchFavicon(urls: string[]): Promise<FaviconReply> {
  for (const url of urls.slice(0, 8)) {
    try {
      const response = await fetch(url, { credentials: 'omit', cache: 'force-cache', signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
      if (!response.ok) continue;
      const blob = await response.blob();
      if (blob.size === 0 || blob.size > 2_000_000) continue;
      if (blob.type === 'image/svg+xml' || /\.svg(?:[?#]|$)/i.test(url)) return { ok: true, svg: await blob.text() };
      if (blob.type && !blob.type.startsWith('image/')) continue;
      const bitmap = await createImageBitmap(blob);
      const canvas = new OffscreenCanvas(FAVICON_SIZE, FAVICON_SIZE);
      const ctx = canvas.getContext('2d')!;
      ctx.imageSmoothingQuality = 'high';
      const at = fitSquare(bitmap.width, bitmap.height);
      ctx.drawImage(bitmap, at.x, at.y, at.width, at.height);
      bitmap.close();
      return { ok: true, png: await blobToDataUrl(await canvas.convertToBlob({ type: 'image/png' })) };
    } catch {
      // Next candidate: another origin without CORS, a format Chrome cannot decode.
    }
  }
  return { ok: false };
}
