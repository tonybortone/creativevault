// Crop and scale rules for previews. The Mac app shows every save as a card:
// a neutral canvas with the preview inside, like an artboard. So a preview
// is the element alone, cropped to its border box plus its box shadow, and
// sharp: captured at the device pixel ratio, at most 2400 px on the long side.

import type { Rect } from './messages';

/** Longest side of preview.webp, in image pixels. */
export const PREVIEW_MAX_SIDE = 2400;
/** WebP quality for previews: high, they are what the user sees first. */
export const PREVIEW_QUALITY = 0.92;
/** Icons are vectors: render them big enough to fill a card. */
export const ICON_MIN_SIDE = 512;

export interface Insets {
  top: number;
  right: number;
  bottom: number;
  left: number;
}

export const NO_INSETS: Insets = { top: 0, right: 0, bottom: 0, left: 0 };

/** Splits a computed box-shadow list on commas outside rgb(...) and similar. */
function splitShadows(value: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let start = 0;
  for (let i = 0; i < value.length; i++) {
    const c = value[i];
    if (c === '(') depth++;
    else if (c === ')') depth--;
    else if (c === ',' && depth === 0) {
      out.push(value.slice(start, i));
      start = i + 1;
    }
  }
  out.push(value.slice(start));
  return out.map((s) => s.trim()).filter(Boolean);
}

/**
 * How far the outer box shadows reach past the border box, in CSS pixels.
 * Takes the computed value, for example "rgba(0, 0, 0, 0.1) 0px 4px 12px 0px".
 * Each shadow reaches its blur radius plus its spread past its offset box.
 * Inset shadows stay inside and add nothing.
 */
export function shadowExtents(boxShadow: string | null | undefined): Insets {
  const out = { ...NO_INSETS };
  if (!boxShadow || boxShadow === 'none') return out;
  for (const shadow of splitShadows(boxShadow)) {
    if (/\binset\b/.test(shadow)) continue;
    const lengths = shadow
      .replace(/[a-z-]+\([^)]*\)/gi, ' ')
      .match(/-?\d*\.?\d+(?:px)?/g)
      ?.map((n) => Number.parseFloat(n))
      .filter((n) => Number.isFinite(n));
    if (!lengths || lengths.length < 2) continue;
    const [x = 0, y = 0, blur = 0, spread = 0] = lengths;
    const reach = Math.max(0, blur) + spread;
    out.left = Math.max(out.left, reach - x);
    out.right = Math.max(out.right, reach + x);
    out.top = Math.max(out.top, reach - y);
    out.bottom = Math.max(out.bottom, reach + y);
  }
  for (const k of ['top', 'right', 'bottom', 'left'] as const) out[k] = Math.ceil(Math.max(0, out[k]));
  return out;
}

/** True when two rectangles share at least one pixel of area. */
export function overlaps(a: Rect, b: Rect): boolean {
  return a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0 && a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}

/** The border box grown by the shadow reach. */
export function expandRect(rect: Rect, by: Insets): Rect {
  return { x: rect.x - by.left, y: rect.y - by.top, width: rect.width + by.left + by.right, height: rect.height + by.top + by.bottom };
}

/**
 * The same reach on opposite sides, the larger of the two, so the element
 * sits in the middle of its preview even under an offset shadow.
 */
export function symmetric(i: Insets): Insets {
  const h = Math.max(i.left, i.right);
  const v = Math.max(i.top, i.bottom);
  return { top: v, right: h, bottom: v, left: h };
}

/**
 * The crop for an element in the window: its border box plus an even margin
 * for the shadow, cut to the window, and where the window cuts one side, the
 * opposite side is cut as much, so the element stays centred in the file.
 */
export function centredClip(box: Rect, pad: Insets, view: { width: number; height: number }): Rect {
  const p = symmetric(pad);
  const room = (start: number, size: number, limit: number, margin: number) =>
    Math.max(0, Math.min(margin, start, limit - (start + size)));
  const mx = room(box.x, box.width, view.width, p.left);
  const my = room(box.y, box.height, view.height, p.top);
  const x = Math.max(0, box.x - mx);
  const y = Math.max(0, box.y - my);
  const x2 = Math.min(view.width, box.x + box.width + mx);
  const y2 = Math.min(view.height, box.y + box.height + my);
  return { x, y, width: Math.max(1, x2 - x), height: Math.max(1, y2 - y) };
}

/**
 * The clip of a part taller than the window for Chrome's full size capture
 * (Page.captureScreenshot with captureBeyondViewport), in page coordinates:
 * CSS pixels from the top left of the document. Across, the same centred cut
 * as a part that fits, so it stops at the page's edges; down, the whole part
 * with its shadow, from the top of the document at most, cut at maxHeight.
 */
