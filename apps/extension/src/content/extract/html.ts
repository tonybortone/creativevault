// Clean copy of a page element: no scripts, no event handlers, no secrets,
// absolute URLs without secret query parameters. Returns the clone plus a map from each original element to
// its clone, so the CSS step can tag elements when it needs to.

import { scrubUrl, secretAttributeName, secretValue } from '@creativevault/core';

/** Lazy loading attributes that hold an image or link address. */
const LAZY_URL_ATTRS = /^(data-(src|lazy-?src|original|lazy|bg|background(-image)?|image|img|poster|href|url|full|large|hi-?res|zoom(-src)?)|longdesc)$/i;
const LOOKS_LIKE_PATH = /^\s*((https?:)?\/\/|\/|\.\.?\/)|\.(jpe?g|png|webp|avif|gif|svg)(\?|#|$)/i;

/**
 * Hidden text the cleaner leaves out. 'page': anything that does not render
 * (display none, visibility hidden, the hidden attribute). 'machine': only
 * text hidden from eyes and from screen readers at once, which is there for
 * machines (and is how instructions get planted for AI); hidden menus stay,
 * they are part of the design.
 */
export type HiddenText = 'page' | 'machine';

/** Hidden by the usual "visually hidden" patterns, from computed styles alone. */
function visuallyHidden(cs: CSSStyleDeclaration): boolean {
  if (/rect\(0(px)?,? 0(px)?,? 0(px)?,? 0(px)?\)/.test(cs.clip) || /inset\(50%\)/.test(cs.clipPath)) return true;
  const tiny = (v: string) => parseFloat(v) <= 1;
  return cs.position === 'absolute' && cs.overflow === 'hidden' && tiny(cs.width) && tiny(cs.height);
}

function hiddenText(el: Element, mode: HiddenText): boolean {
  if (el === el.ownerDocument.documentElement || el === el.ownerDocument.body) return false;
  const cs = getComputedStyle(el);
  if (mode === 'page') return el.hasAttribute('hidden') || cs.display === 'none' || cs.visibility === 'hidden';
  // Closed menus are often aria-hidden with display none; they stay.
  return el.getAttribute('aria-hidden') === 'true' && visuallyHidden(cs);
}

const DROP_TAGS = new Set(['SCRIPT', 'NOSCRIPT', 'TEMPLATE', 'STYLE', 'BASE', 'META', 'OBJECT', 'EMBED', 'APPLET']);
const URL_ATTRS = ['src', 'href', 'poster', 'action', 'formaction', 'cite', 'background', 'xlink:href', 'data'];
const SAFE_INPUT_VALUE = new Set(['button', 'submit', 'reset', 'checkbox', 'radio', 'color', 'range']);
const MAX_CANVAS_DATA_URL = 600_000;

export interface CleanCopy {
  clone: Element;
  /** Original element to its clone, for every element kept. */
  pairs: Map<Element, Element>;
  stats: { elements: number; removed: number };
}

export function absoluteUrl(value: string, base: string): string {
  const v = value.trim();
  if (!v || v.startsWith('#') || /^(data|blob|mailto|tel):/i.test(v)) return v;
  if (/^\s*javascript:/i.test(v)) return '#';
  try {
    return scrubUrl(new URL(v, base).href);
  } catch {
    return v;
  }
}

export function absoluteSrcset(value: string, base: string): string {
  return value
    .split(',')
    .map((part) => {
      const bits = part.trim().split(/\s+/);
      if (!bits[0]) return '';
      bits[0] = absoluteUrl(bits[0], base);
      return bits.join(' ');
    })
    .filter(Boolean)
    .join(', ');
}

/** Rewrites url(...) references inside CSS text to absolute URLs. */
export function absoluteCssUrls(css: string, base: string): string {
  return css.replace(/url\(\s*(['"]?)([^'")]+)\1\s*\)/gi, (_m, q: string, url: string) => {
    return `url(${q || '"'}${absoluteUrl(url, base)}${q || '"'})`;
  });
}

function cleanAttributes(original: Element, clone: Element, base: string) {
  for (const attr of [...clone.attributes]) {
    const name = attr.name.toLowerCase();
    if (name.startsWith('on') || name === 'nonce' || name === 'integrity' || name === 'srcdoc' || name === 'autofocus') {
      clone.removeAttribute(attr.name);
      continue;
    }
    if (URL_ATTRS.includes(name)) clone.setAttribute(attr.name, absoluteUrl(attr.value, base));
    else if (name.endsWith('srcset')) clone.setAttribute(attr.name, absoluteSrcset(attr.value, base));
    else if (name === 'style') clone.setAttribute('style', absoluteCssUrls(attr.value, base));
    else if (attr.value.trim().toLowerCase().startsWith('javascript:')) clone.setAttribute(attr.name, '#');
    // Lazy loading and other addresses get the same scrubbing as src and href.
    else if (name === 'ping') clone.setAttribute(attr.name, attr.value.split(/\s+/).filter(Boolean).map((u) => absoluteUrl(u, base)).join(' '));
    else if ((LAZY_URL_ATTRS.test(name) && LOOKS_LIKE_PATH.test(attr.value)) || /^\s*(https?:)?\/\//i.test(attr.value)) clone.setAttribute(attr.name, absoluteUrl(attr.value, base));
    else if (/url\(/i.test(attr.value)) clone.setAttribute(attr.name, absoluteCssUrls(attr.value, base));
    else if (name.startsWith('data-') && (secretAttributeName(name) || secretValue(attr.value))) clone.setAttribute(attr.name, '');
  }

  const tag = original.tagName;
  if (tag === 'INPUT') {
    const type = (original.getAttribute('type') ?? 'text').toLowerCase();
    // Never keep typed values, tokens or passwords.
    if (!SAFE_INPUT_VALUE.has(type)) clone.removeAttribute('value');
    if (type === 'hidden') clone.setAttribute('value', '');
  }
  if (tag === 'TEXTAREA') clone.textContent = '';
  if (tag === 'IMG') {
    const img = original as HTMLImageElement;
    // Lazy loaders often leave a placeholder in src; the browser knows the real one.
    if (img.currentSrc) clone.setAttribute('src', absoluteUrl(img.currentSrc, base));
    clone.removeAttribute('loading');
  }
  if (tag === 'FORM') clone.removeAttribute('action');
}

function canvasToImage(original: HTMLCanvasElement, clone: Element): Element {
  try {
    const url = original.toDataURL('image/png');
    if (url.length > MAX_CANVAS_DATA_URL) return clone;
    const img = clone.ownerDocument.createElement('img');
    img.setAttribute('src', url);
    img.setAttribute('width', String(original.width));
    img.setAttribute('height', String(original.height));
    for (const a of ['class', 'id', 'style']) {
      const v = original.getAttribute(a);
      if (v) img.setAttribute(a, v);
    }
    img.setAttribute('alt', '');
    return img;
  } catch {
    return clone; // tainted canvas, keep the empty element
  }
}

export function cleanCopy(root: Element, base: string = document.baseURI, hidden: HiddenText = 'machine'): CleanCopy {
  const pairs = new Map<Element, Element>();
  let removed = 0;

  const copy = (original: Element): Element | null => {
    if (DROP_TAGS.has(original.tagName)) {
      removed++;
      return null;
    }
    if (original.tagName === 'LINK') {
      removed++;
      return null;
    }
    let clone = original.cloneNode(false) as Element;
    cleanAttributes(original, clone, base);
    if (original.tagName === 'CANVAS') clone = canvasToImage(original as HTMLCanvasElement, clone);
    pairs.set(original, clone);
    if (original.tagName === 'TEXTAREA') return clone;
    // Hidden text stays out; the element stays, so the layout and selectors do.
    if (hiddenText(original, hidden)) return clone;
    for (const child of original.childNodes) {
      if (child.nodeType === Node.ELEMENT_NODE) {
        const c = copy(child as Element);
        if (c) clone.appendChild(c);
      } else if (child.nodeType === Node.TEXT_NODE) {
        clone.appendChild(child.cloneNode(false));
      }
      // Comments and processing instructions are dropped.
    }
    return clone;
  };

  const clone = copy(root) ?? root.ownerDocument.createElement('div');
  return { clone, pairs, stats: { elements: pairs.size, removed } };
}

const KEEP_SCAFFOLD_ATTRS = /^(id|class|lang|dir|role|data-theme|data-mode|data-color-scheme|data-color-mode)$/i;

/** A shallow copy of an ancestor: tag, id, class and theme attributes only. */
function shallow(el: Element, doc: Document): Element {
  const copy = doc.createElement(el.tagName.toLowerCase());
  for (const attr of el.attributes) if (KEEP_SCAFFOLD_ATTRS.test(attr.name)) copy.setAttribute(attr.name, attr.value);
  return copy;
}

export function ancestorsOf(el: Element): Element[] {
  const list: Element[] = [];
  let p = el.parentElement;
  while (p) {
    list.unshift(p);
    p = p.parentElement;
  }
  return list; // html, body, ..., parent
}

function escapeHtml(text: string): string {
  return text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
}

/**
 * A full HTML document around the captured element. Ancestors are kept as
 * empty wrappers with their classes, so selectors like `.dark .card` and
 * theme attributes on <html> still apply.
 */
export function buildDocument(input: {
  clone: Element;
  ancestors: Element[];
  title: string;
  source: string;
}): string {
  const doc = document.implementation.createHTMLDocument('');
  const [htmlEl, bodyEl, ...between] = input.ancestors;
  const html = doc.documentElement;
  const body = doc.body;
  if (htmlEl) for (const attr of htmlEl.attributes) if (KEEP_SCAFFOLD_ATTRS.test(attr.name)) html.setAttribute(attr.name, attr.value);
  if (bodyEl && bodyEl.tagName === 'BODY') {
    for (const attr of bodyEl.attributes) if (KEEP_SCAFFOLD_ATTRS.test(attr.name)) body.setAttribute(attr.name, attr.value);
  } else if (bodyEl) between.unshift(bodyEl);

  let parent: Element = body;
  for (const ancestor of between) {
    const wrapper = shallow(ancestor, doc);
    parent.appendChild(wrapper);
    parent = wrapper;
  }
  parent.appendChild(doc.importNode(input.clone, true));

  const htmlAttrs = [...html.attributes].map((a) => ` ${a.name}="${escapeHtml(a.value)}"`).join('');
  const bodyAttrs = [...body.attributes].map((a) => ` ${a.name}="${escapeHtml(a.value)}"`).join('');
  return [
    '<!doctype html>',
    `<html${htmlAttrs}>`,
    '<head>',
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    `<title>${escapeHtml(input.title)}</title>`,
    `<!-- Saved with CreativeVault from ${escapeHtml(input.source)} -->`,
    '<link rel="stylesheet" href="styles.css">',
    '</head>',
    `<body${bodyAttrs}>`,
    body.innerHTML,
    '</body>',
    '</html>',
    '',
  ].join('\n');
}
