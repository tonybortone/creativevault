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
/** SVG presentation attributes Chrome reads as CSS that loads an address. */
const SVG_CSS_ATTRS = /^(fill|stroke|clip-path|mask|filter|marker|marker-start|marker-mid|marker-end|cursor)$/;
/** SVG animations, whose values Chrome reads as CSS for the attribute they animate. */
const ANIMATIONS = /^(animate|set|animatemotion|animatetransform|animatecolor)$/;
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
/** text without the leading and trailing characters spaces() takes, in one pass (a regex with an end anchored class is quadratic on a long inner run). */
function trimWith(text: string, spaces: (code: number) => boolean): [lead: string, middle: string, trail: string] {
  let a = 0;
  let b = text.length;
  while (a < b && spaces(text.charCodeAt(a))) a++;
  while (b > a && spaces(text.charCodeAt(b - 1))) b--;
  return [text.slice(0, a), text.slice(a, b), text.slice(b)];
}
/** What the URL parser trims: C0 controls and spaces. */
const urlSpace = (code: number) => code <= 0x20;
/** HTML's ASCII whitespace: tab, line feed, form feed, carriage return, space. */
const htmlSpace = (code: number) => code === 0x20 || code === 0x09 || code === 0x0a || code === 0x0c || code === 0x0d;

function scriptUrl(value: string): boolean {
  return /^(javascript|vbscript):/i.test(value.replace(/[\t\n\r]/g, '').replace(/^[\u0000- ]+/, ''));
}

export function absoluteUrl(value: string, base: string): string {
  // Trimmed as the URL parser trims (C0 controls and spaces), not as trim() does: an address that
  // starts with a no break space is a path Chrome loads, with its secret.
  const v = trimWith(value, urlSpace)[1];
  if (scriptUrl(v)) return '#';
  // A fragment keeps its anchor or route and loses its secret parameters (#access_token=S), read
  // as the URL parser reads it (#/search?q=red shoes&token=S), all of it one address (q=it's).
  if (v.startsWith('#')) {
    try {
      const hash = new URL(v, base).hash;
      const clean = withoutSecretParams(hash, 'address');
      return clean === hash ? v : clean;
    } catch {
      return withoutSecretParams(v, 'address');
    }
  }
  if (!v || /^(data|blob|mailto|tel):/i.test(v)) return v;
  try {
    const url = new URL(v, base);
    if (url.protocol === 'javascript:' || url.protocol === 'vbscript:') return '#';
    // Any other scheme (wss:, ftp:, an app's own: zoommtg://zoom.us/join?pwd=S) loses its secret
    // parameters read as text, as an address the parser cannot read does.
    return /^https?:$/.test(url.protocol) ? scrubUrl(url.href) : withoutSecretParams(url.href, 'address');
  } catch {
    return withoutSecretParams(v, 'address');
  }
}

function trailingCommas(text: string): number {
  let n = 0;
  while (n < text.length && text[text.length - 1 - n] === ',') n++;
  return n;
}

/**
 * A srcset read as the HTML spec reads it: each address runs to the next space, commas in it
 * included (/p.jpg?crop=10,20&sig=S 1x), and its descriptors to the next comma outside brackets.
 */
