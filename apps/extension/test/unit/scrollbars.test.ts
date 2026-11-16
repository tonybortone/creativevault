// While a capture runs, the page's overlay scrollbars are hidden, and only those.

import { hidePageScrollbars } from '../../src/content/screenshot';

/** Just enough of a document and window for hidePageScrollbars. */
function pageWith({ innerWidth, clientWidth, own }: { innerWidth: number; clientWidth: number; own?: [string, string] }) {
  const props = new Map<string, [string, string]>(own ? [['scrollbar-width', own]] : []);
  // Like a real element: setting a property adds the style attribute; removing the last one leaves it empty.
  let attribute = own !== undefined;
  const style = {
    get length() {
      return props.size;
    },
    getPropertyValue: (name: string) => props.get(name)?.[0] ?? '',
    getPropertyPriority: (name: string) => props.get(name)?.[1] ?? '',
    setProperty: (name: string, value: string, priority = '') => {
      props.set(name, [value, priority]);
      attribute = true;
    },
    removeProperty: (name: string) => void props.delete(name),
  };
  const root = {
    clientWidth,
    clientHeight: 800,
    style,
    hasAttribute: (name: string) => name === 'style' && attribute,
    getAttribute: (name: string) => (name === 'style' && attribute ? '' : null),
    removeAttribute: (name: string) => {
      if (name === 'style') attribute = false;
    },
  };
  const doc = { documentElement: root } as unknown as Document;
  const win = { innerWidth, innerHeight: 800 } as unknown as Window;
  return { doc, win, value: () => props.get('scrollbar-width') ?? null, hasStyle: () => attribute };
}

describe('page scrollbars during a capture', () => {
  it('hides overlay scrollbars, which take no room, and puts them back', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1280 });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toEqual(['none', 'important']);
    restore();
    expect(p.value()).toBeNull();
    // No empty style attribute is left on a page that had none.
    expect(p.hasStyle()).toBe(false);
  });

  it('gives back the page’s own setting', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1280, own: ['thin', ''] });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toEqual(['none', 'important']);
    restore();
    expect(p.value()).toEqual(['thin', '']);
    expect(p.hasStyle()).toBe(true);
  });

  it('leaves classic scrollbars alone: hiding one would widen the page under the capture', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1265 });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toBeNull();
    restore();
    expect(p.value()).toBeNull();
  });
});
