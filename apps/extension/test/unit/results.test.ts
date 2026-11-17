// @vitest-environment happy-dom
// The pictures next to a prompt (save-kinds 3.4).

import { FILE_LIMITS, fitFiles } from '@creativevault/core';
import { fitResults, picturesNear } from '../../src/content/results';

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
