// Which font files a font save carries, and their names.

import { fontType, validFontName } from '@creativevault/core';
import { coversLatin, fontFileName, orderFaces, pickFontSource, sniffFontExt, uniqueName } from '../../src/shared/fontFiles';

const base = 'https://example.com/css/site.css';

describe('font sources', () => {
  it('picks woff2, then woff, then TrueType, then OpenType, and never local()', () => {
    const src = `local("Inter"), url(../fonts/inter.ttf) format("truetype"), url("../fonts/inter.woff2") format("woff2"), url(../fonts/inter.woff) format('woff')`;
    expect(pickFontSource(src, base)).toEqual({ url: 'https://example.com/fonts/inter.woff2', ext: 'woff2' });
    expect(pickFontSource('url(/f/a.otf), url(/f/a.woff?v=2)', base)).toEqual({ url: 'https://example.com/f/a.woff?v=2', ext: 'woff' });
    expect(pickFontSource('url(/f/a.woff2) format("woff2-variations")', base)?.ext).toBe('woff2');
    expect(pickFontSource('local("Helvetica")', base)).toBeNull();
    expect(pickFontSource('url(/f/font) format("embedded-opentype")', base)).toBeNull();
  });

  it('keeps commas inside a URL', () => {
    expect(pickFontSource('url("https://cdn.example.com/f,1/a.woff2")', base)?.url).toBe('https://cdn.example.com/f,1/a.woff2');
  });
});

describe('font file names', () => {
  it('names files from family, weight and style, within the contract rules', () => {
    expect(fontFileName('Inter', '600', 'normal', 'woff2')).toBe('Inter-SemiBold.woff2');
    expect(fontFileName('"Inter Display"', 'bold', 'italic', 'woff')).toBe('InterDisplay-BoldItalic.woff');
    expect(fontFileName('Söhne', '400', 'italic', 'woff2')).toBe('Sohne-Italic.woff2');
    expect(fontFileName('Inter Variable', '100 900', 'normal', 'woff2')).toBe('InterVariable-Variable.woff2');
    expect(fontFileName('../../etc', '', '', 'ttf')).toBe('Etc-Regular.ttf');
    const long = fontFileName('x'.repeat(200), '400', 'normal', 'woff2');
    expect(long.length).toBeLessThanOrEqual(100);
    for (const name of ['Inter-SemiBold.woff2', 'InterDisplay-BoldItalic.woff', long]) expect(validFontName(name), name).toBe(true);
    expect(fontType('Inter-Bold.otf')).toBe('font/otf');
  });

  it('keeps names unique in a save', () => {
    const taken = new Set<string>();
    expect([uniqueName('A-Bold.woff2', taken), uniqueName('a-bold.woff2', taken), uniqueName('A-Bold.woff2', taken)]).toEqual(['A-Bold.woff2', 'a-bold-2.woff2', 'A-Bold-3.woff2']);
  });

  it('knows the font type from its first bytes', () => {
    const bytes = (s: string) => new Uint8Array([...s].map((c) => c.charCodeAt(0)));
    expect(sniffFontExt(bytes('wOF2....'))).toBe('woff2');
    expect(sniffFontExt(bytes('wOFF....'))).toBe('woff');
    expect(sniffFontExt(bytes('OTTO....'))).toBe('otf');
    expect(sniffFontExt(new Uint8Array([0, 1, 0, 0, 0]))).toBe('ttf');
    expect(sniffFontExt(bytes('<html>'))).toBeNull();
  });
});

describe('font subsets', () => {
  it('knows the Latin subset from unicode-range', () => {
    expect(coversLatin('U+0000-00FF, U+0131, U+0152-0153')).toBe(true);
    expect(coversLatin('U+0460-052F, U+1C80-1C88')).toBe(false);
    expect(coversLatin('U+00??')).toBe(true);
    expect(coversLatin('U+0041')).toBe(true);
    expect(coversLatin('')).toBe(true);
  });

  it('takes each face once before any extra subset, so the files cover the most faces', () => {
    const face = (family: string, weight: string, range: string) => ({ family, weight, style: 'normal', range });
    const cyrillic = 'U+0400-045F';
    const latin = 'U+0000-00FF';
    const faces = [
      face('Mono', '500', cyrillic),
      face('Mono', '500', latin),
      face('Mono', '500', 'U+0100-024F'),
      face('Inter', '400', cyrillic),
      face('Inter', '400', latin),
      face('Walsheim', '500', ''),
      face('Greek Only', '400', 'U+0370-03FF'),
    ];
    const order = orderFaces(faces, 4).map((f) => `${f.family} ${f.range}`);
    expect(order).toEqual(['Mono U+0000-00FF', 'Inter U+0000-00FF', 'Walsheim ', 'Greek Only U+0370-03FF']);
  });
});
