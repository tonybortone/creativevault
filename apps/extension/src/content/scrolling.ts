// Will this wheel turn scroll the window? While Motion records, the page
// tells the recorder to hold, and hides the red frame and label, just before
// the window scrolls (extension-popup-area-recording 4). Only a scroll of the
// window moves the area: a wheel over a list inside the area scrolls that
// list, which is what the person is recording, so it holds nothing.
//
// Keys are not looked at: Chrome scrolls with them whatever the person last
// clicked into, which the page cannot know, so the scroll event says when
// they moved the window, and the recorder holds the frames just before it.

export type Delta = { dx: number; dy: number };

/** The page counts as still once nothing has scrolled it for this long (ms): wheel turns come every few dozen. */
export const SCROLL_STILL_MS = 150;

const SCROLLS = /^(auto|scroll|overlay)$/;
const KEEPS = /^(contain|none)$/;

/** Does `el` scroll its own content along the way of `d`; can it go further that way; does it keep a turn from going on past it? */
function scroller(el: Element, d: Delta): { scrolls: boolean; further: boolean; keeps: boolean } {
  const style = getComputedStyle(el);
  const y = d.dy !== 0 && SCROLLS.test(style.overflowY) && el.scrollHeight > el.clientHeight + 1;
  const x = d.dx !== 0 && SCROLLS.test(style.overflowX) && el.scrollWidth > el.clientWidth + 1;
  const further = (y && (d.dy > 0 ? el.scrollTop + el.clientHeight < el.scrollHeight - 1 : el.scrollTop > 0)) || (x && (d.dx > 0 ? el.scrollLeft + el.clientWidth < el.scrollWidth - 1 : el.scrollLeft > 0));
  // overscroll-behavior other than auto: the turn never goes on to the window, even at the end.
  const keeps = (axis: 'x' | 'y') => KEEPS.test(style.getPropertyValue(`overscroll-behavior-${axis}`).trim());
  return { scrolls: y || x, further, keeps: (y && keeps('y')) || (x && keeps('x')) };
}

/** Can the window scroll the way of `d`? */
export function windowCanScroll(d: Delta, doc: Document = document): boolean {
  const root = doc.scrollingElement ?? doc.documentElement;
  const win = doc.defaultView ?? window;
  const maxY = root.scrollHeight - root.clientHeight;
  const maxX = root.scrollWidth - root.clientWidth;
  const y = d.dy > 0 ? win.scrollY < maxY - 0.5 : d.dy < 0 ? win.scrollY > 0.5 : false;
  const x = d.dx > 0 ? win.scrollX < maxX - 0.5 : d.dx < 0 ? win.scrollX > 0.5 : false;
  return y || x;
}

/**
 * True when a wheel turn the way of `d` moves the window. `path` is the way
 * the event takes, innermost first, through shadow roots (wheelPath): no
 * element on it can take the turn or keeps it from going on, and the window
 * can scroll.
 */
export function scrollsWindow(path: readonly EventTarget[], d: Delta, doc: Document = document): boolean {
  if (d.dx === 0 && d.dy === 0) return false;
  const root = doc.scrollingElement ?? doc.documentElement;
  for (const at of path) {
    if (!(at instanceof Element)) continue;
    if (at === root || at === doc.body || at === doc.documentElement) break;
    const s = scroller(at, d);
    if (s.scrolls && (s.further || s.keeps)) return false;
  }
  return windowCanScroll(d, doc);
}

/**
 * The way a wheel event takes, innermost first: its composedPath(), which
 * goes into open shadow roots. Inside a closed one the event names only the
 * host, but an extension may look in (`openRoot`), so the element under the
 * pointer in there leads the way.
 */
export function wheelPath(e: Pick<WheelEvent, 'composedPath' | 'clientX' | 'clientY'>, openRoot: (el: Element) => ShadowRoot | null = (el) => el.shadowRoot): EventTarget[] {
  const path: EventTarget[] = e.composedPath();
  let host = path[0] instanceof Element ? path[0] : null;
  for (let depth = 0; host && depth < 8; depth++) {
    const root = openRoot(host);
    const under = root?.elementFromPoint(e.clientX, e.clientY);
    if (!root || !under || under === host || !root.contains(under)) break;
    const inner: EventTarget[] = [];
    for (let at: Node | null = under; at && at !== root; at = at.parentNode) inner.push(at);
    path.unshift(...inner, root);
    host = under;
  }
  return path;
}

/** A wheel turn: which way it scrolls, or null for a pinch or ctrl zoom, which does not. */
export function wheelDelta(e: Pick<WheelEvent, 'deltaX' | 'deltaY' | 'ctrlKey'>): Delta | null {
  if (e.ctrlKey) return null;
  return { dx: Math.sign(e.deltaX), dy: Math.sign(e.deltaY) };
}
