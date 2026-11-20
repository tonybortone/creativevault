// Screenshots: capture the visible tab and crop to the element. An element
// taller than the window is drawn whole by Chrome through its debugger, in
// one render (fullShot); when Chrome will not lend the debugger, several
// captures are stitched instead. Chrome allows two captureVisibleTab calls
// per second, so those calls are spaced.
//
// Two images come out of a capture: preview.webp is the element alone, and
// screenshot.png is the whole visible tab as it was (the whole page for a
// page save), so the app can show where the element came from.

import { PREVIEW_QUALITY, captureScale, previewSize, scaleRect } from '../shared/crop';
import { FAVICON_SIZE, fitSquare } from '../shared/favicon';
import { CAPTURE_GAP_MS, TAB_LEFT, type Corners, type FaviconReply, type OriginalReply, type Rect, type ShotReply, type ViewReply } from '../shared/messages';
import { FILE_LIMITS } from '@creativevault/core';
import { LIMITS, MAX_PIXELS, ORIGINAL_IMAGE_TYPES, safeFetch, sniffImageType, tooManyPixels } from '../shared/safeFetch';

/** Canvas side limit in Chrome is 32767, area limit about 268 million pixels; stay well below. */
const MAX_SIDE = 16000;
/** An original image is kept at most this size, so a camera photo stays far below 50 MB as PNG. */
const MAX_ORIGINAL_SIDE = 4096;

interface EncodeOptions {
  /** Output pixels per CSS pixel. */
  scale: number;
  /** Rounded corners to cut out, in CSS pixels, when nothing paints outside the border box. */
  radii?: Corners;
  /** Only the top of the image goes into the preview: the first screen of a whole page, in CSS pixels. */
  previewHeight?: number;
  /** The whole page: the stitched image itself is its screenshot.png. */
  whole?: boolean;
}

let lastCapture = 0;

/** Throws TAB_LEFT unless this tab is the one in front of its window. */
async function stillInFront(tabId: number, windowId: number) {
  const tab = await chrome.tabs.get(tabId).catch(() => null);
  if (!tab?.active || tab.windowId !== windowId) throw new Error(TAB_LEFT);
}

/**
 * The visible tab, which must still be the one being saved: if the user
 * switched tabs mid capture, captureVisibleTab would take the other one.
 * Checked before and after, so another tab never ends up in a save.
 */