export function pageClip(box: Rect, pad: Insets, scroll: { x: number; y: number }, view: { width: number; height: number }, maxHeight: number): Rect {
  const across = centredClip(box, pad, view);
  const p = symmetric(pad);
  const top = box.y - p.top + scroll.y;
  const y = Math.max(0, top);
  const height = Math.max(1, Math.min(box.height + p.top + p.bottom - (y - top), maxHeight));
  return { x: across.x + scroll.x, y, width: across.width, height };
}

/**
 * A rect in CSS pixels as the DevTools protocol takes it: device independent
 * pixels, which browser zoom makes larger (125 % zoom: 1 CSS px is 1.25).
 */
export function scaleRect(r: Rect, zoom: number): Rect {
  const z = zoom > 0 ? zoom : 1;
  return { x: r.x * z, y: r.y * z, width: r.width * z, height: r.height * z };
}

/**
 * The scale to ask Chrome for: its capture comes at the device pixel ratio
 * times this, so 1 unless a side would pass maxSide image pixels. The clip is
 * in CSS pixels and dpr is the page's own ratio, browser zoom included.
 */
export function captureScale(clip: Rect, dpr: number, maxSide: number): number {
  const d = dpr > 0 ? dpr : 1;
  return Math.min(1, maxSide / (clip.width * d), maxSide / (clip.height * d));
}

/** True when nothing paints outside the border box. */
export const noInsets = (i: Insets) => i.top === 0 && i.right === 0 && i.bottom === 0 && i.left === 0;

/**
 * Corner radii in CSS pixels, top left, top right, bottom right, bottom left,
 * from computed values such as "12px", "8px 4px" (elliptical, the first is
 * used) or "50%". Never more than half the shorter side.
 */
export function cornerRadii(values: [string, string, string, string], width: number, height: number): [number, number, number, number] {
  const limit = Math.min(width, height) / 2;
  return values.map((v) => {
    const first = (v ?? '').trim().split(/\s+/)[0] ?? '';
    const n = Number.parseFloat(first);
    if (!Number.isFinite(n) || n <= 0) return 0;
    const px = first.endsWith('%') ? (n / 100) * Math.min(width, height) : n;
    return Math.min(px, limit);
  }) as [number, number, number, number];
}

/** Size of a preview for an image of this size: the same, or scaled down to fit the long side. */
export function previewSize(width: number, height: number, maxSide: number = PREVIEW_MAX_SIDE): { width: number; height: number; scale: number } {
  const long = Math.max(width, height);
  const scale = long > maxSide ? maxSide / long : 1;
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)), scale };
}

/**
 * Pixel size to render a vector icon at: at least twice its size on the
 * page, at least ICON_MIN_SIDE on the long side, never more than the preview limit.
 */
export function iconRenderSize(width: number, height: number): { width: number; height: number } {
  const long = Math.max(1, width, height);
  const scale = Math.min(PREVIEW_MAX_SIDE / long, Math.max(2, ICON_MIN_SIDE / long));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

/** srcset candidates, parsed the way the HTML spec does, so URLs with commas survive. */
export function parseSrcset(srcset: string): { url: string; descriptor: string }[] {
  const out: { url: string; descriptor: string }[] = [];
  let i = 0;
  const n = srcset.length;
  while (i < n) {
    while (i < n && /[\s,]/.test(srcset[i]!)) i++;
    if (i >= n) break;
    let url = '';
    while (i < n && !/\s/.test(srcset[i]!)) url += srcset[i++];
    let descriptor = '';
    if (url.endsWith(',')) url = url.replace(/,+$/, '');
    else {
      let depth = 0;
      while (i < n) {
        const c = srcset[i]!;
        if (c === '(') depth++;
        else if (c === ')') depth--;
        else if (c === ',' && depth <= 0) break;
        descriptor += c;
        i++;
      }
    }
    if (url) out.push({ url, descriptor: descriptor.trim() });
  }
  return out;
}

/** The best candidate in a srcset: the widest w descriptor, else the highest density. */
export function bestSrcsetCandidate(srcset: string | null | undefined): string | null {
  if (!srcset?.trim()) return null;
  let best: { url: string; score: number } | null = null;
  for (const { url, descriptor } of parseSrcset(srcset)) {
    const m = (descriptor || '1x').match(/^(\d+(?:\.\d+)?)([wx])$/);
    // w descriptors beat density ones: a width is a real pixel count.
    const score = m ? (m[2] === 'w' ? 1_000_000 + Number(m[1]) : Number(m[1])) : 1;
    if (!best || score > best.score) best = { url, score };
  }
  return best?.url ?? null;
}
