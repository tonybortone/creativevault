import Foundation

/// The script the app runs over an offscreen render of a save's code, in its own content world
/// while the page's own JavaScript stays off. It reads boxes, computed styles and the lines of
/// every text node, and returns one JSON string in the `DesignLayout` format.
///
/// It is a raw string, so the app needs no resource bundle. It never fetches, imports or
/// evaluates anything, and never waits for an animation frame (the page is hidden). The only
/// DOM changes are the part's width and a short lived probe element. DOM methods are called
/// through their prototypes, so a saved form or image whose `name` matches a method cannot
/// shadow it.
public enum DesignWalker {
    public static let maxElements = 4000
    public static let maxLines = 6000
    public static let maxTokens = 60000
    public static let maxLineChars = 10000
    public static let maxText = 2_000_000
    /// Pages and parts stop here, in CSS pixels.
    public static let maxCutHeight = 16384.0

    /// The arguments `source` reads. A zero `forceWidth` keeps the part's own width.
    public static func arguments(forceWidth: Double?, page: Bool, cutHeight: Double) -> [String: Any] {
        [
            "props": CSSTable.properties,
            "initial": CSSTable.initial,
            "always": CSSTable.always,
            "forceWidth": forceWidth ?? 0,
            "page": page,
            "cutHeight": cutHeight,
            "maxElements": maxElements,
            "maxLines": maxLines,
            "maxTokens": maxTokens,
            "maxLineChars": maxLineChars,
            "maxText": maxText,
        ]
    }

    public static let source = #"""
    "use strict";
    const SVG_NS = 'http://www.w3.org/2000/svg';
    const getter = (proto, name) => { const d = Object.getOwnPropertyDescriptor(proto, name); return d && d.get ? (o) => d.get.call(o) : () => undefined; };
    const method = (proto, name) => { const f = proto[name]; return (o, ...rest) => f.apply(o, rest); };
    const bodyOf = getter(Document.prototype, 'body');
    const fontsOf = getter(Document.prototype, 'fonts');
    const docElement = getter(Document.prototype, 'documentElement');
    const tagOf = getter(Element.prototype, 'localName');
    const nsOf = getter(Element.prototype, 'namespaceURI');
    const idOf = getter(Element.prototype, 'id');
    const classesOf = getter(Element.prototype, 'classList');
    const kidsOf = getter(Element.prototype, 'children');
    const nodesOf = getter(Node.prototype, 'childNodes');
    const typeOf = getter(Node.prototype, 'nodeType');
    const parentOf = getter(Node.prototype, 'parentNode');
    const dataOf = getter(CharacterData.prototype, 'data');
    const htmlStyleOf = getter(HTMLElement.prototype, 'style');
    const imageSrcOf = getter(HTMLImageElement.prototype, 'currentSrc');
    const scrollHeightOf = getter(Element.prototype, 'scrollHeight');
    const isShown = typeof Element.prototype.checkVisibility === 'function' ? method(Element.prototype, 'checkVisibility') : null;
    const rectOf = method(Element.prototype, 'getBoundingClientRect');
    const rectsOf = method(Element.prototype, 'getClientRects');
    const attrOf = method(Element.prototype, 'getAttribute');
    const setAttr = method(Element.prototype, 'setAttribute');
    const removeAttr = method(Element.prototype, 'removeAttribute');
    const hasAttr = method(Element.prototype, 'hasAttribute');
    const attrNamesOf = method(Element.prototype, 'getAttributeNames');
    const queryAll = method(Element.prototype, 'querySelectorAll');
    const queryOne = method(Element.prototype, 'querySelector');
    const insertBefore = method(Node.prototype, 'insertBefore');
    const appendChild = method(Node.prototype, 'appendChild');
    const prependTo = method(Element.prototype, 'prepend');
    const removeNode = method(Element.prototype, 'remove');
    const cloneOf = method(Node.prototype, 'cloneNode');
    const byId = method(Document.prototype, 'getElementById');
    const makeElement = (name) => Document.prototype.createElement.call(document, name);
    const makeElementNS = (ns, name) => Document.prototype.createElementNS.call(document, ns, name);
    const makeRange = () => Document.prototype.createRange.call(document);
    const styleOf = (el) => getComputedStyle(el);
    const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const round = (v) => Math.round(v * 100) / 100;

