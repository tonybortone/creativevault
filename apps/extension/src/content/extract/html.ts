// Clean copy of a page element: no scripts, no event handlers, no secrets,
// absolute URLs without secret query parameters. Returns the clone plus a map from each original element to
// its clone, so the CSS step can tag elements when it needs to.

import { scrubUrl, secretAttributeName, secretParam, secretValue } from '@creativevault/core';
import { tokenizeCss, type CssToken } from './cssTokens';

/** Lazy loading attributes that hold an image or link address. */
const LAZY_URL_ATTRS = /^(data-(src|lazy-?src|original|lazy|bg|background(-image)?|image|img|poster|href|url|full|large|hi-?res|zoom(-src)?)|longdesc)$/i;
/** A value that starts as an address (/img/a.jpg?crop=url(face) is one, not CSS). */
const ADDRESS_START = /^((https?:)?\/\/|\.{0,2}\/)/i;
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

const XHTML_NS = 'http://www.w3.org/1999/xhtml';
const SVG_NS = 'http://www.w3.org/2000/svg';
const XLINK_NS = 'http://www.w3.org/1999/xlink';
const XML_NS = 'http://www.w3.org/XML/1998/namespace';
const XMLNS_NS = 'http://www.w3.org/2000/xmlns/';
const DROP_TAGS = new Set(['SCRIPT', 'NOSCRIPT', 'TEMPLATE', 'STYLE', 'BASE', 'META', 'OBJECT', 'EMBED', 'APPLET', 'NOEMBED', 'NOFRAMES']);
/**
 * Elements an HTML parser reads as plain text up to their end tag, whatever their case. Saved
 * with an element inside, an attribute value holding that end tag would close them early and
 * whatever follows would be live markup in the saved file, so their copies hold text at most.
 */
const TEXT_ONLY = new Set(['TITLE', 'XMP', 'PLAINTEXT']);
/** An iframe's text is written out unescaped and a textarea's is what was typed: their copies hold nothing. */
const EMPTY = new Set(['IFRAME', 'TEXTAREA']);
const URL_ATTRS = ['src', 'href', 'poster', 'action', 'formaction', 'cite', 'background', 'xlink:href', 'data'];
/** Attribute names the copy keeps: plain letters, digits and _ . : - (an attribute saved under any other is left out). */
const PLAIN_NAME = /^[a-z_:][-a-z0-9_.:]*$/;
/** Attributes that hold text for people, never followed as an address. */
const TEXT_ATTRS = /^(alt|title|placeholder|label|abbr|summary|aria-[a-z0-9-]+)$/;
const SAFE_INPUT_VALUE = new Set(['button', 'submit', 'reset', 'checkbox', 'radio', 'color', 'range']);
const MAX_CANVAS_DATA_URL = 600_000;

export interface CleanCopy {
  clone: Element;
  /** Original element to its clone, for every element kept. */
  pairs: Map<Element, Element>;
  stats: { elements: number; removed: number };
}

/**
 * A document with no window: elements copied into it load nothing (no picture, video or
 * stylesheet), and the page's own scripts and custom elements do not run on them.
 */
export function quietDocument(): Document {
  return document.implementation.createHTMLDocument('');
}

/**
 * An address that runs script. The browser's URL parser drops tabs and line breaks anywhere and
 * control characters or spaces in front, so java&#9;script: is one too.
 */
function scriptUrl(value: string): boolean {
  return /^(javascript|vbscript):/i.test(value.replace(/[\t\n\r]/g, '').replace(/^[\u0000- ]+/, ''));
}

