// @vitest-environment happy-dom
// An Area's fonts and colours come only from what shows inside its
// rectangle: never from what only touches it, lies outside it, or is hidden
// (closed menus, slides off to the side, display none, visibility hidden,
// opacity 0, clipped by a parent).

import { colourSamples, fontSamples } from '../../src/content/extract/collect';

type Box = { x: number; y: number; width: number; height: number };
const boxes = new WeakMap<Element, Box>();
const textBoxes = new WeakMap<Node, Box[]>();

/** happy-dom lays nothing out: each element says where it is in the window. */
function at(el: Element, box: Box) {
  boxes.set(el, box);
  return el;
}
const rectOf = (b: Box) => ({ ...b, left: b.x, top: b.y, right: b.x + b.width, bottom: b.y + b.height, toJSON: () => ({}) }) as DOMRect;

beforeAll(() => {
  Element.prototype.getBoundingClientRect = function (this: Element) {
    return rectOf(boxes.get(this) ?? { x: 0, y: 0, width: 0, height: 0 });
  };
  // A text's own lines, when a test gives them; else none, as for a text Chrome has not laid out.
  Range.prototype.getClientRects = function (this: Range) {
    const list = (textBoxes.get(this.startContainer) ?? []).map(rectOf);
    return Object.assign(list, { item: (i: number) => list[i] ?? null }) as unknown as DOMRectList;
  };
});

const AREA = { x: 100, y: 100, width: 400, height: 300 };

/** A page with one visible heading inside the area, and `extra` next to it. */
function page(extra: string) {
  document.body.innerHTML = `<main id="main"><h2 id="in" style="font-family: Inter; color: rgb(10, 20, 30); background-color: rgb(1, 2, 3)">Inside</h2>${extra}</main>`;
  at(document.getElementById('main')!, { x: 0, y: 0, width: 1000, height: 2000 });
  at(document.getElementById('in')!, { x: 150, y: 150, width: 200, height: 40 });
}
const families = () => fontSamples(document.body, AREA).map((s) => s.family);
const colours = () => colourSamples(document.body, AREA).map((s) => s.value);

describe('fonts and colours of an Area', () => {
  it('count what shows inside', () => {
    page('');
    expect(families()).toEqual(['Inter']);
    expect(colours()).toContain('rgb(10, 20, 30)');
    expect(colours()).toContain('rgb(1, 2, 3)');
  });

  it('leave out an element that only touches the rectangle', () => {
    page('<p id="x" style="font-family: Touching; color: rgb(200, 0, 0); background-color: rgb(200, 0, 1)">Next door</p>');
    // Its bottom edge is the area's top edge, give or take a fraction of a pixel.
    at(document.getElementById('x')!, { x: 150, y: 40, width: 200, height: 60.4 });
    expect(families()).not.toContain('Touching');
    expect(colours()).not.toContain('rgb(200, 0, 0)');
    expect(colours()).not.toContain('rgb(200, 0, 1)');
  });

  it('leave out an element outside it', () => {
    page('<p id="x" style="font-family: Outside; color: rgb(0, 200, 0)">Far away</p>');
    at(document.getElementById('x')!, { x: 700, y: 900, width: 200, height: 40 });
    expect(families()).not.toContain('Outside');
    expect(colours()).not.toContain('rgb(0, 200, 0)');
  });

  it('leave out text whose lines lie outside, in a block that reaches inside', () => {
    page('<div id="x" style="font-family: Below; color: rgb(0, 0, 200)">A caption under the area</div>');
    const div = at(document.getElementById('x')!, { x: 100, y: 380, width: 400, height: 200 });
    // The block starts inside the area, but its one line of text is under it.
    textBoxes.set(div.firstChild!, [{ x: 100, y: 540, width: 300, height: 20 }]);
    expect(families()).not.toContain('Below');
    expect(colours()).not.toContain('rgb(0, 0, 200)');
  });

  const hidden: [string, string][] = [
    ['display none', 'display: none'],
    ['visibility hidden', 'visibility: hidden'],
    ['opacity 0', 'opacity: 0'],
  ];
  for (const [what, style] of hidden) {
    it(`leave out a closed menu hidden with ${what} on its parent or on itself`, () => {
      page(`<nav id="menu" style="${style}"><a id="item" style="font-family: Menu; color: rgb(9, 9, 9); background-color: rgb(8, 8, 8)">Pricing</a></nav>`);
      at(document.getElementById('menu')!, { x: 150, y: 200, width: 200, height: 100 });
      at(document.getElementById('item')!, { x: 150, y: 200, width: 200, height: 30 });
      expect(families()).not.toContain('Menu');
      expect(colours()).not.toContain('rgb(9, 9, 9)');
      expect(colours()).not.toContain('rgb(8, 8, 8)');
    });
  }

  it('leave out a slide clipped off by its carousel', () => {
    page(
      '<div id="track" style="overflow: hidden"><div id="s1" style="font-family: Shown">Slide one</div><div id="s2" style="font-family: Clipped; color: rgb(7, 7, 7); background-color: rgb(6, 6, 6)">Slide two</div></div>',
    );
    at(document.getElementById('track')!, { x: 100, y: 200, width: 400, height: 150 });
    at(document.getElementById('s1')!, { x: 100, y: 200, width: 400, height: 150 });
    // The next slide waits to the right, inside the area's rectangle but outside the carousel.
    at(document.getElementById('s2')!, { x: 500, y: 200, width: 400, height: 150 });
    const wide = { x: 100, y: 100, width: 900, height: 300 };
    expect(fontSamples(document.body, wide).map((s) => s.family)).toContain('Shown');
    expect(fontSamples(document.body, wide).map((s) => s.family)).not.toContain('Clipped');
    expect(colourSamples(document.body, wide).map((s) => s.value)).not.toContain('rgb(6, 6, 6)');
  });

  it('keep a menu that escapes a clipping parent by its position', () => {
    page(
      '<div id="bar" style="overflow: hidden"><div id="pop" style="position: fixed; font-family: Popover">Open menu</div></div>',
    );
    at(document.getElementById('bar')!, { x: 100, y: 100, width: 400, height: 20 });
    at(document.getElementById('pop')!, { x: 120, y: 200, width: 200, height: 100 });
    expect(families()).toContain('Popover');
  });
});
