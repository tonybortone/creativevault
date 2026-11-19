// Recording an area in Motion (extension-popup-area-recording 4): the rules
// the page, the background and the offscreen recorder share. Pure, unit
// tested. The video is only the area: the tab's frames cropped to it, at the
// page's pixel density up to 2x, longest side at most 1600 px, 30 frames a
// second, no sound, under 20 MB, and it stops by itself at 30 seconds.

import type { Rect } from './messages';

/** It stops by itself after this long (the founder's number). */
export const RECORD_SECONDS = 30;
/** The label counts down the last seconds. */
export const COUNTDOWN_FROM = 5;
/** The video stays under this size: the bitrate gives way, never the length. */
export const MAX_VIDEO_BYTES = 20_000_000;
/** The longest side of the video, in pixels. */
export const MAX_VIDEO_SIDE = 1600;
export const VIDEO_FPS = 30;
/** The video's pixel density follows the page's, up to this. */
const MAX_DENSITY = 2;

/**
 * The video's size in pixels: the area at the page's density (up to 2x),
 * fitted so the longest side is at most 1600, and even each way, as video
 * encoders need.
 */
export function recordingSize(area: { width: number; height: number }, dpr: number, maxSide = MAX_VIDEO_SIDE): { width: number; height: number } {
  const density = Math.min(Math.max(dpr || 1, 1), MAX_DENSITY);
  let width = area.width * density;
  let height = area.height * density;
  const fit = Math.min(1, maxSide / Math.max(width, height));
  width *= fit;
  height *= fit;
  const even = (n: number) => Math.max(2, Math.floor(n / 2) * 2);
  return { width: even(width), height: even(height) };
}

/** Bits a second that keep the longest recording under the size cap, with a tenth to spare for the container. */
export function recordingBitrate(maxBytes = MAX_VIDEO_BYTES, seconds = RECORD_SECONDS): number {
  return Math.floor(((maxBytes * 8) / seconds) * 0.9);
}

/** 0:03 */
export function clock(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}

/** The label on the red frame: the time, and in the last seconds how long is left. */
export function recordingLabel(elapsedMs: number): string {
  const left = Math.ceil((RECORD_SECONDS * 1000 - elapsedMs) / 1000);
  if (left <= COUNTDOWN_FROM) return `Recording this area · stops in ${Math.max(0, left)}`;
  return `Recording this area · ${clock(elapsedMs)}`;
}

/** True once the recording has run its 30 seconds. */
export const timeIsUp = (elapsedMs: number) => elapsedMs >= RECORD_SECONDS * 1000;

type Size = { width: number; height: number };

/**
 * What Record records: the part of the area (in the window's CSS pixels)
 * that the window shows, in whole pixels. Tab capture sees only the window,
 * so an area or a part bigger than it is cut to it. Null when none of the
 * area is in the window.
 */
export function recordedRect(area: Rect, view: Size): Rect | null {
  const x = Math.round(Math.max(0, area.x));
  const y = Math.round(Math.max(0, area.y));
  const width = Math.round(Math.min(view.width, area.x + area.width)) - x;
  const height = Math.round(Math.min(view.height, area.y + area.height)) - y;
  return width > 0 && height > 0 ? { x, y, width, height } : null;
}

/**
 * How one frame of the tab is drawn on the video. The frame shows the window
 * (its CSS size is `view`), so the area scales by the frame's width over the
 * window's. Only the part of the area inside the frame is drawn (`source`, in
 * the frame's pixels), at the place and scale it has in the video (`dest`, in
 * the video's pixels); the rest of the video keeps what was drawn there last.
 * Null when none of the area is in the frame: the video keeps its last picture.
 */
export function cropInFrame(area: Rect, frame: Size, view: Size, video: Size): { source: Rect; dest: Rect } | null {
  const sx = frame.width / Math.max(1, view.width);
  const sy = frame.height / Math.max(1, view.height);
  // The area's edges in the frame's pixels, wherever they are.
  const left = area.x * sx;
  const top = area.y * sy;
  const right = (area.x + area.width) * sx;
  const bottom = (area.y + area.height) * sy;
  const clamp = (n: number, max: number) => Math.min(Math.max(0, Math.round(n)), max);
  const x1 = clamp(left, frame.width);
  const y1 = clamp(top, frame.height);
  const x2 = clamp(right, frame.width);
  const y2 = clamp(bottom, frame.height);
  // Video pixels for each frame pixel of the area.
  const kx = video.width / Math.max(1e-6, right - left);
  const ky = video.height / Math.max(1e-6, bottom - top);
  const dx1 = Math.round((x1 - left) * kx);
  const dy1 = Math.round((y1 - top) * ky);
  const dx2 = Math.round((x2 - left) * kx);
  const dy2 = Math.round((y2 - top) * ky);
  if (x2 <= x1 || y2 <= y1 || dx2 <= dx1 || dy2 <= dy1) return null;
  return { source: { x: x1, y: y1, width: x2 - x1, height: y2 - y1 }, dest: { x: dx1, y: dy1, width: dx2 - dx1, height: dy2 - dy1 } };
}

/** The formats to record in, best first: MP4 (H.264), which the Mac plays, then WebM. */
export const RECORDING_TYPES = ['video/mp4;codecs=avc1.42E01F', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'] as const;

/** The first format this browser records, or null. */
export function recordingType(supported: (type: string) => boolean): string | null {
  return RECORDING_TYPES.find((t) => supported(t)) ?? null;
}

/** The file type without codecs, for the data URL: video/mp4 or video/webm. */
export const fileType = (type: string) => type.split(';')[0]!;
