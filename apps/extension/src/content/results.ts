// The pictures next to a prompt, offered as its results (save-kinds 3.4).

import { decodedBytes } from '@creativevault/core';
import type { Measure } from './selection';
import { thumbSize } from '../shared/thumb';

/** A result is drawn at least this big, in CSS pixels. */
const MIN_SIZE = 120;
/** How far up from the selection to look. */
const LEVELS = 5;
/** More pictures than this around the prompt means a gallery, not its results. */
const MAX_OFFERED = 4;

/**
 * The pictures a prompt made, as the page shows them next to it: from the
 * selection, up to five ancestors, the first one that holds 1 to 4 visible
 * pictures of 120 by 120 or more with a web or data source. None when the
 * nearest such ancestor holds more (a gallery page).
 */
export function picturesNear(anchor: Element, measure: Measure = (t) => t.getBoundingClientRect()): HTMLImageElement[] {
  let e: Element | null = anchor;
  for (let i = 0; e && i <= LEVELS; i++, e = e.parentElement) {
    const pictures = [...e.querySelectorAll('img')].filter((img) => {
      if (img.closest('[data-creativevault]')) return false;
      const src = img.currentSrc || img.src;
      if (!/^(https?:|data:image\/)/i.test(src)) return false;
      const r = measure(img);
      return r.width >= MIN_SIZE && r.height >= MIN_SIZE;
    });
    if (pictures.length > MAX_OFFERED) return [];
    if (pictures.length) return pictures;
  }
  return [];
}

function drawSmall(img: HTMLImageElement): string {
  const size = thumbSize(img.naturalWidth, img.naturalHeight);
  const canvas = document.createElement('canvas');
  canvas.width = size.width;
  canvas.height = size.height;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('No canvas');
  ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
  return canvas.toDataURL('image/png');
}

/**
 * The thumbnail Save to shows for a result, made so the page asks for nothing again (that
 * request would carry the site's cookies). src: the picture drawn small from the page's own
 * copy. fetch: a picture the page may not read (from another site, without CORS), whose
 * thumbnail the background makes from a copy it fetches without cookies. Null when the picture
 * has not loaded.
 */
export type Thumb = { src: string } | { fetch: string };

export function pictureThumb(img: HTMLImageElement, draw: (img: HTMLImageElement) => string = drawSmall): Thumb | null {
  if (!img.complete || !img.naturalWidth || !img.naturalHeight) return null;
  try {
    return { src: draw(img) };
  } catch {
    const url = img.currentSrc || img.src;
    return url ? { fetch: url } : null;
  }
}

/** Keeps results in order while they fit the budget (decoded bytes); the rest are dropped. */
export function fitResults(dataUrls: string[], budget: number): { kept: string[]; dropped: number } {
  const kept: string[] = [];
  let used = 0;
  for (const url of dataUrls) {
    const bytes = decodedBytes(url);
    if (used + bytes > budget) continue;
    kept.push(url);
    used += bytes;
  }
  return { kept, dropped: dataUrls.length - kept.length };
}
