// @vitest-environment happy-dom
// The pictures next to a prompt (save-kinds 3.4).

import { FILE_LIMITS, fitFiles } from '@creativevault/core';
import { fitResults, pictureThumb, picturesNear } from '../../src/content/results';
import { cssFamily, fontSampleStyle } from '../../src/content/ui/fontSample';
import { thumbSize } from '../../src/shared/thumb';

const MB = 1_000_000;
/** A data URL that decodes to exactly `bytes` bytes. */
const dataUrl = (bytes: number) => {
  const pad = (3 - (bytes % 3)) % 3;
  return `data:image/png;base64,${'A'.repeat(Math.ceil(bytes / 3) * 4 - pad)}${'='.repeat(pad)}`;
};
const rect = (size: number) => ({ width: size, height: size, top: 0, left: 0, right: size, bottom: size, x: 0, y: 0, toJSON: () => ({}) }) as DOMRect;
/** Pictures with data-size are drawn that big; everything else is 0. */
const measure = (t: Range | Element) => rect(t instanceof Element ? Number(t.getAttribute('data-size') ?? 0) : 0);

describe('pictures next to a prompt', () => {
  it('offers the 1 to 4 pictures around the prompt, and none on a gallery', () => {
    document.body.innerHTML = '<main><article><p id="p">a neon fox</p><img data-size="300" src="https://x.test/1.png"><img data-size="300" src="https://x.test/2.png"><img data-size="60" src="https://x.test/icon.png"></article></main>';
    expect(picturesNear(document.getElementById('p')!, measure).map((i) => i.getAttribute('src'))).toEqual(['https://x.test/1.png', 'https://x.test/2.png']);
    document.body.innerHTML = `<section><p id="p">a neon fox</p>${'<img data-size="300" src="https://x.test/a.png">'.repeat(5)}</section>`;
    expect(picturesNear(document.getElementById('p')!, measure)).toEqual([]);
  });

  it('keeps results in order while they fit the budget', () => {
    expect(fitResults([dataUrl(20 * MB), dataUrl(20 * MB), dataUrl(20 * MB), dataUrl(20 * MB)], 49 * MB)).toMatchObject({ dropped: 2 });
    expect(fitResults([dataUrl(20 * MB), dataUrl(20 * MB), dataUrl(20 * MB), dataUrl(20 * MB)], 49 * MB).kept).toHaveLength(2);
    // A 21 MB picture fits a 50 MB budget, and fitFiles then drops it: one result is over its own limit.
    const big = dataUrl(21 * MB);
    expect(fitResults([big], FILE_LIMITS.total).kept).toEqual([big]);
    expect(fitFiles({ results: [big] }).files.results).toBeUndefined();
  });
});

describe('thumbnails the page asks nothing for', () => {
  const picture = (props: Partial<HTMLImageElement>) =>
    ({ complete: true, naturalWidth: 400, naturalHeight: 200, crossOrigin: null, currentSrc: 'https://cdn.test/a.png', src: 'https://cdn.test/a.png', ...props }) as HTMLImageElement;
  const tainted = () => {
    throw new DOMException('Tainted canvases may not be exported.', 'SecurityError');
  };

  it('draws the page’s own copy small', () => {
    expect(pictureThumb(picture({}), () => 'data:image/png;base64,AAAA')).toEqual({ src: 'data:image/png;base64,AAAA' });
  });

  it('leaves a picture the page may not draw to the background, which fetches it without cookies', () => {
    // Its address in the page would load it again, as the page, with the site's cookies.
    expect(pictureThumb(picture({}), tainted)).toEqual({ fetch: 'https://cdn.test/a.png' });
    expect(pictureThumb(picture({ currentSrc: '' }), tainted)).toEqual({ fetch: 'https://cdn.test/a.png' });
    expect(pictureThumb(picture({ crossOrigin: 'anonymous' }), tainted)).toEqual({ fetch: 'https://cdn.test/a.png' });
  });

  it('offers nothing for a picture not loaded yet', () => {
    const draw = vi.fn(() => 'data:,');
    expect(pictureThumb(picture({ complete: false }), draw)).toBeNull();
    expect(pictureThumb(picture({ naturalWidth: 0 }), draw)).toBeNull();
    expect(draw).not.toHaveBeenCalled();
  });

  it('draws at most 96 pixels on the long side, never larger than the picture', () => {
    expect(thumbSize(400, 200)).toEqual({ width: 96, height: 48 });
    expect(thumbSize(200, 1000)).toEqual({ width: 19, height: 96 });
    expect(thumbSize(40, 30)).toEqual({ width: 40, height: 30 });
    expect(thumbSize(5000, 1)).toEqual({ width: 96, height: 1 });
  });
});

describe('font samples that load no font file', () => {
  const fonts = (ready: string[]) => ({ check: vi.fn((font: string) => ready.includes(font)) });

  it('uses a weight the page already has, the bold one first', () => {
    const family = cssFamily('Inter');
    expect(fontSampleStyle('Inter', [300, 700], fonts([`600 20px ${family}`, `300 20px ${family}`]))).toBe(`font-family: ${family}; font-weight: 600`);
    expect(fontSampleStyle('Inter', [300, 700], fonts([`700 20px ${family}`]))).toBe(`font-family: ${family}; font-weight: 700`);
    expect(fontSampleStyle('Inter', [], fonts([`400 20px ${family}`]))).toBe(`font-family: ${family}; font-weight: 400`);
  });

  it('falls back to the system font when no weight is ready, or the name does not parse', () => {
    expect(fontSampleStyle('Inter', [300], fonts([]))).toBe('');
    const broken = {
      check: () => {
        throw new SyntaxError('bad font');
      },
    };
    expect(fontSampleStyle('Inter', [], broken)).toBe('');
  });

  it('quotes the family, so a name cannot break out of the style', () => {
    expect(cssFamily('Evil"; background: url(x)')).toBe('"Evil; background: url(x)", system-ui');
  });
});
