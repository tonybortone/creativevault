// A result's thumbnail made in the background, for a picture the page may not draw: it takes what
// the result's own file takes (fetchOriginal), the type read from the bytes, and never cookies.

import { fetchThumb } from '../../src/background/screenshot';

const PNG = Uint8Array.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 0]);
const svg = (size = 0) => new TextEncoder().encode(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle r="4"/>${' '.repeat(size)}</svg>`);
const HTML = new TextEncoder().encode('<!doctype html><html><body>Not found</body></html>');

const drawn: { width: number; height: number }[] = [];
let fetched: RequestInit[] = [];

function serve(bytes: Uint8Array, type: string) {
  fetched = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (_url: string, init: RequestInit) => {
      fetched.push(init);
      return new Response(new Uint8Array(bytes), { headers: { 'content-type': type } });
    }),
  );
}

beforeEach(() => {
  drawn.length = 0;
  vi.stubGlobal('createImageBitmap', async () => ({ width: 800, height: 400, close: () => undefined }));
  vi.stubGlobal(
    'OffscreenCanvas',
    class {
      constructor(
        public width: number,
        public height: number,
      ) {
        drawn.push({ width, height });
      }
      getContext() {
        return { imageSmoothingQuality: 'low', drawImage: () => undefined };
      }
      async convertToBlob() {
        return new Blob([PNG], { type: 'image/png' });
      }
    },
  );
});

afterEach(() => vi.unstubAllGlobals());

describe('a result thumbnail from the background', () => {
  it('reads the type from the bytes, as the saved file does: a PNG sent as octet-stream gets its thumbnail', async () => {
    serve(PNG, 'binary/octet-stream');
    const reply = await fetchThumb('https://cdn.example/abc', 'https://site.example/prompt');
    expect(reply.ok && reply.src).toMatch(/^data:image\/png;base64,/);
    expect(drawn).toEqual([{ width: 96, height: 48 }]);
    // Never with the site's cookies.
    expect(fetched).toHaveLength(1);
    expect(fetched[0]!.credentials).toBe('omit');
  });

  it('gives an SVG back as it is, which an img shows without loading anything; a very large one gets none', async () => {
    serve(svg(), 'application/octet-stream');
    const reply = await fetchThumb('https://cdn.example/logo', 'https://site.example/prompt');
    expect(reply.ok && reply.src).toMatch(/^data:image\/svg\+xml;base64,/);
    expect(drawn).toEqual([]);
    serve(svg(600 * 1024), 'image/svg+xml');
    expect(await fetchThumb('https://cdn.example/huge', 'https://site.example/prompt')).toEqual({ ok: false });
  });

  it('makes nothing from a page that is not a picture, whatever its header says', async () => {
    serve(HTML, 'image/png');
    expect(await fetchThumb('https://cdn.example/missing', 'https://site.example/prompt')).toEqual({ ok: false });
  });
});
