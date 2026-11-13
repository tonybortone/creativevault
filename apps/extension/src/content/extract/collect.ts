// Fonts and colours used by a part of the page, or by the whole page.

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

function visible(el: Element, cs: CSSStyleDeclaration): boolean {
  if (cs.display === 'none' || cs.visibility === 'hidden' || cs.visibility === 'collapse') return false;
  if (parseFloat(cs.opacity) === 0) return false;
  const r = el.getBoundingClientRect();
  return r.width > 0 && r.height > 0;
}

/** Ignores our own overlay. */
function isOurs(el: Element): boolean {
  return el.hasAttribute('data-creativevault');
}

export function fontSamples(root: Element): FontSample[] {
  const samples: FontSample[] = [];
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  const seen = new Map<Element, FontSample>();
  let count = 0;
  while (walker.nextNode() && count++ < MAX_TEXT_NODES) {
    const node = walker.currentNode as Text;
    const text = node.data.trim();
    if (!text) continue;
    const el = node.parentElement;
    if (!el || isOurs(el) || el.closest('script,style,noscript,template,[data-creativevault]')) continue;
    const existing = seen.get(el);
    if (existing) {
      existing.chars += text.length;
      continue;
    }
    const cs = getComputedStyle(el);
    if (!visible(el, cs)) continue;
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
    if (seen.has(el)) continue;
    const cs = getComputedStyle(el);
    if (!visible(el, cs)) continue;
    samples.push({ family: cs.fontFamily, weight: cs.fontWeight, size: parseFloat(cs.fontSize) || 16, tag: el.tagName.toLowerCase(), chars: 4 });
  }
  return samples;
}

export function collectFonts(root: Element): FontEntry[] {
  return aggregateFonts(fontSamples(root));
}

function colourValues(value: string): string[] {
  return value.match(/(?:rgba?|hsla?|oklch|oklab|lab|lch|color)\([^()]*\)|#[0-9a-f]{3,8}\b/gi) ?? [];
}

export function colourSamples(root: Element): ColourSample[] {
  const samples: ColourSample[] = [];
  const viewportArea = window.innerWidth * window.innerHeight;
  const elements = [root, ...root.querySelectorAll('*')].slice(0, MAX_ELEMENTS);
  for (const el of elements) {
    if (isOurs(el)) continue;
    const cs = getComputedStyle(el);
    if (!visible(el, cs)) continue;
    const r = el.getBoundingClientRect();
    // Big containers would drown everything else, so cap at one screen.
    const area = Math.min(r.width * r.height, viewportArea);

    if (cs.backgroundColor) samples.push({ value: cs.backgroundColor, role: 'background', weight: area });
    if (cs.backgroundImage && cs.backgroundImage !== 'none') {
      const stops = colourValues(cs.backgroundImage);
      for (const stop of stops) samples.push({ value: stop, role: 'fill', weight: area / Math.max(1, stops.length) });
    }

    let ownText = 0;
    for (const child of el.childNodes) if (child.nodeType === Node.TEXT_NODE) ownText += (child.textContent ?? '').trim().length;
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

export function collectColours(root: Element, max = 12): PaletteEntry[] {
  return buildPalette(colourSamples(root), { max });
}
