// @vitest-environment happy-dom
// While Motion records, which wheel turns scroll the window, so the page can
// hold the recorder and hide its frame just before the window moves.

import { scrollsWindow, wheelDelta, wheelPath, windowCanScroll } from '../../src/content/scrolling';

/** happy-dom lays nothing out: the sizes are given. */
function size(el: Element, s: { scrollHeight: number; clientHeight: number; scrollTop?: number; scrollWidth?: number; clientWidth?: number }) {
  for (const [k, v] of Object.entries({ scrollWidth: 0, clientWidth: 0, scrollTop: 0, scrollLeft: 0, ...s })) Object.defineProperty(el, k, { value: v, configurable: true });
}

/** The way a wheel event takes, from `el` up, as composedPath() gives it, through shadow roots. */
function path(el: Element): EventTarget[] {
  const out: EventTarget[] = [];
  for (let at: Node | null = el; at; at = at instanceof ShadowRoot ? at.host : at.parentNode) out.push(at);
  return [...out, window];
}

function page(scrollY: number, height = 4000) {
  document.body.innerHTML = '<div id="area"><div id="list" style="overflow-y: auto"><p id="item">a</p></div></div><input id="field"><button id="go">Go</button>';
  const root = document.scrollingElement ?? document.documentElement;
  size(root, { scrollHeight: height, clientHeight: 800, scrollWidth: 1280, clientWidth: 1280 });
  Object.defineProperty(window, 'scrollY', { value: scrollY, configurable: true });
  Object.defineProperty(window, 'scrollX', { value: 0, configurable: true });
  Object.defineProperty(window, 'innerWidth', { value: 1295, configurable: true });
  Object.defineProperty(window, 'innerHeight', { value: 800, configurable: true });
  const list = document.getElementById('list')!;
  size(list, { scrollHeight: 600, clientHeight: 200, scrollTop: 100 });
  return { list, item: document.getElementById('item')!, area: document.getElementById('area')! };
}

const down = { dx: 0, dy: 1 };
const up = { dx: 0, dy: -1 };

describe('a wheel turn', () => {
  it('scrolls the window over the page and over the area itself', () => {
    const { area } = page(900);
    expect(scrollsWindow(path(document.body), down)).toBe(true);
    expect(scrollsWindow(path(area), up)).toBe(true);
  });

  it('scrolls a list inside the area, not the window, while the list can still move', () => {
    const { list, item } = page(900);
    expect(scrollsWindow(path(item), down)).toBe(false);
    expect(scrollsWindow(path(item), up)).toBe(false);
    // At the end of the list the turn goes on to the window.
    size(list, { scrollHeight: 600, clientHeight: 200, scrollTop: 400 });
    expect(scrollsWindow(path(item), down)).toBe(true);
  });

  it('does not scroll the window past its ends', () => {
    page(0);
    expect(scrollsWindow(path(document.body), up)).toBe(false);
    expect(windowCanScroll(down)).toBe(true);
    page(3200);
    expect(scrollsWindow(path(document.body), down)).toBe(false);
  });

  it('is a zoom, not a scroll, with ctrl held (a pinch)', () => {
    expect(wheelDelta({ deltaX: 0, deltaY: 40, ctrlKey: true })).toBeNull();
    expect(wheelDelta({ deltaX: 0, deltaY: 40, ctrlKey: false })).toEqual({ dx: 0, dy: 1 });
    expect(wheelDelta({ deltaX: -100, deltaY: 0, ctrlKey: false })).toEqual({ dx: -1, dy: 0 });
  });

  it('scrolls a list inside a shadow root, which the event names only by its host', () => {
    page(900);
    const host = document.createElement('div');
    document.getElementById('area')!.append(host);
    const root = host.attachShadow({ mode: 'open' });
    root.innerHTML = '<div id="inner" style="overflow-y: auto"><p id="row">a</p></div>';
    const inner = root.getElementById('inner')!;
    size(inner, { scrollHeight: 600, clientHeight: 200, scrollTop: 100 });
    expect(scrollsWindow(path(root.getElementById('row')!), down)).toBe(false);
    // The host alone, as e.target is at the window: the window.
    expect(scrollsWindow(path(host), down)).toBe(true);
  });

  it('stops at a list that keeps its scroll to itself, even at its end', () => {
    const { list, item } = page(900);
    size(list, { scrollHeight: 600, clientHeight: 200, scrollTop: 400 });
    list.style.setProperty('overscroll-behavior-y', 'contain');
    expect(scrollsWindow(path(item), down)).toBe(false);
    list.style.setProperty('overscroll-behavior-y', 'auto');
    expect(scrollsWindow(path(item), down)).toBe(true);
  });

  it('finds the list under the pointer inside a closed shadow root, which the extension may look into', () => {
    page(900);
    const host = document.createElement('div');
    document.getElementById('area')!.append(host);
    const root = host.attachShadow({ mode: 'closed' });
    root.innerHTML = '<div id="inner" style="overflow-y: auto"><p id="row">a</p></div>';
    size(root.getElementById('inner')!, { scrollHeight: 600, clientHeight: 200, scrollTop: 100 });
    const row = root.getElementById('row')!;
    Object.assign(root, { elementFromPoint: () => row });
    // At the window, the event names the host only.
    const e = { composedPath: () => path(host), clientX: 10, clientY: 10 };
    expect(scrollsWindow(wheelPath(e), down)).toBe(true);
    expect(scrollsWindow(wheelPath(e, (el) => (el === host ? root : null)), down)).toBe(false);
  });
});