export function absoluteUrl(value: string, base: string): string {
  const v = value.trim();
  if (scriptUrl(v)) return '#';
  if (!v || v.startsWith('#') || /^(data|blob|mailto|tel):/i.test(v)) return v;
  try {
    const url = new URL(v, base);
    if (url.protocol === 'javascript:' || url.protocol === 'vbscript:') return '#';
    return scrubUrl(url.href);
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

/**
 * An address as a CSS string in quote q. The quote is percent encoded (a quote in the page's own
 * path would end the string); a backslash or a line break, which only an address that is not
 * parsed as a URL can hold, is escaped as CSS reads it back.
 */
function inQuotes(url: string, q: string): string {
  const escaped = url.replace(/[\\\n\r\f]/g, (c) => (c === '\\' ? '\\\\' : `\\${c.charCodeAt(0).toString(16)} `));
  return q + escaped.replaceAll(q, q === '"' ? '%22' : '%27') + q;
}

/**
 * Whether a CSS string, read as an address the way the URL parser reads it (tabs and line breaks
 * dropped, spaces and controls around it trimmed), has a secret parameter: image-set(var(--x))
 * loads one from a custom property. Any text can be an address, so text with a secret in it
 * ("see /a.png?token=S") loses it too; text without one ("C#=sharp", JSON) stays.
 */
function secretAddress(text: string, base: string): string | null {
  if (!/[?#]/.test(text)) return null;
  const v = text.replace(/[\t\n\r]/g, '');
  let a = 0;
  let b = v.length;
  while (a < b && v.charCodeAt(a) <= 0x20) a++;
  while (b > a && v.charCodeAt(b - 1) <= 0x20) b--;
  try {
    const address = v.slice(a, b);
    const url = new URL(address, base);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return null;
    // A fragment counts only with "=" in it, as scrubUrl reads it; a name with a space in it is
    // words ("Forgot? Password help"), not a parameter a server reads.
    const names = [...url.searchParams.keys(), ...(url.hash.includes('=') ? new URLSearchParams(url.hash.slice(1)).keys() : [])];
    return names.some((n) => !/\s/.test(n) && secretParam(n)) ? address : null;
  } catch {
    return null;
  }
}

const IMAGE_SET = /^(-webkit-)?image-set$/i;
const CLOSERS: Record<string, string> = { '(': ')', '[': ']', '{': '}' };

/**
 * Rewrites the addresses in CSS text to absolute URLs without their secrets: each url(...), and the
 * strings image-set("a.png" 1x, "b.png" 2x) takes as addresses. Any other string that reads as an
 * address with a secret loses it as well, except in an attribute selector ([href*="?token="]),
 * which it would change. Read token by token as Chrome reads CSS, so a comment, a string or a
 * broken url( that only mentions an address stays as it is, and an escaped url( is still one.
 */
export function absoluteCssUrls(css: string, base: string): string {
  const tokens = tokenizeCss(css);
  // Open blocks and functions: what closes each, whether it is image-set(, and whether the next
  // token there starts one of its choices.
  const open: { closer: string; imageSet: boolean; choice: boolean }[] = [];
  let squares = 0; // open [ ] blocks, where strings are attribute selector values
  const push = (closer: string, imageSet = false) => {
    open.push({ closer, imageSet, choice: imageSet });
    if (closer === ']') squares++;
  };
  const isFiller = (t: CssToken | undefined) => t?.type === 'whitespace' || t?.type === 'comment';
  let out = '';
  for (let k = 0; k < tokens.length; k++) {
    const t = tokens[k]!;
    const top = open[open.length - 1];
    const raw = css.slice(t.start, t.end);
    if (isFiller(t)) {
      out += raw;
      continue;
    }
    const choice = !!top?.imageSet && top.choice;
    if (top && t.type !== ',') top.choice = false;
    if (t.type === 'url') {
      out += t.value ? `url(${inQuotes(absoluteUrl(t.value, base), '"')})` : raw;
    } else if (t.type === 'function' && t.value.toLowerCase() === 'url') {
      // url("a.png"), maybe with request modifiers after the string: the string is the address.
      out += raw;
      push(')');
      let a = k + 1;
      while (isFiller(tokens[a])) out += css.slice(tokens[a]!.start, tokens[a]!.end), a++;
      const string = tokens[a];
      if (string?.type === 'string') {
        out += inQuotes(absoluteUrl(string.value, base), css[string.start]!);
        k = a;
      } else k = a - 1;
    } else if (t.type === 'function') {
      out += raw;
      push(')', IMAGE_SET.test(t.value));
    } else if (t.type === '(' || t.type === '[' || t.type === '{') {
      out += raw;
      push(CLOSERS[t.type]!);
    } else if (t.type === ')' || t.type === ']' || t.type === '}') {
      out += raw;
      // A closer that does not match the open block is an ordinary token inside it.
      if (top?.closer === t.type) {
        open.pop();
        if (t.type === ']') squares--;
      }
    } else if (t.type === ',') {
      out += raw;
      if (top?.imageSet) top.choice = true;
    } else if (t.type === 'string') {
      const quote = css[t.start]!;
      const address = choice ? t.value : squares > 0 ? null : secretAddress(t.value, base);
      out += address === null ? raw : inQuotes(absoluteUrl(address, base), quote);
    } else {
      out += raw;
    }
  }
  return out;
}

/**
 * Gives an HTML element's attributes the lower case names an HTML page has. A page served as XHTML
 * keeps their case (Action, onMouseOver), and in the copy's HTML document setAttribute and
 * removeAttribute only find lower case names, so those would pass the cleaning untouched. On a
 * clash the one already in lower case stays; either way it is cleaned like the rest.
 */
function lowerAttributeNames(clone: Element) {
  for (const attr of [...clone.attributes]) {
    const lower = attr.name.toLowerCase();
    if (attr.namespaceURI !== null || lower === attr.name) continue;
    const value = attr.value;
    // By namespace and local name: the one removal that keeps the name's case.
    clone.removeAttributeNS(null, attr.localName);
    try {
      if (!clone.hasAttribute(lower)) clone.setAttribute(lower, value);
    } catch {
      // A name Chrome does not take back: the attribute stays out.
    }
  }
}

/**
 * The name an attribute has once the saved file is read as HTML: the copy writes a plain
 * attribute by its own name and an XLink, XML or XMLNS one with that prefix, and the parser
 * lowers the case. Null for an attribute in any other namespace, which is written by the name
 * it has here, prefix or none, so the copy leaves it out.
 */
function savedName(attr: Attr): string | null {
  const local = attr.localName.toLowerCase();
  if (attr.namespaceURI === null) return local;
  if (attr.namespaceURI === XLINK_NS) return `xlink:${local}`;
  if (attr.namespaceURI === XML_NS) return `xml:${local}`;
  if (attr.namespaceURI === XMLNS_NS) return local === 'xmlns' ? local : `xmlns:${local}`;
  return null;
}

/**
 * Whether an attribute value may be CSS that loads an address, read as Chrome tokenizes it: it
 * holds a url (escaped or not), a url( or an image-set(, and after leading spaces and comments it
 * does not start as an address (/img/a.jpg?crop=url(face) is one). Any CSS counts, whatever its
 * first word: mask="center/contain url(m.png)", a word and a comment before url(#m), values="none;url(#m)".
 */
function loadsAsCss(value: string): boolean {
  if (!value.includes('(')) return false;
  const tokens = tokenizeCss(value);
  const loads = tokens.some((t) => t.type === 'url' || t.type === 'bad-url' || (t.type === 'function' && /^(url|(-webkit-)?image-set)$/i.test(t.value)));
  const first = tokens.find((t) => t.type !== 'whitespace' && t.type !== 'comment');
  return loads && !!first && !ADDRESS_START.test(value.slice(first.start));
}

/** tag: the element's name in capitals when it is an HTML element (from copy), else empty. */
function cleanAttributes(original: Element, clone: Element, base: string, tag: string) {
  for (const attr of [...clone.attributes]) {
    const name = savedName(attr);
    // On the attribute itself: setAttribute and removeAttribute look a name up in lower case here,
    // and would miss one that keeps capitals or has a namespace, then write a second one. A name
    // outside the plain characters (an HTML parser keeps <, = or quotes in one) stays out too.
    if (name === null || !PLAIN_NAME.test(name) || name.startsWith('on') || name === 'nonce' || name === 'integrity' || name === 'srcdoc' || name === 'autofocus') {
      clone.removeAttributeNS(attr.namespaceURI, attr.localName);
      continue;
    }
    const value = attr.value;
    if (URL_ATTRS.includes(name)) attr.value = absoluteUrl(value, base);
    else if (name.endsWith('srcset')) attr.value = absoluteSrcset(value, base);
    else if (name === 'style') attr.value = absoluteCssUrls(value, base);
    // Class names are matched by the saved styles as they are (bg-[url('/hero.png')]), never followed.
    else if (name === 'class') continue;
    // Text for people (alt="JavaScript: the good parts") is never followed as an address.
    else if (!TEXT_ATTRS.test(name) && scriptUrl(value)) attr.value = '#';
    // Lazy loading and other addresses get the same scrubbing as src and href.
    else if (name === 'ping') attr.value = value.split(/\s+/).filter(Boolean).map((u) => absoluteUrl(u, base)).join(' ');
    // CSS: an SVG presentation attribute or animation value (mask="url(#m)") or CSS for a script to
    // set (data-bg="#fff url(hero.png)"), unless it starts as an address (/a.jpg?crop=url(face)).
    // What still reads as an address with a secret once its CSS addresses are clean was an address
    // (hero.png?token=S&crop=url(face)), and is cleaned as one.
    else if (!TEXT_ATTRS.test(name) && loadsAsCss(value)) {
      const css = absoluteCssUrls(value, base);
      attr.value = secretAddress(css, base) === null ? css : absoluteUrl(value, base);
    }
    else if ((LAZY_URL_ATTRS.test(name) && LOOKS_LIKE_PATH.test(value)) || /^\s*(https?:)?\/\//i.test(value)) attr.value = absoluteUrl(value, base);
    else if (name.startsWith('data-') && (secretAttributeName(name) || secretValue(value))) attr.value = '';
  }

  // Any input, whatever its namespace: in an SVG foreignObject the saved file reads one from the
  // SVG or MathML namespace as an HTML input. Names in any case, as an HTML parser lowers them.
  const local = original.localName.toLowerCase();
  if (local === 'input') {
    // Every type it could have: the one Chrome uses (not a type attribute of another namespace),
    // and each one the saved file could read. Never keep typed values, tokens or passwords.
    const own = original.namespaceURI === XHTML_NS ? (original as HTMLInputElement).type : 'text';
    const types = [own, ...attributesNamed(clone, 'type').map((a) => a.value.toLowerCase())];
    if (!types.every((t) => SAFE_INPUT_VALUE.has(t))) for (const a of attributesNamed(clone, 'value')) clone.removeAttributeNS(a.namespaceURI, a.localName);
    if (types.includes('hidden')) clone.setAttribute('value', '');
  }
  if (tag === 'TEXTAREA') clone.textContent = '';
  if (tag === 'IMG') {
    const img = original as HTMLImageElement;
    // Lazy loaders often leave a placeholder in src; the browser knows the real one.
    if (img.currentSrc) clone.setAttribute('src', absoluteUrl(img.currentSrc, base));
    clone.removeAttribute('loading');
  }
  if (local === 'form') for (const a of attributesNamed(clone, 'action')) clone.removeAttributeNS(a.namespaceURI, a.localName);
}

/** The attributes an HTML parser would read as this name: any case, no namespace. */
function attributesNamed(el: Element, name: string): Attr[] {
  return [...el.attributes].filter((a) => a.namespaceURI === null && a.localName.toLowerCase() === name);
}

/** An SVG animation of a link's address, which could turn it into a script address in the saved file. */
function animatesLink(el: Element): boolean {
  if (!/^(animate|set)$/i.test(el.localName)) return false;
  const target = [...el.attributes].find((a) => savedName(a) === 'attributename');
  return !!target && /(^|:)href$/i.test(target.value.trim());
}

function canvasToImage(original: HTMLCanvasElement, clone: Element): Element {
  try {
    const url = original.toDataURL('image/png');
    if (url.length > MAX_CANVAS_DATA_URL) return clone;
    const img = clone.ownerDocument.createElement('img');
    img.setAttribute('src', url);
    img.setAttribute('width', String(original.width));
    img.setAttribute('height', String(original.height));
    // From the cleaned copy: the page's own style may hold an address with its secret.
    for (const a of ['class', 'id', 'style']) {
      const v = clone.getAttribute(a);
      if (v) img.setAttribute(a, v);
    }
    img.setAttribute('alt', '');
    return img;
  } catch {
    return clone; // tainted canvas, keep the empty element
  }
}

/** An element of another name (HTML unless ns says otherwise) with the same, already cleaned, attributes. */
function renamed(clone: Element, name: string, ns: string | null = XHTML_NS): Element | null {
  let el: Element;
  try {
    el = clone.ownerDocument.createElementNS(ns, name);
  } catch {
    return null;
  }
  // Each attribute node as it is: a lookup by name could find another attribute of that name
  // (xlink:href in the XLink namespace and a plain xlink:href) and write over the cleaned one.
  for (const attr of clone.attributes) {
    try {
      el.setAttributeNode(attr.cloneNode() as Attr);
    } catch {
      // The attribute stays out; the part is still saved.
    }
  }
  return el;
}

/** HTML, SVG and MathML: an HTML parser makes their elements again from the bare local name. */
const PARSED_NS = new Set([XHTML_NS, 'http://www.w3.org/2000/svg', 'http://www.w3.org/1998/Math/MathML']);

/**
 * The tag the saved file gets. Chrome writes a prefix when there is one (<svg:rect>); the copy
 * drops it from HTML, SVG and MathML elements, which then come back as such, and keeps it for the
 * rest (<rdf:li>, which as <li> would end the SVG around it).
 */
function savedTagName(el: Element): string {
  return el.prefix && !PARSED_NS.has(el.namespaceURI ?? '') ? `${el.prefix}:${el.localName}` : el.localName;
}

/** An HTML parser reads a tag that does not start with a letter from A to Z (<_x, <é) as text, and the attributes in it as markup. */
const READ_AS_TAG = /^[A-Za-z]/;

/**
 * An xmp can stay one when what the copy keeps of it (its text nodes) holds no <: its text is
 * written out unescaped, and inside an SVG or MathML wrapper it would be read as markup.
 */
function plainXmp(original: Element): boolean {
  let text = '';
  for (const child of original.childNodes) {
    if (child.nodeType === Node.ELEMENT_NODE) return false;
    if (child.nodeType === Node.TEXT_NODE) text += (child as Text).data;
  }
  return !text.includes('<');
}

/** SVG elements that draw nothing where they are, only where something refers to them. */
const SVG_DEFINITIONS = new Set(['symbol', 'defs', 'lineargradient', 'radialgradient', 'pattern', 'clippath', 'mask', 'marker', 'filter']);
/** What <use href="#id"> or fill="url(#id)" can draw from (a defs that holds only a style is not). */
const REFERABLE = '[id], symbol, linearGradient, radialGradient, pattern, clipPath, mask, marker, filter';
/** Elements an HTML parser moves an <svg> out of, in front of the table or out of the list. */
const NO_SVG_INSIDE = new Set(['HTML', 'HEAD', 'TABLE', 'CAPTION', 'COLGROUP', 'COL', 'THEAD', 'TBODY', 'TFOOT', 'TR', 'SELECT', 'OPTGROUP', 'OPTION', 'DATALIST', 'FRAMESET']);

function svgDefinition(el: Element): boolean {
  return el.namespaceURI === SVG_NS && (el.hasAttribute('id') || SVG_DEFINITIONS.has(el.localName.toLowerCase()));
}

/** How the children of an element under a hidden SVG are copied: 'whole' inside a definition, 'definitions' above one. */
type HiddenSvg = 'no' | 'definitions' | 'whole';

/**
 * Whether an SVG inside a hidden element is the outermost one there, and not inside an element the
 * copy leaves out or empties (a script, an iframe, an xmp).
 */
function outermostShown(svg: Element, hidden: Element): boolean {
  for (let el = svg.parentElement; el && el !== hidden; el = el.parentElement) {
    const tag = el.localName.toUpperCase();
    if (el.namespaceURI === SVG_NS || DROP_TAGS.has(tag) || EMPTY.has(tag) || TEXT_ONLY.has(tag)) return false;
  }
  return true;
}

export function cleanCopy(root: Element, base: string = document.baseURI, hidden: HiddenText = 'machine'): CleanCopy {
  const pairs = new Map<Element, Element>();
  const hiddenPairs = new Map<Element, Element>();
  let removed = 0;
  // The copy is made in a document of its own, with no window, so nothing in it loads. Made in the
  // page, a lazy picture, an address without its secret or a video would be fetched again by the
  // page itself, with the site's cookies.
  const inert = quietDocument();

  // inHidden: how an element under a hidden SVG is copied ('no' when it is not under one).
  const copy = (original: Element, inHidden: HiddenSvg = 'no'): Element | null => {
    // localName: tagName keeps its case for an SVG element, and for every element of a page served
    // as XHTML, so <svg><script> or an XHTML <input> would pass a check on tagName.
    const tag = original.localName.toUpperCase();
    const htmlTag = original.namespaceURI === XHTML_NS ? tag : '';
    const readAsTag = READ_AS_TAG.test(savedTagName(original));
    // Outside HTML such an element shows nothing anyway; in HTML it becomes a span below.
    if (DROP_TAGS.has(tag) || tag === 'LINK' || animatesLink(original) || (!readAsTag && !htmlTag)) {
      removed++;
      return null;
    }
    const imported = inert.importNode(original, false);
    let clone: Element | null = imported;
    if (htmlTag) lowerAttributeNames(imported);
    cleanAttributes(original, imported, base, htmlTag);
    if (htmlTag === 'CANVAS') clone = canvasToImage(original as HTMLCanvasElement, imported);
    else if (!readAsTag) clone = renamed(clone, 'span');
    // Shown like a pre, and saved as one, unless it is safe as it is: an xmp's text is written out
    // unescaped, and a plaintext would take the rest of the file as its text.
    else if (htmlTag === 'PLAINTEXT' || (htmlTag === 'XMP' && !plainXmp(original))) clone = renamed(clone, 'pre');
    // Last: a canvas that gives no picture is still the element it was, prefix and all.
    if (clone === imported && original.prefix && PARSED_NS.has(original.namespaceURI ?? '')) clone = renamed(clone, original.localName, original.namespaceURI);
    if (!clone) {
      removed++;
      return null;
    }
    // What a hidden SVG keeps is never shown where it is: the computed styles reach it last.
    (inHidden === 'no' ? pairs : hiddenPairs).set(original, clone);
    if (EMPTY.has(tag)) return clone;
    // Hidden text stays out; the element stays, so the layout and selectors do. A hidden SVG keeps
    // its definitions but no text and nothing it draws where it is: <use href="#icon"> and
    // fill="url(#g)" draw its symbols, gradients and masks elsewhere (an icon sprite is a hidden SVG).
    const hiddenHere = inHidden !== 'no' || hiddenText(original, hidden);
    const textOnly = TEXT_ONLY.has(clone.localName.toUpperCase());
    if (hiddenHere && original.namespaceURI !== SVG_NS) {
      // A sprite is often wrapped in a hidden element (<div hidden><svg><symbol id>): its
      // definitions stay as well, unless an HTML parser would move them out of it (a table).
      if (!textOnly && !NO_SVG_INSIDE.has(tag)) {
        for (const svg of original.querySelectorAll('svg')) {
          // An <svg id> is drawn whole by <use href="#id">; another only for what it defines.
          if (svg.namespaceURI === SVG_NS && outermostShown(svg, original) && (svgDefinition(svg) || svg.querySelector(REFERABLE))) {
            const c = copy(svg, svgDefinition(svg) ? 'whole' : 'definitions');
            if (c) clone.appendChild(c);
          }
        }
      }
      return clone;
    }
    const childMode: HiddenSvg = !hiddenHere ? 'no' : inHidden === 'whole' ? 'whole' : 'definitions';
    for (const child of original.childNodes) {
      if (child.nodeType === Node.ELEMENT_NODE) {
        if (textOnly) continue;
        let mode = childMode;
        if (mode === 'definitions') {
          const el = child as Element;
          if (svgDefinition(el)) mode = 'whole';
          else if (!el.querySelector(REFERABLE)) continue;
        }
        const c = copy(child as Element, mode);
        if (c) clone.appendChild(c);
      } else if (child.nodeType === Node.TEXT_NODE && !hiddenHere) {
        clone.appendChild(inert.importNode(child, false));
      }
      // Comments and processing instructions are dropped.
    }
    return clone;
  };

  const clone = copy(root) ?? inert.createElement('div');
  for (const [original, copied] of hiddenPairs) pairs.set(original, copied);
  return { clone, pairs, stats: { elements: pairs.size, removed } };
}

const KEEP_SCAFFOLD_ATTRS = /^(id|class|lang|dir|role|data-theme|data-mode|data-color-scheme|data-color-mode)$/i;

/** Ancestors the saved file could not hold the part inside: it would be read as their text. */
const NO_WRAPPER = new Set([...DROP_TAGS, ...TEXT_ONLY, ...EMPTY]);

/** A shallow copy of an ancestor: tag, id, class and theme attributes only. */
function shallow(el: Element, doc: Document): Element {
  const name = el.localName.toLowerCase();
  const copy = doc.createElement(NO_WRAPPER.has(name.toUpperCase()) || !/^[a-z][-a-z0-9_.]*$/.test(name) ? 'div' : name);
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
  if (bodyEl && bodyEl.localName === 'body') {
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
