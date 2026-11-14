// Which site icon a save gets, and how it sits in its 128 px file.

import { faviconCandidates, fitSquare, largestSize } from '../../src/shared/favicon';

const base = 'https://www.example.com/blog/post';

describe('favicon', () => {
  it('reads sizes', () => {
    expect(largestSize('16x16 32x32')).toBe(32);
    expect(largestSize('180x180')).toBe(180);
    expect(largestSize('any')).toBe(Number.POSITIVE_INFINITY);
    expect(largestSize(null)).toBe(0);
  });

  it('prefers apple-touch-icon, then large sized icons, then SVG, then small ones, then /favicon.ico', () => {
    const links = [
      { rel: 'icon', href: '/favicon-16.png', sizes: '16x16', type: 'image/png' },
      { rel: 'icon', href: '/icon.svg', type: 'image/svg+xml' },
      { rel: 'icon', href: '/favicon-192.png', sizes: '192x192', type: 'image/png' },
      { rel: 'shortcut icon', href: '/old.ico' },
      { rel: 'apple-touch-icon', href: '/apple-152.png', sizes: '152x152' },
      { rel: 'apple-touch-icon', href: '/apple-180.png', sizes: '180x180' },
      { rel: 'stylesheet', href: '/site.css' },
    ];
    expect(faviconCandidates(links, base)).toEqual([
      'https://www.example.com/apple-180.png',
      'https://www.example.com/apple-152.png',
      'https://www.example.com/favicon-192.png',
      'https://www.example.com/icon.svg',
      'https://www.example.com/favicon-16.png',
      'https://www.example.com/old.ico',
      'https://www.example.com/favicon.ico',
    ]);
  });

  it('falls back to /favicon.ico, and offers nothing for a file page without links', () => {
    expect(faviconCandidates([], base)).toEqual(['https://www.example.com/favicon.ico']);
    expect(faviconCandidates([], 'file:///Users/me/page.html')).toEqual([]);
    // The same URL twice is tried once.
    expect(faviconCandidates([{ rel: 'icon', href: '/favicon.ico' }], base)).toEqual(['https://www.example.com/favicon.ico']);
  });

  it('draws the icon whole and centred in its square', () => {
    expect(fitSquare(180, 180)).toEqual({ x: 0, y: 0, width: 128, height: 128 });
    expect(fitSquare(32, 32)).toEqual({ x: 0, y: 0, width: 128, height: 128 });
    expect(fitSquare(1600, 1000)).toEqual({ x: 0, y: 24, width: 128, height: 80 });
  });
});
