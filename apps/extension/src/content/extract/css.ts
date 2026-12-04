// The CSS that applies to an element and its children.
//
// Two modes:
// - "rules": the author's own rules that match the element, its children and
//   (for inherited values and variables) its ancestors, with their @media,
//   @supports and @layer wrappers, plus the @keyframes, @font-face and
//   @property rules they use. Readable and responsive.
// - "computed": when too much of the page CSS cannot be read (cross origin
//   stylesheets without CORS), every element gets a class and the computed
//   values that differ from the browser defaults. Exact look, no states.

import { splitFontFamily } from '@creativevault/core';
import { LIMITS, safeFetch } from '../../shared/safeFetch';
import { absoluteCssUrls } from './html';
import {
  INHERITED,
  baseSelector,
  declarationName,
  formatRule,
  indent,
  kebab,
  mentionsName,
  referencedVariables,
  splitDeclarations,
  splitSelectors,
} from './cssText';

export interface SheetSource {
  sheet: CSSStyleSheet;
  /** Base URL for relative url() references. */
  base: string;
  /** Media condition of the sheet itself, for <link media="..."> */
  media: string | null;
  label: string;
}

export interface LoadedSheets {
  readable: SheetSource[];
  unreadable: string[];
  /** Cross origin sheets read again through a CORS fetch. */
  refetched: number;
}

export interface CssStats {
  mode: 'rules' | 'computed';
  sheets: number;
  unreadable: number;
  refetched: number;
  rulesScanned: number;
  rulesMatched: number;
  contextRules: number;
  keyframes: number;
  fontFaces: number;
  coverage: number;
  elements: number;
  ms: number;
}

export interface CssResult {
  css: string;
  stats: CssStats;
}

/** A stylesheet the page links, through the guarded fetch: web only, no cookies, at most 2 MB. */
async function fetchText(url: string): Promise<string | null> {
  const file = await safeFetch(url, { pageUrl: location.href, max: LIMITS.css, mode: 'cors' });
  if (!file) return null;
  if (file.type && !file.type.includes('css') && !file.type.includes('text/plain')) return null;
  return new TextDecoder().decode(file.bytes);
}

function canRead(sheet: CSSStyleSheet): boolean {
  try {
    return sheet.cssRules !== null;
  } catch {
    return false;
  }
}

export async function loadSheets(doc: Document = document): Promise<LoadedSheets> {
  const readable: SheetSource[] = [];
  const unreadable: string[] = [];
  let refetched = 0;
  const base = doc.baseURI;
  const list: CSSStyleSheet[] = [...doc.styleSheets, ...(doc.adoptedStyleSheets ?? [])];

  for (const sheet of list) {
    if (sheet.disabled) continue;
    const media = sheet.media?.mediaText && sheet.media.mediaText !== 'all' ? sheet.media.mediaText : null;
    const href = sheet.href;
    if (canRead(sheet)) {
      readable.push({ sheet, base: href ?? base, media, label: href ?? 'inline <style>' });
      continue;
    }
    if (!href) {
      unreadable.push('inline sheet');
      continue;
    }
    const text = await fetchText(href);
    if (text === null) {
      unreadable.push(href);
      continue;
    }
    try {
      const copy = new CSSStyleSheet({ baseURL: href } as CSSStyleSheetInit);
      await copy.replace(text);
      readable.push({ sheet: copy, base: href, media, label: href });
      refetched++;
    } catch {
      unreadable.push(href);
    }
  }
  return { readable, unreadable, refetched };
}

// Rules mode ----------------------------------------------------------------

interface Item {
  wrappers: string[];
  text: string;
}

function header(rule: CSSRule): string {
  const text = rule.cssText;
  const brace = text.indexOf('{');
  return (brace < 0 ? text : text.slice(0, brace)).trim();
}

function subtreeElements(root: Element, max = 5000): Element[] {
  const out: Element[] = [root];
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT);
  while (walker.nextNode() && out.length < max) out.push(walker.currentNode as Element);
  return out;
}

function safeMatches(el: Element, selector: string): boolean {
  try {
    return el.matches(selector);
  } catch {
    return false;
  }
}