    const SKIP = new Set(['head', 'script', 'style', 'template', 'noscript', 'meta', 'link', 'title', 'base']);
    const LEAF = new Set(['img', 'video', 'iframe', 'canvas', 'input', 'textarea', 'select', 'audio', 'object', 'embed']);
    const ATTRS = new Set(['href', 'src', 'alt', 'title', 'role', 'aria-label', 'type', 'name', 'placeholder', 'poster', 'target', 'width', 'height']);
    const URL_ATTRS = new Set(['href', 'src', 'poster']);
    const PAINT = ['fill', 'stroke', 'stroke-width', 'opacity', 'fill-opacity', 'stroke-opacity', 'fill-rule', 'stroke-linecap', 'stroke-linejoin', 'stroke-dasharray'];
    const PAINT_INITIAL = { 'fill': 'rgb(0, 0, 0)', 'stroke': 'none', 'stroke-width': '1px', 'opacity': '1', 'fill-opacity': '1', 'stroke-opacity': '1', 'fill-rule': 'nonzero', 'stroke-linecap': 'butt', 'stroke-linejoin': 'miter', 'stroke-dasharray': 'none' };
    const TEXT_PAINT = ['font-family', 'font-size', 'font-weight', 'font-style', 'letter-spacing'];
    const MAX_SVG = 200 * 1024;

    let truncated = false, elementCount = 0, tokenCount = 0, lineCount = 0, textChars = 0, svgCount = 0;
    const metrics = new Map();
    let canvasContext = null;

    if (fontsOf(document)) await Promise.race([fontsOf(document).ready, sleep(1500)]);

    const body = () => bodyOf(document) || docElement(document);

    function styled(el) {
      const parent = parentOf(el);
      if (!parent) return false;
      const a = styleOf(el);
      const BOX = ['display', 'padding-top', 'padding-left', 'margin-top', 'border-top-width', 'background-color',
        'background-image', 'box-shadow', 'max-width', 'min-height', 'position', 'border-top-left-radius'];
      const values = BOX.map((p) => a.getPropertyValue(p));
      const probe = nsOf(el) === SVG_NS ? makeElementNS(SVG_NS, tagOf(el)) : makeElement(tagOf(el));
      insertBefore(parent, probe, el);
      const b = styleOf(probe);
      const differs = BOX.some((p, i) => b.getPropertyValue(p) !== values[i]);
      removeNode(probe);
      return differs;
    }

    function findRoot() {
      if (page) return body();
      const start = body();
      const marked = queryOne(start, '[data-cv-part]');
      if (marked) return marked;
      for (const e of queryAll(start, '*')) {
        for (const c of classesOf(e)) if (/^cv-\d+$/.test(c)) return e;
      }
      let el = start;
      for (;;) {
        const kids = [...kidsOf(el)].filter((k) => !SKIP.has(tagOf(k)));
        const text = [...nodesOf(el)].some((n) => typeOf(n) === 3 && dataOf(n).trim());
        if (el !== start && (kids.length !== 1 || text || styled(el))) return el;
        if (kids.length !== 1) return el;
        el = kids[0];
      }
    }

    const root = findRoot();
    if (forceWidth > 0) {
      const style = root instanceof HTMLElement ? htmlStyleOf(root) : root.style;
      style.setProperty('width', forceWidth + 'px', 'important');
      style.setProperty('box-sizing', 'border-box', 'important');
      style.setProperty('max-width', 'none', 'important');
      style.setProperty('min-width', '0px', 'important');
      style.setProperty('margin-left', '0px', 'important');
      style.setProperty('margin-right', '0px', 'important');
    }
    const R = rectOf(root);
    const rel = (r) => [round(r.left - R.left), round(r.top - R.top), round(r.width), round(r.height)];