async function captureTab(tabId: number, windowId: number): Promise<{ bitmap: ImageBitmap; dataUrl: string; bytes: number }> {
  const wait = lastCapture + CAPTURE_GAP_MS - Date.now();
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  await stillInFront(tabId, windowId);
  lastCapture = Date.now();
  const dataUrl = await chrome.tabs.captureVisibleTab(windowId, { format: 'png' });
  await stillInFront(tabId, windowId);
  const blob = await (await fetch(dataUrl)).blob();
  return { bitmap: await createImageBitmap(blob), dataUrl, bytes: blob.size };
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
  // The whole page's screenshot is the stitched page, before any corner is cut.
  const png = options.whole ? await canvas.convertToBlob({ type: 'image/png' }) : null;
  if (options.radii) cutCorners(canvas, options.radii, options.scale);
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
    ...(png ? { screenshot: await blobToDataUrl(png) } : {}),
    preview: await blobToDataUrl(webp),
    bytes: (png?.size ?? 0) + webp.size,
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

/**
 * Tab pictures kept for a patch: the window as captured with some of our UI
 * still on screen, and its pixels per CSS pixel. One per tab; a new one
 * replaces it.
 */
const held = new Map<number, { bitmap: ImageBitmap; scale: number }>();

function hold(tabId: number, bitmap: ImageBitmap, scale: number) {
  held.get(tabId)?.bitmap.close();
  held.set(tabId, { bitmap, scale });
}

/**
 * One capture: the element cut out of it for the preview and, with view,
 * the whole visible tab as the screenshot. With hold, the tab picture is
 * kept for patchShot instead of sent, as our UI is still in it.
 */
export async function singleShot(tabId: number, windowId: number, clip: Rect, viewportWidth: number, dpr: number, radii?: Corners, view = false, whole = false, keep = false): Promise<ShotReply> {
  try {
    const { bitmap, dataUrl, bytes } = await captureTab(tabId, windowId);
    const scale = scaleOf(bitmap, viewportWidth, dpr);
    const { sx, sy, sw, sh } = clampClip(clip, bitmap, scale);
    const canvas = new OffscreenCanvas(sw, sh);
    canvas.getContext('2d')!.drawImage(bitmap, sx, sy, sw, sh, 0, 0, sw, sh);
    if (view && keep) hold(tabId, bitmap, scale);
    else bitmap.close();
    // whole: the crop itself is screenshot.png too (an Area is exactly its rectangle).
    const shot = await encode(canvas, { scale, radii, whole });
    return shot.ok && view && !keep ? { ...shot, screenshot: dataUrl, bytes: shot.bytes + bytes } : shot;
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

/** The visible tab as it is, for screenshot.png; with a viewport width to hold it at, kept for patchShot instead. */
export async function viewShot(tabId: number, windowId: number, holdAt?: number): Promise<ViewReply> {
  try {
    const { bitmap, dataUrl, bytes } = await captureTab(tabId, windowId);
    if (holdAt !== undefined) {
      hold(tabId, bitmap, scaleOf(bitmap, holdAt, 1));
      return { ok: true, bytes: 0 };
    }
    bitmap.close();
    return { ok: true, screenshot: dataUrl, bytes };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

/**
 * screenshot.png without our UI: the held tab picture, with the places where
 * our UI stayed on screen taken from a capture made now, while that UI is
 * moved off them. Boxes are in window coordinates and CSS pixels.
 */
export async function patchShot(tabId: number, windowId: number, boxes: Rect[], viewportWidth: number): Promise<ViewReply> {
  const before = held.get(tabId);
  held.delete(tabId);
  if (!before) return { ok: false, error: 'No capture to patch' };
  try {
    const { bitmap } = await captureTab(tabId, windowId);
    const scale = scaleOf(bitmap, viewportWidth, before.scale);
    const canvas = new OffscreenCanvas(before.bitmap.width, before.bitmap.height);
    const ctx = canvas.getContext('2d')!;
    ctx.drawImage(before.bitmap, 0, 0);
    for (const box of boxes) {
      // Out to whole pixels, so no edge of the UI is left between the two pictures.
      const x0 = Math.floor(box.x * before.scale);
      const y0 = Math.floor(box.y * before.scale);
      const x1 = Math.min(canvas.width, Math.ceil((box.x + box.width) * before.scale));
      const y1 = Math.min(canvas.height, Math.ceil((box.y + box.height) * before.scale));
      if (x1 <= x0 || y1 <= y0) continue;
      const k = scale / before.scale;
      ctx.drawImage(bitmap, x0 * k, y0 * k, (x1 - x0) * k, (y1 - y0) * k, x0, y0, x1 - x0, y1 - y0);
    }
    bitmap.close();
    const png = await canvas.convertToBlob({ type: 'image/png' });
    return { ok: true, screenshot: await blobToDataUrl(png), bytes: png.size };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  } finally {
    before.bitmap.close();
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
  whole?: boolean;
}

const sessions = new Map<number, Session>();

export function beginStitch(tabId: number, width: number, height: number, dpr: number, options: { radii?: Corners; previewHeight?: number; whole?: boolean } = {}) {
  const fit = Math.min(1, MAX_SIDE / (width * dpr), MAX_SIDE / (height * dpr));
  const outScale = dpr * fit;
  const canvas = new OffscreenCanvas(Math.max(1, Math.round(width * outScale)), Math.max(1, Math.round(height * outScale)));
  sessions.set(tabId, { canvas, ctx: canvas.getContext('2d')!, outScale, dpr, ...options });
}

export async function stitchPart(tabId: number, windowId: number, clip: Rect, destY: number, viewportWidth: number): Promise<{ ok: boolean; error?: string }> {
  const session = sessions.get(tabId);
  if (!session) return { ok: false, error: 'No capture in progress' };
  try {
    const { bitmap } = await captureTab(tabId, windowId);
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

/** What the full size capture needs of chrome.debugger; tests pass their own. */
export type DebuggerApi = Pick<typeof chrome.debugger, 'attach' | 'detach' | 'sendCommand' | 'getTargets'>;
/** What it needs of chrome.tabs: the tab's place and size, and its zoom. */
export interface TabsApi {
  get(tabId: number): Promise<{ active?: boolean; windowId?: number; width?: number; height?: number }>;
  getZoom(tabId: number): Promise<number>;
}

const DEBUGGER_VERSION = '1.3';
/** A capture that never says it is done still lets the tab go after this long. */
const DETACH_AFTER_MS = 30000;
/** After the window size is held, a moment for the page to lay out and paint at it. */
const LAYOUT_MS = 250;
/** Why a capture stitched: DevTools or another debugging client already on the tab. */
export const OTHER_CLIENT = 'Another debugging client is on this tab';
/** Runs fn after ms and returns its cancel. The real clock in Chrome; tests pass their own, so they never wait. */
export type Schedule = (fn: () => void, ms: number) => () => void;
const realSchedule: Schedule = (fn, ms) => {
  const handle = setTimeout(fn, ms);
  return () => clearTimeout(handle);
};
/** Waits ms. Real in Chrome; tests pass one that resolves at once. */
export type Wait = (ms: number) => Promise<void>;
const realWait: Wait = (ms) => new Promise((r) => setTimeout(r, ms));
/** Tabs this extension attached to for a capture, with the cancel of the timer that lets each go. */
const debugged = new Map<number, () => void>();
/** How often the debugger was lent and refused, for the end to end tests. */
export const fullCaptureCounts = { attached: 0, refused: 0, captured: 0 };
/**
 * Whether a client already on the tab makes the capture stitch. Always in
 * the shipped build; the end to end tests turn it off, as Playwright itself
 * is a client on every page it drives.
 */
let respectOtherClients = true;
export function setRespectOtherClients(on: boolean): void {
  respectOtherClients = on;
}

const errorText = (e: unknown) => (e instanceof Error ? e.message : String(e));

/**
 * True when DevTools or another debugging client is on the tab. Chrome lets
 * several clients attach, so attach alone would not refuse; and the device
 * size those clients hold is shared, so the capture must not touch it.
 */
export function otherClientOn(targets: { tabId?: number; attached: boolean; type?: string }[], tabId: number): boolean {
  return targets.some((t) => t.tabId === tabId && t.attached);
}

/** The tab, while it is still the one in front of its window; TAB_LEFT otherwise. */
async function tabInFront(tabId: number, windowId: number, tabs: TabsApi) {
  const tab = await tabs.get(tabId).catch(() => null);
  if (!tab?.active || tab.windowId !== windowId) throw new Error(TAB_LEFT);
  return tab;
}

/**
 * Attaches the debugger to the tab for one full size capture. Refused when
 * a capture already uses it there, or Chrome keeps the page to itself; the
 * content script then stitches instead.
 */
export async function attachForCapture(tabId: number, api: DebuggerApi = chrome.debugger, schedule: Schedule = realSchedule): Promise<{ ok: true } | { ok: false; error: string }> {
  // One capture at a time on a tab; another one stitches.
  if (debugged.has(tabId)) {
    fullCaptureCounts.refused++;
    return { ok: false, error: 'A capture is using the debugger on this tab' };
  }
  try {
    await api.attach({ tabId }, DEBUGGER_VERSION);
  } catch (e) {
    fullCaptureCounts.refused++;
    return { ok: false, error: errorText(e) };
  }
  fullCaptureCounts.attached++;
  debugged.set(tabId, schedule(() => void detachAfterCapture(tabId, api), DETACH_AFTER_MS));
  return { ok: true };
}

/** Lets the tab go at once. Only a debugger this extension attached, and only once. */
export async function detachAfterCapture(tabId: number, api: DebuggerApi = chrome.debugger): Promise<void> {
  const cancel = debugged.get(tabId);
  if (cancel === undefined) return;
  cancel();
  debugged.delete(tabId);
  await api.detach({ tabId }).catch(() => undefined);
}

/** Chrome or the person let the tab go already: the bar's Cancel, a closed tab. */
export function forgetDebugger(tabId: number | undefined): void {
  if (tabId === undefined) return;
  debugged.get(tabId)?.();
  debugged.delete(tabId);
}

/**
 * The part as Chrome draws it beyond the window, in one render. The clip is
 * in page coordinates and CSS pixels, sent as device independent pixels at
 * the tab's zoom; the PNG comes at the page's own pixel ratio unless a side
 * would pass MAX_SIDE. Returns the PNG as base64.
 */
export async function captureFull(tabId: number, clip: Rect, dpr: number, zoom: number, api: DebuggerApi = chrome.debugger): Promise<string> {
  if (!debugged.has(tabId)) throw new Error('The capture lost its debugger');
  const scale = captureScale(clip, dpr, MAX_SIDE);
  const at = scaleRect(clip, zoom);
  const reply = (await api.sendCommand({ tabId }, 'Page.captureScreenshot', {
    format: 'png',
    captureBeyondViewport: true,
    fromSurface: true,
    clip: { x: at.x, y: at.y, width: at.width, height: at.height, scale },
  })) as { data?: string } | undefined;
  if (!reply?.data) throw new Error('Chrome returned no capture');
  return reply.data;
}

/**
 * The whole capture through the debugger, on the tab in front only: stitch
 * instead when DevTools or another client is on the tab; else attach, hold
 * the window at the size the person saw (Chrome's debugging bar makes it
 * shorter, and pages that place things from the bottom of the window would
 * move), capture, then put the size back and let go, whatever happens.
 * Throws TAB_LEFT when the person went to another tab, and another error
 * when Chrome will not lend the debugger or the capture fails.
 */
export async function captureWithDebugger(
  tabId: number,
  windowId: number,
  clip: Rect,
  dpr: number,
  deps: { api: DebuggerApi; tabs: TabsApi; wait?: Wait; schedule?: Schedule } = { api: chrome.debugger, tabs: chrome.tabs },
): Promise<string> {
  const { api, tabs, wait = realWait, schedule = realSchedule } = deps;
  // Its size before the debugging bar shows, in device independent pixels, as the person saw it.
  const tab = await tabInFront(tabId, windowId, tabs);
  if (respectOtherClients && otherClientOn(await api.getTargets(), tabId)) {
    fullCaptureCounts.refused++;
    throw new Error(OTHER_CLIENT);
  }
  if (!tab.width || !tab.height) throw new Error('The tab has no size');
  const zoom = await tabs.getZoom(tabId).catch(() => 1);
  const attach = await attachForCapture(tabId, api, schedule);
  if (!attach.ok) throw new Error(attach.error);
  try {
    await api.sendCommand({ tabId }, 'Emulation.setDeviceMetricsOverride', { width: tab.width, height: tab.height, deviceScaleFactor: 0, mobile: false });
    await wait(LAYOUT_MS);
    await tabInFront(tabId, windowId, tabs);
    return await captureFull(tabId, clip, dpr, zoom, api);
  } finally {
    if (debugged.has(tabId)) await api.sendCommand({ tabId }, 'Emulation.clearDeviceMetricsOverride').catch(() => undefined);
    await detachAfterCapture(tabId, api);
  }
}

/** A tall part in one capture, as preview.webp. The caller stitches instead when it fails, unless the person left the tab. */
export async function fullShot(tabId: number, windowId: number, clip: Rect, dpr: number, radii?: Corners, whole = false): Promise<ShotReply> {
  try {
    const data = await captureWithDebugger(tabId, windowId, clip, dpr);
    const bytes = Uint8Array.from(atob(data), (c) => c.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes], { type: 'image/png' }));
    const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
    canvas.getContext('2d')!.drawImage(bitmap, 0, 0);
    bitmap.close();
    fullCaptureCounts.captured++;
    return encode(canvas, { scale: canvas.width / clip.width, radii, whole });
  } catch (e) {
    return { ok: false, error: errorText(e) };
  }
}

/** Drops a stitch that failed half way. */
export function cancelStitch(tabId: number): void {
  sessions.delete(tabId);
  held.get(tabId)?.bitmap.close();
  held.delete(tabId);
}

export async function endStitch(tabId: number): Promise<ShotReply> {
  const session = sessions.get(tabId);
  sessions.delete(tabId);
  if (!session) return { ok: false, error: 'No capture in progress' };
  return encode(session.canvas, { scale: session.outScale, radii: session.radii, previewHeight: session.previewHeight, whole: session.whole });
}

/**
 * An image file from the page, at its own resolution, as the preview. Works
 * for the page's own origin (activeTab) and for image hosts that allow cross
 * origin reads; the caller falls back to a screenshot.
 */
/** Decodes image bytes, refusing anything over the pixel limit before and after. */
async function decode(bytes: Uint8Array<ArrayBuffer>, type: string): Promise<ImageBitmap | null> {
  if (tooManyPixels(bytes)) return null;
  const bitmap = await createImageBitmap(new Blob([bytes], { type }));
  if (bitmap.width * bitmap.height > MAX_PIXELS) {
    bitmap.close();
    return null;
  }
  return bitmap;
}

export async function fetchImage(url: string, pageUrl?: string): Promise<ShotReply> {
  try {
    const file = await safeFetch(url, { pageUrl, max: LIMITS.image, allowData: true });
    if (!file) return { ok: false, error: 'Not fetched: refused, too large or not there' };
    const type = file.type || 'image/*';
    if (!type.startsWith('image/') || type === 'image/svg+xml') return { ok: false, error: `Cannot decode ${type}` };
    const bitmap = await decode(file.bytes, type);
    if (!bitmap) return { ok: false, error: 'The image is too large' };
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
export async function fetchFavicon(urls: string[], pageUrl?: string): Promise<FaviconReply> {
  for (const url of urls.slice(0, 8)) {
    try {
      const file = await safeFetch(url, { pageUrl, max: LIMITS.icon, allowData: true });
      if (!file || file.bytes.length === 0) continue;
      if (file.type === 'image/svg+xml' || /\.svg(?:[?#]|$)/i.test(url)) return { ok: true, svg: new TextDecoder().decode(file.bytes) };
      if (file.type && !file.type.startsWith('image/')) continue;
      const bitmap = await decode(file.bytes, file.type || 'image/x-icon');
      if (!bitmap) continue;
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

/**
 * The original image file, as the page serves it, for files.image: through
 * the guarded fetch, up to 20 MB, and only the image types the contract
 * names, with the type read from the file's first bytes.
 */
export async function fetchOriginal(url: string, pageUrl?: string): Promise<OriginalReply> {
  const file = await safeFetch(url, { pageUrl, max: FILE_LIMITS.image, allowData: true });
  if (!file || file.bytes.length === 0) return { ok: false };
  // The type comes from the bytes, as the app checks them: a server that
  // sends an error page as image/png must not make the whole save fail.
  const type = sniffImageType(file.bytes);
  if (!type || !ORIGINAL_IMAGE_TYPES.has(type)) return { ok: false };
  return { ok: true, data: await blobToDataUrl(new Blob([file.bytes], { type })) };
}
