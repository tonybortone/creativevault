// The pictures next to a prompt, offered as its results (save-kinds 3.4).

import { decodedBytes } from '@creativevault/core';
import type { Measure } from './selection';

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