    function alphaOf(colour) {
      if (!colour || colour === 'transparent') return 0;
      const m = /rgba\([^)]*,\s*([\d.]+)\s*\)/.exec(colour);
      if (m) return parseFloat(m[1]);
      const slash = /\/\s*([\d.]+)(%?)\s*\)/.exec(colour);
      if (slash) return parseFloat(slash[1]) / (slash[2] ? 100 : 1);
      return 1;
    }

    function hidden(st, r) {
      if (st.getPropertyValue('clip') === 'rect(0px, 0px, 0px, 0px)') return true;
      if (st.getPropertyValue('clip-path') === 'inset(50%)') return true;
      const overflow = st.getPropertyValue('overflow-x') !== 'visible' || st.getPropertyValue('overflow-y') !== 'visible' || st.getPropertyValue('overflow') === 'hidden';
      return r.width <= 1 && r.height <= 1 && overflow;
    }

    function ownPaint(st) {
      if (alphaOf(st.getPropertyValue('background-color')) > 0) return true;
      if (st.getPropertyValue('background-image') !== 'none') return true;
      for (const side of ['top', 'right', 'bottom', 'left']) {
        const style = st.getPropertyValue('border-' + side + '-style');
        if (style !== 'none' && style !== 'hidden' && parseFloat(st.getPropertyValue('border-' + side + '-width')) > 0) return true;
      }
      return st.getPropertyValue('box-shadow') !== 'none';
    }

    function transformed(st) {
      const t = st.getPropertyValue('transform');
      if (t && t !== 'none' && !/^matrix\(1, 0, 0, 1, [^,]+, [^,]+\)$/.test(t)) return true;
      const rotate = st.getPropertyValue('rotate'), scale = st.getPropertyValue('scale');
      return (rotate && rotate !== 'none') || (scale && scale !== 'none');
    }

    function attributes(el, tag) {
      const out = {};
      for (const name of attrNamesOf(el)) {
        if (!ATTRS.has(name) && !name.startsWith('aria-')) continue;
        const value = attrOf(el, name);
        if (value == null) continue;
        out[name] = value.slice(0, URL_ATTRS.has(name) ? 4096 : 200);
      }
      if (tag === 'img') {
        const src = imageSrcOf(el) || attrOf(el, 'src') || '';
        if (/^data:image\/(png|jpeg|gif|webp);base64,/i.test(src) && src.length <= 4 * 1024 * 1024) out.src = src;
        else if (src && !src.startsWith('data:')) out.src = src.slice(0, 4096);
        else delete out.src;
      }
      return out;
    }

    function styles(st) {
      const out = {};
      for (const p of props) {
        const v = st.getPropertyValue(p);
        if (v !== initial[p]) out[p] = v;
      }
      for (const p of always) out[p] = st.getPropertyValue(p);
      return out;
    }

    // Writes the computed paint of an original element and its subtree on the copy, as
    // presentation attributes, then drops class and style, which lose their CSS outside the
    // page. `rootParent` is the style the copy's root inherits from, or null for the initial
    // values.
    function paintCopies(original, clone, rootParent) {
      const originals = [original, ...queryAll(original, '*')];
      const copies = [clone, ...queryAll(clone, '*')];
      originals.forEach((o, i) => {
        const copy = copies[i];
        if (!copy) return;
        const st = styleOf(o);
        const parent = i === 0 ? rootParent : styleOf(parentOf(o));
        const tag = tagOf(o);
        const list = tag === 'text' || tag === 'tspan' ? PAINT.concat(TEXT_PAINT) : PAINT;
        for (const p of list) {
          const v = st.getPropertyValue(p);
          if (!v) continue;
          const inheritedValue = p === 'opacity' ? PAINT_INITIAL[p] : (parent ? parent.getPropertyValue(p) : PAINT_INITIAL[p]);
          if (v !== inheritedValue || hasAttr(copy, p)) setAttr(copy, p, v);
        }
        if (tag === 'stop') {
          setAttr(copy, 'stop-color', st.getPropertyValue('stop-color'));
          setAttr(copy, 'stop-opacity', st.getPropertyValue('stop-opacity'));
        }
        if (st.getPropertyValue('display') === 'none' && i > 0) setAttr(copy, 'display', 'none');
        // Only where the element itself sets it: a sprite sheet hidden this way still lends
        // its symbols to visible icons.
        const visibility = st.getPropertyValue('visibility');
        if (visibility !== (parent ? parent.getPropertyValue('visibility') : 'visible')) setAttr(copy, 'visibility', visibility);
        removeAttr(copy, 'class');
        removeAttr(copy, 'style');
      });
    }

    function svgMarkup(svg) {
      const clone = cloneOf(svg, true);
      const prefix = 'cv' + (++svgCount) + '-';
      // Sprites: copy the symbols a <use> points to from elsewhere in the document, with the
      // paint their own CSS gives them. A use instance inherits from the use, not from the
      // sprite sheet, so a symbol's root compares with the sheet it sits in.
      const defs = makeElementNS(SVG_NS, 'defs');
      const seen = new Set();
      for (const use of queryAll(clone, 'use')) {
        const ref = attrOf(use, 'href') || attrOf(use, 'xlink:href') || '';
        if (!ref.startsWith('#')) continue;
        const id = ref.slice(1);
        if (seen.has(id)) continue;
        let inside = false;
        for (const e of queryAll(clone, '[id]')) if (idOf(e) === id) { inside = true; break; }
        if (inside) continue;
        const target = byId(document, id);
        if (!target) continue;
        seen.add(id);
        const copy = cloneOf(target, true);
        const holder = parentOf(target);
        paintCopies(target, copy, holder && typeOf(holder) === 1 ? styleOf(holder) : null);
        appendChild(defs, copy);
      }
      paintCopies(svg, clone, null);
      if (defs.childNodes.length) prependTo(clone, defs);
      // Own ids, so two icons on one page never share a gradient or clip path.
      const ids = new Set();
      for (const e of [clone, ...queryAll(clone, '[id]')]) {
        const id = attrOf(e, 'id');
        if (id) { ids.add(id); setAttr(e, 'id', prefix + id); }
      }
      const fix = (v) => v
        .replace(/url\(\s*["']?#([^"')\s]+)["']?\s*\)/g, (m, id) => ids.has(id) ? 'url(#' + prefix + id + ')' : m)
        .replace(/^#(.+)$/, (m, id) => ids.has(id) ? '#' + prefix + id : m);
      for (const e of [clone, ...queryAll(clone, '*')]) {
        for (const name of attrNamesOf(e)) {
          if (name === 'id') continue;
          const v = attrOf(e, name);
          if (v && v.includes('#')) setAttr(e, name, fix(v));
        }
      }
      const markup = new XMLSerializer().serializeToString(clone);
      return markup.length > MAX_SVG ? null : markup;
    }

    function fontMetrics(st) {
      const font = st.getPropertyValue('font-style') + ' ' + st.getPropertyValue('font-weight') + ' ' + st.getPropertyValue('font-size') + ' ' + st.getPropertyValue('font-family');
      let m = metrics.get(font);
      if (m) return m;
      if (!canvasContext) canvasContext = makeElement('canvas').getContext('2d');
      canvasContext.font = font;
      const measured = canvasContext.measureText('Hg');
      m = { a: measured.fontBoundingBoxAscent || 0, d: measured.fontBoundingBoxDescent || 0 };
      metrics.set(font, m);
      return m;
    }

    function transform(text, mode) {
      if (mode === 'uppercase') return text.toUpperCase();
      if (mode === 'lowercase') return text.toLowerCase();
      if (mode === 'capitalize') return text.replace(/(^|\s)(\S)/g, (m, space, ch) => space + ch.toUpperCase());
      return text;
    }

    function textRun(tn, st) {
      if (st.getPropertyValue('visibility') !== 'visible') return null;
      const data = dataOf(tn);
      const preserve = /^(pre|pre-wrap|break-spaces)$/.test(st.getPropertyValue('white-space'));
      if (!preserve && !data.trim()) return null;
      if (textChars + data.length > maxText) { truncated = true; return null; }
      textChars += data.length;
      const range = makeRange();
      const tokens = [];
      let word = 0;
      for (const m of data.matchAll(preserve ? /\S+|[ \t]+/g : /\S+/g)) {
        if (++tokenCount > maxTokens) { truncated = true; break; }
        word++;
        range.setStart(tn, m.index);
        range.setEnd(tn, m.index + m[0].length);
        const rects = [...range.getClientRects()].filter((r) => r.width > 0);
        if (rects.length === 1) tokens.push({ s: m.index, e: m.index + m[0].length, r: rects[0], w: word });
        else if (rects.length > 1) {
          // A word broken across lines: one token per character, glued back together.
          let i = m.index;
          for (const ch of m[0]) {
            range.setStart(tn, i);
            range.setEnd(tn, i + ch.length);
            const c = [...range.getClientRects()].find((r) => r.width > 0);
            if (c) tokens.push({ s: i, e: i + ch.length, r: c, w: word, glue: true });
            i += ch.length;
          }
        }
      }
      const rows = [];
      let row = null;
      for (const t of tokens) {
        const newRow = !row || t.r.top >= row.top + row.h / 2 || (t.r.top > row.top + 1 && t.r.left < row.lastLeft - 0.5);
        if (newRow) {
          row = { tokens: [], top: t.r.top, h: t.r.height, lastLeft: t.r.left };
          rows.push(row);
        }
        row.tokens.push(t);
        row.lastLeft = t.r.left;
      }
      const lines = [];
      const m = fontMetrics(st);
      const mode = st.getPropertyValue('text-transform');
      for (const row of rows) {
        const first = row.tokens[0], last = row.tokens[row.tokens.length - 1];
        if (first.r.top - R.top >= cutHeight) { truncated = true; break; }
        if (++lineCount > maxLines) { truncated = true; break; }
        let text;
        if (preserve) text = data.slice(first.s, last.e);
        else {
          text = '';
          let previous = null;
          for (const t of row.tokens) {
            if (previous) text += previous.w === t.w ? '' : ' ';
            text += data.slice(t.s, t.e);
            previous = t;
          }
        }
        text = transform(text, mode).slice(0, maxLineChars);
        let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
        for (const t of row.tokens) {
          left = Math.min(left, t.r.left); top = Math.min(top, t.r.top);
          right = Math.max(right, t.r.right); bottom = Math.max(bottom, t.r.bottom);
        }
        const h = first.r.height, sum = m.a + m.d;
        const ascent = sum > 0 ? (Math.abs(h - sum) <= 1.5 ? m.a : h * m.a / sum) : h * 0.8;
        lines.push({ s: text, r: [round(left - R.left), round(top - R.top), round(right - left), round(bottom - top)], b: round(first.r.top + ascent - R.top) });
      }
      if (!lines.length) return null;
      return { t: 'x', lead: /^\s/.test(data), trail: /\s$/.test(data), l: lines };
    }

    function element(el, isRoot) {
      const tag = tagOf(el);
      if (SKIP.has(tag)) return null;
      const st = styleOf(el);
      if (st.getPropertyValue('display') === 'none') return null;
      const rect = rectOf(el);
      if (!isRoot && hidden(st, rect)) return null;
      // Laid out but never painted, such as the content of a closed details element.
      if (!isRoot && isShown && st.getPropertyValue('display') !== 'contents' && !isShown(el)) return null;
      if (!isRoot && rect.top - R.top >= cutHeight) { truncated = true; return null; }
      if (++elementCount > maxElements) { truncated = true; return null; }
      const node = { t: 'e', tag, id: idOf(el) || '', cls: [...classesOf(el)], a: attributes(el, tag), r: rel(rect), s: styles(st) };
      if (transformed(st)) node.xf = true;
      if (st.getPropertyValue('display') === 'inline' && ownPaint(st)) {
        node.fr = [...rectsOf(el)].filter((r) => r.width > 0 || r.height > 0).map(rel);
      }
      if (nsOf(el) === SVG_NS && tag === 'svg') {
        const markup = svgMarkup(el);
        if (markup) node.svg = markup;
        node.k = [];
        return node;
      }
      if (LEAF.has(tag) || nsOf(el) !== 'http://www.w3.org/1999/xhtml') { node.k = []; return node; }
      const kids = [];
      // A closed details element shows only its first summary.
      const closed = tag === 'details' && !hasAttr(el, 'open');
      let summary = null;
      if (closed) for (const k of kidsOf(el)) if (tagOf(k) === 'summary') { summary = k; break; }
      for (const child of nodesOf(el)) {
        if (elementCount > maxElements) break;
        if (closed && child !== summary) continue;
        const type = typeOf(child);
        if (type === 1) { const n = element(child, false); if (n) kids.push(n); }
        else if (type === 3) { const t = textRun(child, st); if (t) kids.push(t); }
      }
      node.k = kids;
      return node;
    }

    function backdrop() {
      for (const el of [bodyOf(document), docElement(document)]) {
        if (!el) continue;
        const colour = styleOf(el).getPropertyValue('background-color');
        if (alphaOf(colour) >= 0.999) return colour;
      }
      return null;
    }

    const tree = element(root, true);
    let height = R.height;
    if (page) {
      // A page is as tall as its document, not its body: with html and body at height 100%,
      // the body is one screen while the page runs on below. It stops at the cut, and the
      // body's background covers all of it, as the canvas does in a browser. A scroll height
      // counts only past the viewport, since a shorter document reports the viewport's.
      const doc = docElement(document), b = bodyOf(document);
      const overflow = (h) => h > innerHeight + 1 ? h : 0;
      const full = Math.max(R.height, doc ? overflow(scrollHeightOf(doc)) - (R.top + scrollY) : 0, b ? overflow(scrollHeightOf(b)) : 0);
      if (full > cutHeight) truncated = true;
      height = Math.min(full, cutHeight);
      if (tree) tree.r = [0, 0, round(R.width), round(height)];
    }
    return JSON.stringify({ v: 1, size: [round(R.width), round(height)], origin: [round(R.left + scrollX), round(R.top + scrollY)],
      viewport: [innerWidth, innerHeight], backdrop: backdrop(), truncated, root: tree });
    """#
}
