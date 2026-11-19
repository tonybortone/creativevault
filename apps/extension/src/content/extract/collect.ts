// Fonts and colours used by a part of the page, or by the whole page.

import type { Rect } from '../../shared/messages';
import {
  aggregateFonts,
  buildPalette,
  type ColourSample,
  type FontEntry,
  type FontSample,
  type PaletteEntry,
} from '@creativevault/core';

const MAX_ELEMENTS = 6000;
const MAX_TEXT_NODES = 8000;

/** Less than this much of an element inside, each way, only touches the rectangle. */
const MIN_SHOWN = 1;

interface Box {
  left: number;
  top: number;
  right: number;
  bottom: number;
}
const boxOf = (r: { x: number; y: number; width: number; height: number }): Box => ({ left: r.x, top: r.y, right: r.x + r.width, bottom: r.y + r.height });
const cut = (a: Box, b: Box): Box => ({ left: Math.max(a.left, b.left), top: Math.max(a.top, b.top), right: Math.min(a.right, b.right), bottom: Math.min(a.bottom, b.bottom) });
/** Enough of it shows: more than a touch, and more than a single pixel (a visually hidden label). */
const shows = (b: Box) => b.right - b.left >= MIN_SHOWN && b.bottom - b.top >= MIN_SHOWN && (b.right - b.left) * (b.bottom - b.top) > 1;
const toRect = (b: Box): Rect => ({ x: b.left, y: b.top, width: b.right - b.left, height: b.bottom - b.top });

/** The element above this one, across a shadow root too. */
function parentOf(el: Element): Element | null {
  return el.parentElement ?? ((el.parentNode as ShadowRoot | null)?.host ?? null);
}

/**
 * What of each element shows in the window: its box, cut by every parent
 * that clips it, or nothing at all when it or a parent is hidden. One per
 * collection, so styles and boxes are read once.
 */
class Visibility {
  private readonly styles = new Map<Element, CSSStyleDeclaration>();
  private readonly faded = new Map<Element, boolean>();
  private readonly clips = new Map<Element, Box>();

  constructor(private readonly within?: Rect) {}

  style(el: Element): CSSStyleDeclaration {
    let cs = this.styles.get(el);
    if (!cs) this.styles.set(el, (cs = getComputedStyle(el)));
    return cs;
  }

  /** Nothing of it paints: it or a parent has display none or opacity 0, or keeps its content hidden. */
  private fadedOut(el: Element): boolean {
    const known = this.faded.get(el);
    if (known !== undefined) return known;
    const cs = this.style(el);
    const own = cs.display === 'none' || parseFloat(cs.opacity) === 0 || cs.getPropertyValue('content-visibility') === 'hidden' || hiddenByClip(cs);
    const parent = parentOf(el);
    const out = own || (parent ? this.fadedOut(parent) : false);
    this.faded.set(el, out);
    return out;
  }

  /** A parent's padding box, where it cuts what overflows it. */
  private clipBox(el: Element): Box {
    let b = this.clips.get(el);
    if (!b) {
      const r = el.getBoundingClientRect();
      const left = r.x + (el.clientLeft || 0);
      const top = r.y + (el.clientTop || 0);
      b = { left, top, right: left + (el.clientWidth || r.width), bottom: top + (el.clientHeight || r.height) };
      this.clips.set(el, b);
    }
    return b;
  }

