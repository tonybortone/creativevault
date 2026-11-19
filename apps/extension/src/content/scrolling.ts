// Will this wheel turn or key press scroll the window? While Motion records,
// the page tells the recorder to hold, and hides the red frame and label,
// just before the window scrolls (extension-popup-area-recording 4). Only a
// scroll of the window moves the area: a wheel over a list inside the area
// scrolls that list, which is what the person is recording, so it holds
// nothing.

export type Delta = { dx: number; dy: number };

/** The page counts as still once nothing has scrolled it for this long (ms): wheel turns come every few dozen. */
export const SCROLL_STILL_MS = 150;

/** The element, then its parents, through shadow roots. */
function* upFrom(el: Element | null): Generator<Element> {
  for (let at: Element | null = el; at; at = at.parentElement ?? ((at.getRootNode() as ShadowRoot).host ?? null)) yield at;
}

const SCROLLS = /^(auto|scroll|overlay)$/;

/** Can `el` itself scroll its content the way of `d`? */
function canScroll(el: Element, d: Delta): boolean {
  const style = getComputedStyle(el);
  const y = d.dy !== 0 && SCROLLS.test(style.overflowY) && el.scrollHeight > el.clientHeight + 1 && (d.dy > 0 ? el.scrollTop + el.clientHeight < el.scrollHeight - 1 : el.scrollTop > 0);
  const x = d.dx !== 0 && SCROLLS.test(style.overflowX) && el.scrollWidth > el.clientWidth + 1 && (d.dx > 0 ? el.scrollLeft + el.clientWidth < el.scrollWidth - 1 : el.scrollLeft > 0);
  return y || x;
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
 * True when scrolling the way of `d` from `target` moves the window: no
 * element on the way up can take it, and the window can.
 */
export function scrollsWindow(target: Element | null, d: Delta, doc: Document = document): boolean {
  if (d.dx === 0 && d.dy === 0) return false;
  const root = doc.scrollingElement ?? doc.documentElement;
  for (const el of upFrom(target)) {
    if (el === root || el === doc.body || el === doc.documentElement) break;
    if (canScroll(el, d)) return false;
  }
  return windowCanScroll(d, doc);
}

/** A wheel turn: which way it scrolls, or null for a pinch or ctrl zoom, which does not. */
export function wheelDelta(e: Pick<WheelEvent, 'deltaX' | 'deltaY' | 'ctrlKey'>): Delta | null {
  if (e.ctrlKey) return null;
  return { dx: Math.sign(e.deltaX), dy: Math.sign(e.deltaY) };
}

/** What takes Space, so it does not scroll. */
const TAKES_SPACE = 'a[href], button, input, select, textarea, summary, [contenteditable]:not([contenteditable="false"]), [role="button"], [role="checkbox"], [role="link"], [role="menuitem"], [role="option"], [role="radio"], [role="switch"], [role="tab"]';
/** What takes the arrows and the other keys, so they do not scroll. */
const TAKES_KEYS = 'input, select, textarea, [contenteditable]:not([contenteditable="false"])';

/** The way a key scrolls the page when nothing else takes it, or null for a key that does not scroll. */
export function keyDelta(e: Pick<KeyboardEvent, 'key' | 'shiftKey'>, target: Element | null): Delta | null {
  const d: Delta | null = (() => {
    switch (e.key) {
      case 'ArrowDown':
      case 'PageDown':
      case 'End':
        return { dx: 0, dy: 1 };
      case 'ArrowUp':
      case 'PageUp':
      case 'Home':
        return { dx: 0, dy: -1 };
      case 'ArrowRight':
        return { dx: 1, dy: 0 };
      case 'ArrowLeft':
        return { dx: -1, dy: 0 };
      case ' ':
      case 'Spacebar':
        return { dx: 0, dy: e.shiftKey ? -1 : 1 };
      default:
        return null;
    }
  })();
  if (!d || !target) return d;
  if (target.closest(TAKES_KEYS)) return null;
  if ((e.key === ' ' || e.key === 'Spacebar') && target.closest(TAKES_SPACE)) return null;
  return d;
}

/** A press on the window's own scrollbar, beside or below the page. */
export function onWindowScrollbar(e: Pick<MouseEvent, 'clientX' | 'clientY'>, doc: Document = document): boolean {
  const root = doc.documentElement;
  const win = doc.defaultView ?? window;
  return (e.clientX >= root.clientWidth && e.clientX < win.innerWidth) || (e.clientY >= root.clientHeight && e.clientY < win.innerHeight);
}
