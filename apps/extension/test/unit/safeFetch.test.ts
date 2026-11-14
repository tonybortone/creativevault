// The guards on fetches of addresses a page chose.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { fetchTarget, imageSize, isPrivateHost, MAX_PIXELS, readCapped, sniffImageType, tooManyPixels } from '../../src/shared/safeFetch';

const fixture = (name: string) => new Uint8Array(readFileSync(fileURLToPath(new URL(`../fixtures/images/${name}`, import.meta.url))));

describe('addresses', () => {
  it('knows private network hosts', () => {
    for (const host of ['localhost', 'printer.local', 'db.internal', '127.0.0.1', '10.0.0.8', '192.168.1.1', '172.20.3.4', '169.254.169.254', '[::1]', 'fd00::1', 'fe80::1']) {
      expect(isPrivateHost(host), host).toBe(true);
    }
    for (const host of ['example.com', 'cdn.dribbble.com', '8.8.8.8', '172.32.0.1']) expect(isPrivateHost(host), host).toBe(false);
  });

  it('fetches web addresses only, and private ones only from the page itself', () => {
    const page = 'https://shop.example.com/item';
    expect(fetchTarget('https://cdn.example.net/a.png', page)?.href).toBe('https://cdn.example.net/a.png');
    expect(fetchTarget('http://192.168.1.1/admin.png', page)).toBeNull();
    expect(fetchTarget('http://localhost:3000/a.png', page)).toBeNull();
    // A local development page may load its own images.
    expect(fetchTarget('http://127.0.0.1:5173/a.png', 'http://127.0.0.1:5173/')).not.toBeNull();
    for (const bad of ['file:///etc/passwd', 'chrome://settings', 'javascript:alert(1)', 'ftp://example.com/a', 'https://user:pass@example.com/a.png']) {
      expect(fetchTarget(bad, page), bad).toBeNull();
    }
    expect(fetchTarget('data:image/png;base64,AAAA', page)).toBeNull();
    expect(fetchTarget('data:image/png;base64,AAAA', page, true)).not.toBeNull();
    expect(fetchTarget('data:text/html,hi', page, true)).toBeNull();
    expect(fetchTarget('data:font/woff2;base64,AAAA', page, true)).not.toBeNull();
  });
});

describe('image headers', () => {
  it('reads sizes without decoding: PNG, GIF, JPEG, WebP', () => {
    expect(imageSize(fixture('poster-1600.png'))).toEqual({ width: 1600, height: 1000 });
    const gif = new Uint8Array([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x40, 0x01, 0xf0, 0x00]);
    expect(imageSize(gif)).toEqual({ width: 320, height: 240 });
    // JPEG: SOI, an APP0 segment, then SOF0 with 600 by 400.
    const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x04, 0x00, 0x00, 0xff, 0xc0, 0x00, 0x11, 0x08, 0x01, 0x90, 0x02, 0x58, 0x03]);
    expect(imageSize(jpeg)).toEqual({ width: 600, height: 400 });
    const webp = new Uint8Array(30);
    webp.set([0x52, 0x49, 0x46, 0x46], 0);
    webp.set([0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x58], 8);
    webp.set([0xff, 0x0f, 0x00, 0xff, 0x07, 0x00], 24); // 4096 by 2048, stored minus one
    expect(imageSize(webp)).toEqual({ width: 4096, height: 2048 });
    expect(imageSize(new Uint8Array([1, 2, 3]))).toBeNull();
  });

  it('refuses images over the pixel limit before decoding', () => {
    expect(MAX_PIXELS).toBe(40_000_000);
    const huge = new Uint8Array(24);
    huge.set([0x89, 0x50, 0x4e, 0x47], 0);
    huge.set([0x00, 0x00, 0x4e, 0x20, 0x00, 0x00, 0x4e, 0x20], 16); // 20000 by 20000
    expect(tooManyPixels(huge)).toBe(true);
    expect(tooManyPixels(fixture('poster-1600.png'))).toBe(false);
  });
});

describe('image types from bytes', () => {
  const text = (s: string) => new TextEncoder().encode(s);
  it('reads the type the app checks, and nothing from an error page', () => {
    expect(sniffImageType(fixture('poster-1600.png'))).toBe('image/png');
    expect(sniffImageType(fixture('mountain.svg'))).toBe('image/svg+xml');
    expect(sniffImageType(text('<?xml version="1.0"?><svg/>'))).toBe('image/svg+xml');
    expect(sniffImageType(text('<!-- logo --><svg/>'))).toBe('image/svg+xml');
    const avif = new Uint8Array(32);
    avif.set(text('ftypmif1\0\0\0\0mif1avif'), 4);
    expect(sniffImageType(avif)).toBe('image/avif');
    expect(sniffImageType(text('<!doctype html><html>Not found</html>'))).toBeNull();
    expect(sniffImageType(text('<html>error</html>'))).toBeNull();
  });
});

describe('size cap', () => {
  const streamed = (chunks: number[], headers: Record<string, string> = {}) =>
    new Response(
      new ReadableStream({
        start(c) {
          for (const n of chunks) c.enqueue(new Uint8Array(n));
          c.close();
        },
      }),
      { headers },
    );

  it('reads a body under the cap', async () => {
    expect((await readCapped(streamed([1000, 1000]), 4096))?.length).toBe(2000);
  });

  it('stops as soon as the body passes the cap, or when the declared length is over it', async () => {
    expect(await readCapped(streamed([3000, 3000, 3000]), 4096)).toBeNull();
    expect(await readCapped(streamed([10], { 'content-length': '999999' }), 4096)).toBeNull();
  });
});