  /**
   * The parents that clip the element: those that hold it (its containing
   * blocks, so a fixed or positioned popover escapes a parent it is not
   * placed in) and hide what overflows them. <html> and <body> clip the
   * window, not the page, so they never count.
   */
  private clipped(el: Element, box: Box): Box {
    const root = el.ownerDocument.documentElement;
    const body = el.ownerDocument.body;
    let mode = this.style(el).position;
    for (let a = parentOf(el); a && a !== root && a !== body; a = parentOf(a)) {
      const cs = this.style(a);
      const holdsFixed = (cs.transform && cs.transform !== 'none') || (cs.filter && cs.filter !== 'none') || /paint|layout|strict|content/.test(cs.getPropertyValue('contain'));
      const holds = mode === 'fixed' ? holdsFixed : mode === 'absolute' ? cs.position !== 'static' || holdsFixed : true;
      if (!holds) continue;
      const overflowX = cs.overflowX || cs.overflow;
      const overflowY = cs.overflowY || cs.overflow;
      const clipX = Boolean(overflowX) && overflowX !== 'visible';
      const clipY = Boolean(overflowY) && overflowY !== 'visible';
      if (clipX || clipY) {
        const c = this.clipBox(a);
        box = cut(box, { left: clipX ? c.left : -Infinity, right: clipX ? c.right : Infinity, top: clipY ? c.top : -Infinity, bottom: clipY ? c.bottom : Infinity });
        if (!shows(box)) return box;
      }
      if (cs.position) mode = cs.position;
    }
    return box;
  }

  /**
   * The part of the element that shows inside the rectangle, or null.
   * Without a rectangle (a Section, the whole page, the Found panel) the
   * whole part counts: content scrolled out of an inner scroll container or
   * waiting in a scroll reveal wrapper is still the page's, so only an
   * element that is itself hidden is left out.
   */
  shown(el: Element): Rect | null {
    const cs = this.style(el);
    if (cs.visibility === 'hidden' || cs.visibility === 'collapse') return null;
    const r = el.getBoundingClientRect();
    if (!(r.width > 0 && r.height > 0)) return null;
    if (!this.within) return cs.display === 'none' || parseFloat(cs.opacity) === 0 ? null : toRect(boxOf(r));
    if (this.fadedOut(el)) return null;
    let box = cut(boxOf(r), boxOf(this.within));
    if (!shows(box)) return null;
    box = this.clipped(el, box);
    return shows(box) ? toRect(box) : null;
  }

  /** Does any line of this text show inside what shows of its element? Always, without a rectangle. */
  textShows(node: Text, inEl: Rect): boolean {
    if (!this.within) return true;
    const range = node.ownerDocument.createRange();
    range.selectNodeContents(node);
    const lines = [...range.getClientRects()];
    range.detach?.();
    // Chrome gives no lines for a text it has not laid out; the element stands in for it.
    if (!lines.length) return true;
    const clip = boxOf(inEl);
    return lines.some((line) => line.width > 0 && line.height > 0 && shows(cut(boxOf(line), clip)));
  }
}

