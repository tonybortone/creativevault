// The thumbnails Save to shows for a prompt's results, at 40 by 40: drawn small in the page from
// its own picture, or in the background from a copy it fetched without cookies.

/** The thumbnail's long side, in pixels. */
export const THUMB_SIDE = 96;

/** The size a picture is drawn at for its thumbnail: THUMB_SIDE on its long side at most, never larger than it is. */
export function thumbSize(width: number, height: number): { width: number; height: number } {
  const scale = Math.min(1, THUMB_SIDE / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}
