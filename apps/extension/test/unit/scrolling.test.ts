// @vitest-environment happy-dom
// While Motion records, which wheel turns and keys scroll the window, so the
// page can hold the recorder and hide its frame just before the window moves.

import { keyDelta, onWindowScrollbar, scrollsWindow, wheelDelta, windowCanScroll } from '../../src/content/scrolling';

/** happy-dom lays nothing out: the sizes are given. */
function size(el: Element, s: { scrollHeight: number; clientHeight: number; scrollTop?: number; scrollWidth?: number; clientWidth?: number }) {
  for (const [k, v] of Object.entries({ scrollWidth: 0, clientWidth: 0, scrollTop: 0, scrollLeft: 0, ...s })) Object.defineProperty(el, k, { value: v, configurable: true });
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
    expect(scrollsWindow(document.body, down)).toBe(true);
    expect(scrollsWindow(area, up)).toBe(true);
  });

  it('scrolls a list inside the area, not the window, while the list can still move', () => {
    const { list, item } = page(900);
    expect(scrollsWindow(item, down)).toBe(false);
    expect(scrollsWindow(item, up)).toBe(false);
    // At the end of the list the turn goes on to the window.
    size(list, { scrollHeight: 600, clientHeight: 200, scrollTop: 400 });
    expect(scrollsWindow(item, down)).toBe(true);
  });

  it('does not scroll the window past its ends', () => {
    page(0);
    expect(scrollsWindow(document.body, up)).toBe(false);
    expect(windowCanScroll(down)).toBe(true);
    page(3200);
    expect(scrollsWindow(document.body, down)).toBe(false);
  });

  it('is a zoom, not a scroll, with ctrl held (a pinch)', () => {
    expect(wheelDelta({ deltaX: 0, deltaY: 40, ctrlKey: true })).toBeNull();
    expect(wheelDelta({ deltaX: 0, deltaY: 40, ctrlKey: false })).toEqual({ dx: 0, dy: 1 });
    expect(wheelDelta({ deltaX: -100, deltaY: 0, ctrlKey: false })).toEqual({ dx: -1, dy: 0 });
  });
});

describe('a key', () => {
  it('scrolls with the arrows, Page Up and Down, Home, End and Space', () => {
    page(900);
    const key = (key: string, shiftKey = false) => keyDelta({ key, shiftKey }, document.body);
    expect(key('ArrowDown')).toEqual(down);
    expect(key('ArrowUp')).toEqual(up);
    expect(key('PageDown')).toEqual(down);
    expect(key('PageUp')).toEqual(up);
    expect(key('End')).toEqual(down);
    expect(key('Home')).toEqual(up);
    expect(key(' ')).toEqual(down);
    expect(key(' ', true)).toEqual(up);
    expect(key('ArrowRight')).toEqual({ dx: 1, dy: 0 });
    expect(key('a')).toBeNull();
    expect(key('Escape')).toBeNull();
  });

  it('does not scroll while typing in a field, nor Space on a button', () => {
    page(900);
    expect(keyDelta({ key: 'ArrowDown', shiftKey: false }, document.getElementById('field'))).toBeNull();
    expect(keyDelta({ key: ' ', shiftKey: false }, document.getElementById('go'))).toBeNull();
    expect(keyDelta({ key: 'PageDown', shiftKey: false }, document.getElementById('go'))).toEqual(down);
  });
});

describe('a press', () => {
  it('is on the window scrollbar beside the page, not on the page', () => {
    page(900);
    // The page is 1280 wide in a 1295 wide window: a 15 px scrollbar.
    Object.defineProperty(document.documentElement, 'clientWidth', { value: 1280, configurable: true });
    Object.defineProperty(document.documentElement, 'clientHeight', { value: 800, configurable: true });
    expect(onWindowScrollbar({ clientX: 1288, clientY: 300 })).toBe(true);
    expect(onWindowScrollbar({ clientX: 1279, clientY: 300 })).toBe(false);
  });
});
