// @vitest-environment happy-dom
// What a save says about screenshot.png: the visible page when the part was
// captured, and the box that places the part on it (SaveBox).

import { buildImageSave, buildPageSave, buildPartSave } from '../../src/content/saves';
import { placeOnView } from '../../src/content/screenshot';
import type { SectionCapture } from '../../src/content/extract/section';
import type { ShotReply } from '../../src/shared/messages';

const capture = {
  title: 'Hero',
  html: '<!doctype html><section></section>',
  css: 'section {}',
  cssStats: {},
  fonts: [],
  colours: [],
  motion: { main: undefined },
  box: { width: 640, height: 420 },
  timings: {},
} as unknown as SectionCapture;

const placed = { x: 312.4, y: -40.2, width: 640, height: 420, scrollX: 0, scrollY: 1840, viewportWidth: 1440, viewportHeight: 900 };

describe('screenshot.png and the box', () => {
  it('places the part on the visible page it was captured in', () => {
    const shot: ShotReply = { ok: true, screenshot: 'data:image/png;base64,AAAA', preview: 'data:image/webp;base64,AAAA', bytes: 6, width: 1280, height: 840, box: placed };
    const { save, files } = buildPartSave({ kind: 'section', space: 'inspiration', capture, shot });
    expect(files.screenshot).toBe('data:image/png;base64,AAAA');
    expect(save.files?.screenshot).toBe('screenshot.png');
    // A part partly above the window keeps its real place: the app clips the outline.
    expect(save.box).toEqual({ width: 640, height: 420, x: 312, y: -40, scrollX: 0, scrollY: 1840, viewportWidth: 1440, viewportHeight: 900 });
  });

  it('keeps the size alone when there is no screenshot of the page', () => {
    const shot: ShotReply = { ok: true, preview: 'data:image/webp;base64,AAAA', bytes: 3, width: 1280, height: 840 };
    const { save, files } = buildPartSave({ kind: 'section', space: 'inspiration', capture, shot });
    expect(files.screenshot).toBeUndefined();
    expect(save.files?.screenshot).toBeUndefined();
    expect(save.box).toEqual({ width: 640, height: 420 });
  });

  it('places an image whose preview came from its file', () => {
    const shot: ShotReply = { ok: true, screenshot: 'data:image/png;base64,AAAA', preview: 'data:image/webp;base64,AAAA', bytes: 6, width: 800, height: 600, box: { ...placed, width: 400, height: 300 } };
    const { save } = buildImageSave({ kind: 'image', space: 'inspiration', title: 'Photo', shot, box: { width: 400, height: 300 } });
    expect(save.box).toMatchObject({ x: 312, y: -40, width: 400, height: 300, viewportWidth: 1440 });
  });

  it('gives a page save the whole page as its screenshot and its size as the box', () => {
    const shot: ShotReply = { ok: true, screenshot: 'data:image/png;base64,AAAA', preview: 'data:image/webp;base64,AAAA', bytes: 6, width: 2880, height: 9000 };
    const { save, files } = buildPageSave({ space: 'inspiration', html: '<html></html>', css: '', shot, fonts: [], colours: [] });
    expect(files.screenshot).toBe('data:image/png;base64,AAAA');
    expect(Object.keys(save.box ?? {}).sort()).toEqual(['height', 'width']);
  });

  it('measures the box from the window the capture shows', () => {
    window.scrollTo(0, 0);
    const el = { getBoundingClientRect: () => ({ left: 24, top: -60, width: 300, height: 200 }) } as unknown as Element;
    expect(placeOnView(el)).toEqual({ x: 24, y: -60, width: 300, height: 200, scrollX: window.scrollX, scrollY: window.scrollY, viewportWidth: window.innerWidth, viewportHeight: window.innerHeight });
  });
});