export function absoluteSrcset(value: string, base: string): string {
  const space = (c: string | undefined) => c === ' ' || c === '\t' || c === '\n' || c === '\f' || c === '\r';
  const out: string[] = [];
  let p = 0;
  while (p < value.length) {
    while (space(value[p]) || value[p] === ',') p++;
    if (p >= value.length) break;
    const start = p;
    while (p < value.length && !space(value[p])) p++;
    let url = value.slice(start, p);
    let descriptors = '';
    if (url.endsWith(',')) url = url.slice(0, url.length - trailingCommas(url));
    else {
      // As Chrome reads descriptors: "(" opens brackets, ")" closes them (no nesting), and only a
      // comma outside them ends the candidate.
      const from = p;
      let inBrackets = false;
      for (; p < value.length; p++) {
        const c = value[p];
        if (c === '(') inBrackets = true;
        else if (c === ')') inBrackets = false;
        else if (c === ',' && !inBrackets) break;
      }
      descriptors = trimWith(value.slice(from, p), htmlSpace)[1];
      p++;
    }
    // A comma left at the end of what is written (once trailing controls are trimmed) would end
    // the address there and make the descriptor text a candidate of its own: it is encoded.
    // A candidate whose descriptors Chrome cannot read is never used: it is left out, with
    // whatever its descriptor text held.
    if (descriptors && !descriptors.split(/[\t\n\f\r ]+/).every((d) => /^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?[wxh]$/.test(d))) continue;
    let written = absoluteUrl(url, base);
    const commas = trailingCommas(written);
    if (commas) written = written.slice(0, written.length - commas) + '%2C'.repeat(commas);
    out.push(descriptors ? `${written} ${descriptors}` : written);
  }
  return out.join(', ');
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
    // Its own query only: a reference to a fragment ("#g") takes the page's. A fragment is read
    // whole and, as a hash router reads it, from its own "?" (#/join?code=S).
    const hash = url.hash.slice(1);
    const names = [
      ...(address.includes('?') ? url.searchParams.keys() : []),
      ...(hash.includes('=') ? new URLSearchParams(hash).keys() : []),
      ...(hash.includes('?') ? new URLSearchParams(hash.slice(hash.indexOf('?') + 1)).keys() : []),
    ];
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
export function absoluteCssUrls(css: string, base: string, onlySecrets = false): string {
  const tokens = tokenizeCss(css);
  // The [ ] blocks of a selector: the text before a "{" of the same block of rules. Before a ";", a
  // "}" or the end it is a declaration (--gallery: ["https://cdn.test/a.png?token=S"]).
  // Only a "{" outside any ( [ { or function of the segment opens a block of rules, and never in a
  // custom property, whose value may hold { } ([{"src":"a.png?token=S"}]).
  const selectorSquares = new Set<number>();
  let pending: number[] = []; // the [ of the current segment
  const valueClosers: string[] = []; // of the blocks open in the current segment
  let lead: CssToken[] = []; // the first two tokens of the segment that are not filler
  tokens.forEach((t, i) => {
    if (t.type !== 'whitespace' && t.type !== 'comment' && lead.length < 2) lead.push(t);
    const custom = lead[0]?.type === 'ident' && lead[0].value.startsWith('--') && lead[1]?.type === ':';
    if (t.type === 'function' || t.type === '(' || t.type === '[' || (t.type === '{' && (valueClosers.length > 0 || custom))) {
      if (t.type === '[') pending.push(i);
      valueClosers.push(t.type === '[' ? ']' : t.type === '{' ? '}' : ')');
    } else if (valueClosers.length > 0) {
      if (valueClosers[valueClosers.length - 1] === t.type) valueClosers.pop();
    } else if (t.type === '{' || t.type === ';' || t.type === '}') {
      if (t.type === '{') for (const s of pending) selectorSquares.add(s);
      pending = [];
      lead = [];
    }
  });
  // The address to write in place of one, or null to keep it as written: with onlySecrets (CSS
  // nothing in the saved file loads), only an address that loses a secret is rewritten.
  const cleaned = (address: string): string | null => {
    if (!onlySecrets) return absoluteUrl(address, base);
    // A reference to a fragment (url(#g)) is written back as it is, and holds no query of its own.
    if (/^[\u0000- ]*(#|$)/.test(address)) return null;
    try {
      const href = new URL(address, base).href;
      return scrubUrl(href) === href ? null : absoluteUrl(address, base);
    } catch {
      return null;
    }
  };
  // Open blocks and functions: what closes each, whether it is image-set(, and whether the next
  // token there starts one of its choices.
  const open: { closer: string; imageSet: boolean; choice: boolean; selector: boolean }[] = [];
  let squares = 0; // open [ ] blocks of a selector, where strings are attribute values
  const push = (closer: string, imageSet = false, selector = false) => {
    open.push({ closer, imageSet, choice: imageSet, selector });
    if (selector) squares++;
  };
  const isFiller = (t: CssToken | undefined) => t?.type === 'whitespace' || t?.type === 'comment';
  // In CSS Chrome loads, what the end of the text cut off is closed, so a var() using it cannot run
  // it on into the text after it: a string gets its quote (a backslash there, which Chrome ignores,
  // would escape the quote: it goes). Text nothing loads (alt="Don't") stays as written.
  const closed = (t: CssToken): string => {
    let raw = css.slice(t.start, t.end);
    if (!t.open || onlySecrets) return raw;
    let slashes = 0;
    while (raw[raw.length - 1 - slashes] === '\\') slashes++;
    if (slashes % 2) raw = raw.slice(0, -1);
    return raw + css[t.start];
  };
  let out = '';
  for (let k = 0; k < tokens.length; k++) {
    const t = tokens[k]!;
    const top = open[open.length - 1];
    const raw = css.slice(t.start, t.end);
    if (isFiller(t)) {
      // A comment the end of the text cut off is closed too, so it cannot run on into later text.
      out += !onlySecrets && t.type === 'comment' && !(raw.length >= 4 && raw.endsWith('*/')) ? `${raw}*/` : raw;
      continue;
    }
    const choice = !!top?.imageSet && top.choice;
    if (top && t.type !== ',') top.choice = false;
    if (t.type === 'url') {
      const address = t.value ? cleaned(t.value) : null;
      // One the end of the text cut off is closed, as a string is.
      out += address !== null ? `url(${inQuotes(address, '"')})` : t.open && !onlySecrets ? `url(${inQuotes(t.value, '"')})` : raw;
    } else if (t.type === 'function' && t.value.toLowerCase() === 'url') {
      // url("a.png"), maybe with request modifiers after the string: the string is the address.
      out += raw;
      push(')');
      let a = k + 1;
      while (isFiller(tokens[a])) out += css.slice(tokens[a]!.start, tokens[a]!.end), a++;
      const string = tokens[a];
      if (string?.type === 'string') {
        const address = cleaned(string.value);
        out += address === null ? closed(string) : inQuotes(address, css[string.start]!);
        k = a;
      } else k = a - 1;
    } else if (t.type === 'function') {
      out += raw;
      push(')', IMAGE_SET.test(t.value));
    } else if (t.type === '(' || t.type === '[' || t.type === '{') {
      out += raw;
      push(CLOSERS[t.type]!, false, selectorSquares.has(k));
    } else if (t.type === ')' || t.type === ']' || t.type === '}') {
      out += raw;
      // A closer that does not match the open block is an ordinary token inside it.
      if (top?.closer === t.type) {
        if (open.pop()!.selector) squares--;
      }
    } else if (t.type === ',') {
      out += raw;
      if (top?.imageSet) top.choice = true;
    } else if (t.type === 'string') {
      const quote = css[t.start]!;
      const found = choice ? t.value : squares > 0 ? null : secretAddress(t.value, base);
      const address = found === null ? null : cleaned(found);
      out += address === null ? closed(t) : inQuotes(address, quote);
    } else if (!onlySecrets && t.type === 'delim' && raw === '\\') {
      // A backslash before a line break escapes nothing; once a var() trims the break, it would
      // escape the quote after it. Written as the escape of a backslash, which ends by itself.
      out += '\\5c ';
    } else if (!onlySecrets && t.end === css.length && /(^|[^\\])(\\\\)*\\$/.test(raw)) {
      // A backslash the end of the text cut off: Chrome reads U+FFFD, written so here.
      out += `${raw.slice(0, -1)}\\fffd `;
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
 * CSS Chrome loads, cleaned as a style attribute is. An address written there plainly, which is
 * not loaded but is saved (cursor="https://cdn.test/c.cur?sig=S"), loses its secret too.
 */
function cleanCssValue(value: string, base: string): string {
  return withoutSecretParams(absoluteCssUrls(value, base), 'css');
}

// What CSS reads as structure: kept in place when a secret value is taken out of CSS. A control
// character is too: it makes an unquoted url bad, and taking it out would make the url load.
const CSS_STRUCTURE = /[/*()[\]{}\\,;<>!\u0000-\u0008\u000b\u000e-\u001f\u007f]/;

// A parameter: its start, its name, and its value, which ends at the next "&" or "#", or at a ",",
// ";" or "|" that starts the next address of a list (a.jpg?sig=S,/b.jpg|https://cdn.test/c.jpg).
const PARAM = /([?&#])([^=&#?]*)=((?:(?![,;|]\s*(?:https?:|\.{0,2}\/))[^&#])*)/gi;

/**
 * Text with the value of every secret parameter of an address in it taken out, where it stands.
 * An address runs from a "?" or "#" to the next space or quote; in CSS (css) to the next ";",
 * "{", "}" or !important too, or to the end of the comment it starts in; and to the end of the
 * text when the text is one address (address). In it, as URLSearchParams reads a query, each name
 * runs from a "?", "&" or "#" to its "=" (percent decoded: access%5Ftoken, invitation[token]) and
 * its value as PARAM reads it (?__token__=exp=1~acl=/*~hmac=S, Signature=AB(C)D). Any other value
 * is read again from its first "?", for the parameters of a route in it (#/inbox;id=33?session=S).
 * A name with a "[" its value closes is an attribute selector, not a parameter
 * ([#filters[data-state=open]~&]:mt-4). In CSS, a value holding structure keeps it where it
 * stands (structureOf), so taking it out never makes a comment, string, url or escape start or
 * end anywhere else. Nothing else changes: a class list, JSON ("tab=1&state=open").
 */
function withoutSecretParams(text: string, mode: 'text' | 'css' | 'address' = 'text'): string {
  const css = mode === 'css';
  const runs =
    mode === 'address' ? /[?#][\s\S]*/g : css ? /[?#](?:(?!!\s*important)[^\s"';{}])*/gi : /[?#][^\s"']*/g;
  const params = (run: string): string =>
    run.replace(PARAM, (all, start: string, name: string, value: string) => {
      if (!value) return all;
      if (selectorAttribute(name, value) || !secretParam(decodeName(name))) {
        const route = value.indexOf('?');
        return route < 0 ? all : `${start}${name}=${value.slice(0, route)}${params(value.slice(route))}`;
      }
      return `${start}${name}=${css && CSS_STRUCTURE.test(value) ? structureOf(value) : ''}`;
    });
  const comments = css ? tokenizeCss(text).filter((t) => t.type === 'comment') : [];
  return text.replace(runs, (run: string, at: number) => {
    // A run that starts in a comment ends with it: what follows is CSS again.
    const comment = comments.find((c) => at > c.start + 1 && at < c.end);
    const close = comment && comment.end - comment.start >= 4 && text.startsWith('*/', comment.end - 2);
    if (!comment || !close || comment.end - 2 - at >= run.length) return params(run);
    const end = comment.end - 2 - at;
    return params(run.slice(0, end)) + withoutSecretParams(run.slice(end), mode);
  });
}

/** A name and value that are an attribute selector ([data-state=open]): the value closes a "[". */
function selectorAttribute(name: string, value: string): boolean {
  let depth = 0;
  for (const c of name) {
    if (c === '[') depth++;
    else if (c === ']' && depth > 0) depth--;
  }
  return depth > 0 && value.includes(']');
}

/** A parameter name as URLSearchParams decodes it. */
function decodeName(name: string): string {
  try {
    return decodeURIComponent(name.replace(/\+/g, ' '));
  } catch {
    return name;
  }
}

/**
 * The CSS structure of a value only: other characters go, or become "_" where two pieces of it
 * would meet. An escape is one piece, written as an escaped "_" (\5f) ending where it ended: with
 * a space of its own, unless it is hex digits at the end of the value, which take the space or
 * line break after the value as they did (\3 and a line break). A "\" that ends the value stays,
 * as it escapes what follows the value.
 */
function structureOf(value: string): string {
  let out = '';
  for (let i = 0; i < value.length; ) {
    if (value[i] === '\\' && i + 1 < value.length) {
      const hex = /^[\da-f]{1,6}/i.exec(value.slice(i + 1))?.[0];
      i += 1 + (hex ? hex.length : 1);
      out += hex && i === value.length ? '\\5f' : '\\5f ';
      continue;
    }
    if (CSS_STRUCTURE.test(value[i]!)) {
      out += value[i++];
      continue;
    }
    let j = i;
    while (j < value.length && !CSS_STRUCTURE.test(value[j]!)) j++;
    if (i > 0 && j < value.length) out += '_';
    i = j;
  }
  return out;
}

/**
 * An attribute nothing in the saved file loads (no script runs there; attr() in Chrome 133 to 148
 * could still read one as CSS): only its secrets go. From the addresses and strings in it read as
 * CSS (data-bg="#fff url(hero.png?token=S)", data-x='"https://cdn.test/a.png?token=S"'), and from
 * the address it is (hero.png?token=S&crop=url(face)), judged on the cleaned text before its first
 * url. The rest stays as written: a label ("+ Add URL(s)"), a template (url(${image})), a class.
 */
function withoutSecrets(name: string, value: string, base: string): string {
  let v = value;
  let css = false;
  if (/["'(]/.test(value)) {
    v = absoluteCssUrls(value, base, true);
    const tokens = tokenizeCss(v);
    css = !!firstLoad(tokens) && readsAsCss(v, tokens);
  }
  // A lazy picture's address is made absolute and scrubbed as src is, so it still loads. Spaces
  // the URL parser keeps (a no break space) start text, and stay before the address as written.
  if (!css && LAZY_URL_ATTRS.test(name) && LOOKS_LIKE_PATH.test(v)) {
    const lead = /^\s*/.exec(v)![0];
    return /[^\u0000- ]/.test(lead) ? lead + absoluteUrl(v.slice(lead.length), base) : absoluteUrl(v, base);
  }
  v = withoutSecretParams(v);
  if (name.startsWith('data-') && (secretAttributeName(name) || secretValue(v))) return '';
  return v;
}

/** The first token that loads an address as CSS, as Chrome tokenizes it: a url (escaped or not), a url( or an image-set(. */
function firstLoad(tokens: CssToken[]): CssToken | undefined {
  return tokens.find((t) => t.type === 'url' || t.type === 'bad-url' || (t.type === 'function' && /^(url|(-webkit-)?image-set)$/i.test(t.value)));
}

/**
 * Whether a value that holds a url reads as CSS rather than as an address, for how it is saved
 * only (secrets go either way): CSS starts with a url, a function, a colour or a number, or a word
 * followed by a colon, a space, a comma or a comment (data-bg="#fff url(a.png)", "no-repeat
 * url(a.png)"); an address starts as one, or with a word followed by its own text (hero.png?crop=url(face)).
 */
function readsAsCss(value: string, tokens: CssToken[]): boolean {
  const f = tokens.findIndex((t) => t.type !== 'whitespace' && t.type !== 'comment');
  const first = tokens[f];
  if (!first || ADDRESS_START.test(value.slice(first.start))) return false;
  if (['url', 'bad-url', 'function', 'hash', 'number'].includes(first.type)) return true;
  const next = tokens[f + 1];
  return first.type === 'ident' && (!next || [':', 'whitespace', ',', 'comment'].includes(next.type));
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
    else if (name === 'style') attr.value = cleanCssValue(value, base);
    // Text for people (alt="JavaScript: the good parts") is never followed as an address.
    else if (!TEXT_ATTRS.test(name) && scriptUrl(value)) attr.value = '#';
    // Lazy loading and other addresses get the same scrubbing as src and href.
    // Lists of addresses Chrome fetches, split at HTML spaces as Chrome splits them.
    else if (name === 'ping' || name === 'attributionsrc') attr.value = value.split(/[\t\n\f\r ]+/).filter(Boolean).map((u) => absoluteUrl(u, base)).join(' ');
    // CSS Chrome loads in the saved file, by the attribute's name whatever the element's namespace
    // (an HTML <rect> inside svg is read back as SVG): a presentation attribute (mask="center/contain
    // url(m.png)"), cleaned as a style attribute is, and an animation's values, each item on its own
    // as Chrome splits them at ";" before reading them (values="/;url(m.svg#m)").
    else if (SVG_CSS_ATTRS.test(name) || (ANIMATIONS.test(original.localName.toLowerCase()) && /^(from|to|by)$/.test(name))) attr.value = cleanCssValue(value, base);
    // Chrome trims each item of HTML spaces before reading it, so the item is cleaned as Chrome
    // reads it; an address written into one never holds a ";", which would split it again.
    else if (name === 'values' && ANIMATIONS.test(original.localName.toLowerCase())) {
      attr.value = value
        .split(';')
        .map((item) => {
          const [lead, middle, trail] = trimWith(item, htmlSpace);
          return lead + (scriptUrl(middle) ? '#' : cleanCssValue(middle, base).replace(/;/g, '%3B')) + trail;
        })
        .join(';');
    }
    else {
      const v = withoutSecrets(name, value, base);
      if (v !== value) attr.value = v;
    }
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
  // Any of them: the copy keeps one the original does not read first (attributeName, attributename).
  return [...el.attributes].some((a) => savedName(a) === 'attributename' && /(^|:)href$/i.test(a.value.trim()));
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
function shallow(el: Element, doc: Document, base: string): Element {
  const name = el.localName.toLowerCase();
  const copy = doc.createElement(NO_WRAPPER.has(name.toUpperCase()) || !/^[a-z][-a-z0-9_.]*$/.test(name) ? 'div' : name);
  keepScaffold(el, copy, base);
  return copy;
}

/** The attributes a wrapper keeps (classes, theme), without their secrets, as on the copy itself. */
function keepScaffold(from: Element, to: Element, base: string) {
  for (const attr of from.attributes) {
    const name = attr.name.toLowerCase();
    if (KEEP_SCAFFOLD_ATTRS.test(name)) to.setAttribute(name, withoutSecrets(name, attr.value, base));
  }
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
  if (htmlEl) keepScaffold(htmlEl, html, input.source);
  if (bodyEl && bodyEl.localName === 'body') {
    keepScaffold(bodyEl, body, input.source);
  } else if (bodyEl) between.unshift(bodyEl);

  let parent: Element = body;
  for (const ancestor of between) {
    const wrapper = shallow(ancestor, doc, input.source);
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