/** A visually hidden label: clipped to nothing. */
function hiddenByClip(cs: CSSStyleDeclaration): boolean {
  const clip = cs.clip ?? '';
  const path = cs.clipPath ?? '';
  return /^rect\(\s*0(px)?[\s,]+0(px)?[\s,]+0(px)?[\s,]+0(px)?\s*\)$/.test(clip) || /^inset\(\s*50%/.test(path);
}

/** Ignores our own overlay. */
function isOurs(el: Element): boolean {
  return el.hasAttribute('data-creativevault');
}

/** within: only text that shows inside this rectangle (an Area), in window coordinates. */
export function fontSamples(root: Element, within?: Rect): FontSample[] {
  const samples: FontSample[] = [];
  const seen = new Map<Element, FontSample>();
  const view = new Visibility(within);
  /** What shows of each element holding text, or null; read once per element. */
  const boxes = new Map<Element, Rect | null>();
  const shownOf = (el: Element) => {
    if (!boxes.has(el)) boxes.set(el, view.shown(el));
    return boxes.get(el)!;
  };
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  let count = 0;
  while (walker.nextNode() && count++ < MAX_TEXT_NODES) {
    const node = walker.currentNode as Text;
    const text = node.data.trim();
    if (!text) continue;
    const el = node.parentElement;
    if (!el || isOurs(el) || el.closest('script,style,noscript,template,[data-creativevault]')) continue;
    const box = shownOf(el);
    if (!box || !view.textShows(node, box)) continue;
    const existing = seen.get(el);
    if (existing) {
      existing.chars += text.length;
      continue;
    }
    const cs = view.style(el);
    const sample: FontSample = {
      family: cs.fontFamily,
      weight: cs.fontWeight,
      size: parseFloat(cs.fontSize) || 16,
      tag: (el.closest('h1,h2,h3,h4,h5,h6,code,pre,kbd,samp,button,a,label,nav,input,select,textarea') ?? el).tagName.toLowerCase(),
      chars: text.length,
    };
    seen.set(el, sample);
    samples.push(sample);
  }
  // Text inputs and buttons keep their text in attributes or shadow trees.
  for (const el of root.querySelectorAll('input:not([type=hidden]),textarea,select,button')) {
    if (seen.has(el) || !shownOf(el)) continue;
    const cs = view.style(el);
    samples.push({ family: cs.fontFamily, weight: cs.fontWeight, size: parseFloat(cs.fontSize) || 16, tag: el.tagName.toLowerCase(), chars: 4 });
  }
  return samples;
}

export function collectFonts(root: Element, within?: Rect): FontEntry[] {
  return aggregateFonts(fontSamples(root, within));
}

function colourValues(value: string): string[] {
  return value.match(/(?:rgba?|hsla?|oklch|oklab|lab|lch|color)\([^()]*\)|#[0-9a-f]{3,8}\b/gi) ?? [];
}

/** within: only what shows inside this rectangle (an Area), weighed by the part inside. */
export function colourSamples(root: Element, within?: Rect): ColourSample[] {
  const samples: ColourSample[] = [];
  const viewportArea = window.innerWidth * window.innerHeight;
  const view = new Visibility(within);
  const elements = [root, ...root.querySelectorAll('*')].slice(0, MAX_ELEMENTS);
  for (const el of elements) {
    if (isOurs(el)) continue;
    const r = view.shown(el);
    if (!r) continue;
    const cs = view.style(el);
    // Big containers would drown everything else, so cap at one screen.
    const area = Math.min(r.width * r.height, viewportArea);

    if (cs.backgroundColor) samples.push({ value: cs.backgroundColor, role: 'background', weight: area });
    if (cs.backgroundImage && cs.backgroundImage !== 'none') {
      const stops = colourValues(cs.backgroundImage);
      for (const stop of stops) samples.push({ value: stop, role: 'fill', weight: area / Math.max(1, stops.length) });
    }

    // Only its own text that shows inside: a line under the area is not its colour.
    let ownText = 0;
    for (const child of el.childNodes) {
      if (child.nodeType !== Node.TEXT_NODE) continue;
      const length = (child.textContent ?? '').trim().length;
      if (length && view.textShows(child as Text, r)) ownText += length;
    }
    if (ownText) {
      const size = parseFloat(cs.fontSize) || 16;
      // Roughly the area the glyphs cover, so a big title outweighs a caption.
      samples.push({ value: cs.color, role: 'text', weight: ownText * size * size * 0.35 });
    }

    const borderWidth = parseFloat(cs.borderTopWidth) + parseFloat(cs.borderBottomWidth) + parseFloat(cs.borderLeftWidth) + parseFloat(cs.borderRightWidth);
    if (borderWidth > 0 && cs.borderTopStyle !== 'none') {
      samples.push({ value: cs.borderTopColor, role: 'border', weight: (r.width + r.height) * 2 * (borderWidth / 4) });
    }

    if (el instanceof SVGElement) {
      for (const [prop, role] of [
        ['fill', 'fill'],
        ['stroke', 'accent'],
      ] as const) {
        const v = cs.getPropertyValue(prop);
        if (v && v !== 'none' && !v.startsWith('url(')) samples.push({ value: v, role, weight: Math.max(area * 0.3, 64) });
      }
    }
  }
  return samples;
}

export function collectColours(root: Element, max = 12, within?: Rect): PaletteEntry[] {
  return buildPalette(colourSamples(root, within), { max });
}