export function rulesCss(root: Element, sheets: LoadedSheets, ancestors: Element[]): CssResult {
  const started = performance.now();
  const elements = subtreeElements(root);
  const matchedEls = new Set<Element>();
  const items: Item[] = [];
  const contextItems: { wrappers: string[]; selector: string; declarations: string[] }[] = [];
  const keyframes = new Map<string, Item>();
  const fontFaces: { family: string; text: string }[] = [];
  const properties = new Map<string, string>();
  const layerStatements: string[] = [];
  let scanned = 0;

  const usedFamilies = new Set<string>();
  const animationNames = new Set<string>();
  for (const el of elements) {
    const cs = getComputedStyle(el);
    for (const f of splitFontFamily(cs.fontFamily)) usedFamilies.add(f.toLowerCase());
    for (const n of cs.animationName.split(',')) if (n.trim() && n.trim() !== 'none') animationNames.add(n.trim());
  }

  const matchSelector = (selector: string): 'subtree' | 'context' | null => {
    const base = baseSelector(selector);
    if (!base) return null;
    let hit = false;
    try {
      hit = root.matches(base) || root.querySelector(base) !== null;
    } catch {
      return null;
    }
    if (hit) {
      if (root.matches(base)) matchedEls.add(root);
      for (const el of root.querySelectorAll(base)) matchedEls.add(el);
      return 'subtree';
    }
    return ancestors.some((a) => safeMatches(a, base)) ? 'context' : null;
  };

  const walk = (rules: CSSRuleList, wrappers: string[], base: string) => {
    for (const rule of rules) {
      if (rule instanceof CSSStyleRule) {
        scanned++;
        const subtree: string[] = [];
        const context: string[] = [];
        for (const selector of splitSelectors(rule.selectorText)) {
          const where = matchSelector(selector);
          if (where === 'subtree') subtree.push(selector);
          else if (where === 'context') context.push(selector);
        }
        const nested = rule.cssRules && rule.cssRules.length > 0;
        if (subtree.length) {
          if (nested) items.push({ wrappers, text: absoluteCssUrls(rule.cssText, base) });
          else {
            const decls = splitDeclarations(absoluteCssUrls(rule.style.cssText, base, false, false));
            const text = formatRule(subtree.join(',\n'), decls);
            if (text) items.push({ wrappers, text });
          }
        } else if (context.length) {
          const decls = splitDeclarations(absoluteCssUrls(rule.style.cssText, base, false, false)).filter((d) => {
            const name = declarationName(d);
            return name.startsWith('--') || INHERITED.has(name);
          });
          if (decls.length) {
            contextItems.push({ wrappers, selector: context.join(',\n'), declarations: decls });
            items.push({ wrappers, text: `\u0000context:${contextItems.length - 1}` });
          }
        }
      } else if (rule instanceof CSSImportRule) {
        let imported: CSSStyleSheet | null = null;
        try {
          imported = rule.styleSheet;
          if (imported) void imported.cssRules;
        } catch {
          imported = null;
        }
        if (imported) {
          const media = rule.media?.mediaText;
          walk(imported.cssRules, media && media !== 'all' ? [...wrappers, `@media ${media}`] : wrappers, imported.href ?? base);
        }
      } else if (rule instanceof CSSKeyframesRule) {
        keyframes.set(rule.name, { wrappers, text: absoluteCssUrls(rule.cssText, base) });
      } else if (rule instanceof CSSFontFaceRule) {
        const family = rule.style.getPropertyValue('font-family').replace(/["']/g, '').trim().toLowerCase();
        fontFaces.push({ family, text: absoluteCssUrls(rule.cssText, base) });
      } else if (typeof CSSPropertyRule !== 'undefined' && rule instanceof CSSPropertyRule) {
        // Its initial value keeps image-set strings as written.
        properties.set(rule.name, absoluteCssUrls(rule.cssText, base));
      } else if (typeof CSSLayerStatementRule !== 'undefined' && rule instanceof CSSLayerStatementRule) {
        if (!wrappers.length) layerStatements.push(rule.cssText);
      } else if ('cssRules' in rule && (rule as CSSGroupingRule).cssRules) {
        // @media, @supports, @container, @layer block, @scope, @starting-style
        walk((rule as CSSGroupingRule).cssRules, [...wrappers, header(rule)], base);
      }
      // @charset, @namespace, @page, @counter-style: not needed for a part of a page.
    }
  };

  for (const source of sheets.readable) {
    try {
      walk(source.sheet.cssRules, source.media ? [`@media ${source.media}`] : [], source.base);
    } catch {
      // A sheet can become unreadable while we walk it (removed by the page).
    }
  }

  // Keep only the variables the captured rules need, following var() chains.
  const subtreeText = items.filter((i) => !i.text.startsWith('\u0000')).map((i) => i.text).join('\n');
  const inlineStyles = elements.map((e) => e.getAttribute('style') ?? '').join('\n');
  const needed = referencedVariables(subtreeText + inlineStyles);
  for (let changed = true; changed; ) {
    changed = false;
    for (const ctx of contextItems) {
      for (const d of ctx.declarations) {
        const name = declarationName(d);
        if (name.startsWith('--') && needed.has(name)) {
          for (const v of referencedVariables(d)) {
            if (!needed.has(v)) {
              needed.add(v);
              changed = true;
            }
          }
        }
      }
    }
    // Inherited values in context rules can use variables too.
    for (const ctx of contextItems) {
      for (const d of ctx.declarations) {
        if (declarationName(d).startsWith('--')) continue;
        for (const v of referencedVariables(d)) {
          if (!needed.has(v)) {
            needed.add(v);
            changed = true;
          }
        }
      }
    }
  }

  let contextCount = 0;
  const resolved: Item[] = [];
  for (const item of items) {
    if (!item.text.startsWith('\u0000context:')) {
      resolved.push(item);
      continue;
    }
    const ctx = contextItems[Number(item.text.slice(9))]!;
    const decls = ctx.declarations.filter((d) => {
      const name = declarationName(d);
      return !name.startsWith('--') || needed.has(name);
    });
    const text = formatRule(ctx.selector, decls);
    if (text) {
      contextCount++;
      resolved.push({ wrappers: ctx.wrappers, text });
    }
  }

  const usedKeyframes = [...keyframes.entries()].filter(([name]) => animationNames.has(name) || mentionsName(subtreeText, name));
  const usedFonts = fontFaces.filter((f) => usedFamilies.has(f.family));
  const usedProperties = [...properties.entries()].filter(([name]) => needed.has(name) || subtreeText.includes(name));

  const out: string[] = [];
  if (layerStatements.length) out.push(layerStatements.join('\n'));
  if (usedProperties.length) out.push(usedProperties.map(([, t]) => t).join('\n'));
  if (usedFonts.length) out.push([...new Set(usedFonts.map((f) => f.text))].join('\n'));
  out.push(emitItems(resolved));
  if (usedKeyframes.length) out.push(emitItems(usedKeyframes.map(([, i]) => i)));

  const classed = elements.filter((e) => (e.getAttribute('class') ?? '').trim());
  const coverage = classed.length ? classed.filter((e) => matchedEls.has(e)).length / classed.length : 1;

  return {
    css: out.filter(Boolean).join('\n\n'),
    stats: {
      mode: 'rules',
      sheets: sheets.readable.length,
      unreadable: sheets.unreadable.length,
      refetched: sheets.refetched,
      rulesScanned: scanned,
      rulesMatched: resolved.length - contextCount,
      contextRules: contextCount,
      keyframes: usedKeyframes.length,
      fontFaces: usedFonts.length,
      coverage: Math.round(coverage * 100) / 100,
      elements: elements.length,
      ms: Math.round(performance.now() - started),
    },
  };
}

/** Prints items in order, merging neighbours that share the same wrappers. */
function emitItems(items: Item[]): string {
  const blocks: string[] = [];
  let i = 0;
  while (i < items.length) {
    const wrappers = items[i]!.wrappers;
    const group: string[] = [];
    while (i < items.length && sameWrappers(items[i]!.wrappers, wrappers)) group.push(items[i++]!.text);
    let text = group.join('\n\n');
    for (let w = wrappers.length - 1; w >= 0; w--) text = `${wrappers[w]} {\n${indent(text, 1)}\n}`;
    blocks.push(text);
  }
  return blocks.join('\n\n');
}

function sameWrappers(a: string[], b: string[]): boolean {
  return a.length === b.length && a.every((w, i) => w === b[i]);
}

// Computed mode -------------------------------------------------------------

const SKIP_PROPS = new Set([
  'inline-size',
  'block-size',
  'min-inline-size',
  'max-inline-size',
  'min-block-size',
  'max-block-size',
  'perspective-origin',
  'transform-origin',
  'transition-behavior',
  'animation-composition',
  'animation-timeline',
  'animation-range-start',
  'animation-range-end',
  'view-timeline-axis',
  'view-timeline-inset',
  'view-timeline-name',
  'scroll-timeline-axis',
  'scroll-timeline-name',
  'timeline-scope',
  'anchor-name',
  'anchor-scope',
  'position-anchor',
  'cx',
  'cy',
  'r',
  'rx',
  'ry',
  'x',
  'y',
  'd',
  'width',
  'height',
  'top',
  'right',
  'bottom',
  'left',
]);
const LOGICAL = /^(margin|padding|border|inset|overflow|scroll-margin|scroll-padding|contain-intrinsic)-(block|inline)|^border-(start|end)-(start|end)-radius|^inset$|^contain-intrinsic-(block|inline)-size/;
const WEBKIT_KEEP = new Set([
  '-webkit-text-fill-color',
  '-webkit-background-clip',
  '-webkit-line-clamp',
  '-webkit-box-orient',
  '-webkit-text-stroke-color',
  '-webkit-text-stroke-width',
  '-webkit-font-smoothing',
  '-webkit-mask-image',
  '-webkit-mask-size',
  '-webkit-mask-position',
  '-webkit-mask-repeat',
]);
const REPLACED = new Set(['IMG', 'VIDEO', 'CANVAS', 'IFRAME', 'SVG', 'svg', 'PICTURE', 'INPUT', 'TEXTAREA', 'SELECT', 'OBJECT', 'EMBED']);

type Snapshot = Map<string, string>;

function snapshot(cs: CSSStyleDeclaration): Snapshot {
  const map: Snapshot = new Map();
  for (let i = 0; i < cs.length; i++) {
    const name = cs[i]!;
    map.set(name, cs.getPropertyValue(name));
  }
  return map;
}

/** Attributes that change the browser's own styles for an element. */
const UA_ATTRIBUTES = ['href', 'type', 'open', 'hidden', 'multiple', 'size', 'controls', 'dir'];

class Defaults {
  private frame: HTMLIFrameElement | null = null;
  private cache = new Map<string, Snapshot>();

  async open(): Promise<void> {
    const frame = document.createElement('iframe');
    frame.setAttribute('aria-hidden', 'true');
    frame.tabIndex = -1;
    frame.style.cssText = 'position:fixed!important;width:10px!important;height:10px!important;left:-100px!important;top:-100px!important;border:0!important;visibility:hidden!important;pointer-events:none!important';
    frame.srcdoc = '<!doctype html><title></title>';
    const loaded = new Promise<void>((resolve) => {
      frame.addEventListener('load', () => resolve(), { once: true });
      setTimeout(resolve, 1500);
    });
    (document.body ?? document.documentElement).appendChild(frame);
    await loaded;
    this.frame = frame;
  }

  get(el: Element): Snapshot {
    const doc = this.frame?.contentDocument;
    // Browser styles depend on some attributes too: a link only gets its
    // underline with an href, an input looks different per type.
    const uaAttrs = UA_ATTRIBUTES.filter((a) => el.hasAttribute(a)).map((a) => [a, a === 'href' ? '#' : (el.getAttribute(a) ?? '')] as const);
    const key = `${el.namespaceURI}|${el.localName}|${uaAttrs.map(([a, v]) => `${a}=${v}`).join(',')}`;
    const hit = this.cache.get(key);
    if (hit) return hit;
    if (!doc?.body) return new Map();
    let probe: Element;
    let holder: Element = doc.body;
    if (el.namespaceURI === 'http://www.w3.org/2000/svg' && el.localName !== 'svg') {
      holder = doc.createElementNS('http://www.w3.org/2000/svg', 'svg');
      doc.body.appendChild(holder);
      probe = doc.createElementNS('http://www.w3.org/2000/svg', el.localName);
    } else {
      probe = el.namespaceURI === 'http://www.w3.org/1999/xhtml' ? doc.createElement(el.localName) : doc.createElementNS(el.namespaceURI, el.localName);
    }
    for (const [a, v] of uaAttrs) probe.setAttribute(a, v);
    holder.appendChild(probe);
    const snap = snapshot(doc.defaultView!.getComputedStyle(probe));
    probe.remove();
    if (holder !== doc.body) holder.remove();
    this.cache.set(key, snap);
    return snap;
  }

  pseudo(): Snapshot {
    const doc = this.frame?.contentDocument;
    if (!doc?.body) return new Map();
    const span = doc.createElement('span');
    doc.body.appendChild(span);
    const snap = snapshot(doc.defaultView!.getComputedStyle(span));
    span.remove();
    return snap;
  }

  close() {
    this.frame?.remove();
    this.frame = null;
  }
}

function keepProperty(name: string): boolean {
  if (name.startsWith('--')) return false;
  if (SKIP_PROPS.has(name) || LOGICAL.test(name)) return false;
  if (name.startsWith('-webkit-') && !WEBKIT_KEEP.has(name) && !INHERITED.has(name)) return false;
  return true;
}

function sizeDeclarations(el: Element, cs: CSSStyleDeclaration): string[] {
  const out: string[] = [];
  const rect = el.getBoundingClientRect();
  const replaced = REPLACED.has(el.tagName);
  const positioned = cs.position === 'absolute' || cs.position === 'fixed';
  const empty = !el.firstElementChild && !(el.textContent ?? '').trim();
  const inlineBlock = /^inline-(block|flex|grid)$/.test(cs.display);
  if (replaced || positioned || empty || inlineBlock) {
    if (rect.width) out.push(`width: ${cs.width}`);
    if (rect.height) out.push(`height: ${cs.height}`);
  }
  if (positioned || cs.position === 'relative' || cs.position === 'sticky') {
    for (const side of ['top', 'right', 'bottom', 'left'] as const) {
      const v = cs.getPropertyValue(side);
      if (v && v !== 'auto') out.push(`${side}: ${v}`);
    }
  }
  return out;
}

/**
 * Computed values hold absolute url()s (a custom property keeps image-set strings, and any string
 * address, as written); drop secret query parameters from them too.
 */
const withCleanUrls = (value: string) => (/url\(|image-set\(|\/\/|[?#]/i.test(value) ? absoluteCssUrls(value, document.baseURI) : value);

export async function computedCss(root: Element, pairs: Map<Element, Element>, sheets: LoadedSheets, maxElements = 3000): Promise<CssResult> {
  const started = performance.now();
  const defaults = new Defaults();
  await defaults.open();
  const blocks: string[] = [];
  let index = 0;
  const parentStyles = new Map<Element, Snapshot>();
  const usedFamilies = new Set<string>();

  try {
    const pseudoDefaults = defaults.pseudo();
    for (const [original, clone] of pairs) {
      if (index >= maxElements) break;
      const cs = getComputedStyle(original);
      const snap = snapshot(cs);
      parentStyles.set(original, snap);
      for (const f of splitFontFamily(cs.fontFamily)) usedFamilies.add(f.toLowerCase());
      const base = defaults.get(original);
      const parentSnap = original === root ? null : original.parentElement ? parentStyles.get(original.parentElement) : null;
      const decls: string[] = [];
      for (const [name, value] of snap) {
        if (!keepProperty(name)) continue;
        if (INHERITED.has(name) && parentSnap) {
          if (parentSnap.get(name) === value) continue; // inherited, the parent rule covers it
        } else if (base.get(name) === value) continue;
        decls.push(`${name}: ${withCleanUrls(value)}`);
      }
      decls.push(...sizeDeclarations(original, cs));
      const cls = `cv-${++index}`;
      clone.setAttribute('class', `${clone.getAttribute('class') ?? ''} ${cls}`.trim());
      const rule = formatRule(`.${cls}`, decls);
      if (rule) blocks.push(rule);

      for (const pseudo of ['::before', '::after'] as const) {
        const ps = getComputedStyle(original, pseudo);
        if (!ps.content || ps.content === 'none' || ps.content === 'normal') continue;
        const pDecls: string[] = [];
        const pSnap = snapshot(ps);
        for (const [name, value] of pSnap) {
          if (!keepProperty(name) && name !== 'width' && name !== 'height') continue;
          if (INHERITED.has(name) ? snap.get(name) === value : pseudoDefaults.get(name) === value) continue;
          pDecls.push(`${name}: ${withCleanUrls(value)}`);
        }
        const pr = formatRule(`.${cls}${pseudo}`, pDecls);
        if (pr) blocks.push(pr);
      }
    }
  } finally {
    defaults.close();
  }

  // Keyframes: from readable sheets, else rebuilt from running animations.
  const names = new Set<string>();
  for (const block of blocks) {
    const m = block.match(/animation-name: ([^;\n]+)/g);
    if (m) for (const decl of m) for (const n of decl.slice(16).split(',')) if (n.trim() !== 'none') names.add(n.trim());
  }
  const keyframeTexts = new Map<string, string>();
  const fontFaces: string[] = [];
  for (const source of sheets.readable) {
    const visit = (rules: CSSRuleList) => {
      for (const rule of rules) {
        if (rule instanceof CSSKeyframesRule && names.has(rule.name)) keyframeTexts.set(rule.name, absoluteCssUrls(rule.cssText, source.base));
        else if (rule instanceof CSSFontFaceRule) {
          const family = rule.style.getPropertyValue('font-family').replace(/["']/g, '').trim().toLowerCase();
          if (usedFamilies.has(family)) fontFaces.push(absoluteCssUrls(rule.cssText, source.base));
        } else if ('cssRules' in rule && (rule as CSSGroupingRule).cssRules) visit((rule as CSSGroupingRule).cssRules);
      }
    };
    try {
      visit(source.sheet.cssRules);
    } catch {
      // ignore
    }
  }
  for (const animation of root.getAnimations({ subtree: true })) {
    if (!(animation instanceof CSSAnimation) || keyframeTexts.has(animation.animationName)) continue;
    const effect = animation.effect as KeyframeEffect | null;
    if (!effect) continue;
    const frames = effect.getKeyframes().map((frame) => {
      const props = Object.entries(frame)
        .filter(([k]) => !['offset', 'computedOffset', 'easing', 'composite'].includes(k))
        .map(([k, v]) => `${kebab(k)}: ${withCleanUrls(String(v))}`);
      const offset = Math.round((frame.computedOffset ?? 0) * 1000) / 10;
      return formatRule(`${offset}%`, props);
    });
    // Escaped: a name is any string, and written as it is it could hold rules of its own.
    keyframeTexts.set(animation.animationName, `@keyframes ${CSS.escape(animation.animationName)} {\n${indent(frames.join('\n'), 1)}\n}`);
  }

  const out = [...new Set(fontFaces), ...blocks, ...keyframeTexts.values()].join('\n\n');
  return {
    css: out,
    stats: {
      mode: 'computed',
      sheets: sheets.readable.length,
      unreadable: sheets.unreadable.length,
      refetched: sheets.refetched,
      rulesScanned: 0,
      rulesMatched: blocks.length,
      contextRules: 0,
      keyframes: keyframeTexts.size,
      fontFaces: new Set(fontFaces).size,
      coverage: 1,
      elements: Math.min(index, pairs.size),
      ms: Math.round(performance.now() - started),
    },
  };
}

/** Background colour behind the element, for the page context rule. */
export function backdropColour(el: Element): string {
  let p: Element | null = el.parentElement;
  while (p) {
    const bg = getComputedStyle(p).backgroundColor;
    if (bg && bg !== 'transparent' && !/rgba\([^)]*,\s*0\)$/.test(bg)) return bg;
    p = p.parentElement;
  }
  return 'rgb(255, 255, 255)';
}

export function cssHeader(source: string, stats: CssStats): string {
  const how =
    stats.mode === 'rules'
      ? `Author rules: ${stats.rulesMatched} rules and ${stats.contextRules} page context rules from ${stats.sheets} stylesheets.`
      : `Computed values: the page CSS could not be read (${stats.unreadable} stylesheets blocked), so each element has a cv class with its computed style.`;
  return `/*\n  Saved with CreativeVault from ${source.replace(/\*\//g, '* /')}\n  ${how}\n*/`;
}
