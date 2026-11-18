// Pictures inside frames from the same site: a code playground's result, an
// editor's preview, a page written into an <iframe>. The content script runs
// in the top page, and the browser lets it read such a frame's document, so
// Image mode looks inside it and saves the picture there. Frames from another
// site stay closed to it, as Chrome keeps them.

const SVG_NS = 'http://www.w3.org/2000/svg';

/** An <svg> element from any document (instanceof fails across frames: each has its own SVGSVGElement). */
export const isSvg = (el: Element): el is SVGSVGElement => el.localName === 'svg' && el.namespaceURI === SVG_NS;
/** An <img> element from any document. */
export const isImg = (el: Element): el is HTMLImageElement => el.localName === 'img' && el.namespaceURI === 'http://www.w3.org/1999/xhtml';

const isFrame = (el: Element): el is HTMLIFrameElement => el.localName === 'iframe' || el.localName === 'frame';

/** The computed style of an element, from its own window. */
export function styleOf(el: Element): CSSStyleDeclaration {
  return (el.ownerDocument.defaultView ?? window).getComputedStyle(el);
}

/** Where a frame's page starts in the window that holds the frame: inside its border and padding. */
function contentOrigin(frame: Element): { x: number; y: number } {
  const r = frame.getBoundingClientRect();
  const cs = styleOf(frame);
  return { x: r.left + frame.clientLeft + (parseFloat(cs.paddingLeft) || 0), y: r.top + frame.clientTop + (parseFloat(cs.paddingTop) || 0) };
}

/** How far a document's own window is from the top window, through every frame on the way. Null when one is not reachable. */
function offsetInTop(doc: Document): { x: number; y: number } | null {
  let x = 0;
  let y = 0;
  let view: Window | null = doc.defaultView;
  while (view && view !== window) {
    const frame = view.frameElement;
    if (!frame) return null;
    const o = contentOrigin(frame);
    x += o.x;
    y += o.y;
    view = frame.ownerDocument.defaultView;
  }
  return { x, y };
}

/** An element's border box in the top window: its own rectangle, moved by the frames it sits in. */
export function rectInTop(el: Element): DOMRect {
  const r = el.getBoundingClientRect();
  if (!el.ownerDocument || el.ownerDocument === document) return r;
  const o = offsetInTop(el.ownerDocument);
  return o ? new DOMRect(r.x + o.x, r.y + o.y, r.width, r.height) : r;
}

/** The document inside a frame, or null when it belongs to another site or has none yet. */
function frameDocument(frame: Element): Document | null {
  if (!isFrame(frame)) return null;
  try {
    return frame.contentDocument;
  } catch {
    return null;
  }
}

/**
 * Every element at a point of the top window, top first, looking into the
 * frames from this site that cover it: the frame's own elements come before
 * the frame. `stack` is what the top page has there (elementsFromPoint).
 */
export function elementsThroughFrames(stack: Element[], x: number, y: number, depth = 3): Element[] {
  const frame = stack[0];
  const doc = frame && depth > 0 ? frameDocument(frame) : null;
  if (!frame || !doc) return stack;
  const o = contentOrigin(frame);
  const inner = doc.elementsFromPoint(x - o.x, y - o.y);
  if (!inner.length) return stack;
  return [...elementsThroughFrames(inner, x - o.x, y - o.y, depth - 1), ...stack];
}
