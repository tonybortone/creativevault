// While a capture runs, the page's overlay scrollbars are hidden, and only those.

import { hidePageScrollbars } from '../../src/content/screenshot';

/** Just enough of a document and window for hidePageScrollbars. */
function pageWith({ innerWidth, clientWidth, own }: { innerWidth: number; clientWidth: number; own?: [string, string] }) {
  const props = new Map<string, [string, string]>(own ? [['scrollbar-width', own]] : []);
  const style = {
    getPropertyValue: (name: string) => props.get(name)?.[0] ?? '',
    getPropertyPriority: (name: string) => props.get(name)?.[1] ?? '',
    setProperty: (name: string, value: string, priority = '') => void props.set(name, [value, priority]),
    removeProperty: (name: string) => void props.delete(name),
  };
  const doc = { documentElement: { clientWidth, clientHeight: 800, style } } as unknown as Document;
  const win = { innerWidth, innerHeight: 800 } as unknown as Window;
  return { doc, win, value: () => props.get('scrollbar-width') ?? null };
}

describe('page scrollbars during a capture', () => {
  it('hides overlay scrollbars, which take no room, and puts them back', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1280 });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toEqual(['none', 'important']);
    restore();
    expect(p.value()).toBeNull();
  });

  it('gives back the page’s own setting', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1280, own: ['thin', ''] });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toEqual(['none', 'important']);
    restore();
    expect(p.value()).toEqual(['thin', '']);
  });

  it('leaves classic scrollbars alone: hiding one would widen the page under the capture', () => {
    const p = pageWith({ innerWidth: 1280, clientWidth: 1265 });
    const restore = hidePageScrollbars(p.doc, p.win);
    expect(p.value()).toBeNull();
    restore();
    expect(p.value()).toBeNull();
  });
});
