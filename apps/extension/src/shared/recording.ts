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

/**
 * Where the area is in one frame of the tab, in the frame's pixels. The
 * frame shows the window (its CSS size is `view`), so the area scales by the
 * frame's width over the window's; it is kept inside the frame.
 */
export function cropInFrame(area: Rect, frame: { width: number; height: number }, view: { width: number; height: number }): Rect {
  const sx = frame.width / Math.max(1, view.width);
  const sy = frame.height / Math.max(1, view.height);
  const x = Math.min(Math.max(0, Math.round(area.x * sx)), frame.width - 1);
  const y = Math.min(Math.max(0, Math.round(area.y * sy)), frame.height - 1);
  return { x, y, width: Math.max(1, Math.min(Math.round(area.width * sx), frame.width - x)), height: Math.max(1, Math.min(Math.round(area.height * sy), frame.height - y)) };
}

/** The formats to record in, best first: MP4 (H.264), which the Mac plays, then WebM. */
export const RECORDING_TYPES = ['video/mp4;codecs=avc1.42E01F', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'] as const;

/** The first format this browser records, or null. */
export function recordingType(supported: (type: string) => boolean): string | null {
  return RECORDING_TYPES.find((t) => supported(t)) ?? null;
}

/** The file type without codecs, for the data URL: video/mp4 or video/webm. */
export const fileType = (type: string) => type.split(';')[0]!;
