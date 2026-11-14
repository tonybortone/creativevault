// Font files for a font save: only the files the page itself loads through
// @font-face, never a guessed URL. These rules are pure, so they are tested
// on their own; the content script fetches the files.

export type FontExt = 'woff2' | 'woff' | 'ttf' | 'otf';

const FORMAT_EXT: Record<string, FontExt> = {
  woff2: 'woff2',
  'woff2-variations': 'woff2',
  woff: 'woff',
  'woff-variations': 'woff',
  truetype: 'ttf',
  'truetype-variations': 'ttf',
  opentype: 'otf',
  'opentype-variations': 'otf',
};
const RANK: Record<FontExt, number> = { woff2: 4, woff: 3, ttf: 2, otf: 1 };

/** Splits a list on commas outside brackets and quotes. */
function splitList(value: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote = '';
  let start = 0;
  for (let i = 0; i < value.length; i++) {
    const c = value[i]!;
    if (quote) {
      if (c === quote) quote = '';
    } else if (c === '"' || c === "'") quote = c;
    else if (c === '(') depth++;
    else if (c === ')') depth--;
    else if (c === ',' && depth === 0) {
      out.push(value.slice(start, i));
      start = i + 1;
    }
  }
  out.push(value.slice(start));
  return out.map((s) => s.trim()).filter(Boolean);
}

/**
 * The best file in an @font-face src: woff2, then woff, then TrueType, then
 * OpenType, by format() or else by the file's extension. local() fonts are
 * on the user's own Mac and are never fetched.
 */
export function pickFontSource(src: string, base: string): { url: string; ext: FontExt } | null {
  let best: { url: string; ext: FontExt } | null = null;
  for (const entry of splitList(src)) {
    const url = entry.match(/url\(\s*(['"]?)(.*?)\1\s*\)/i)?.[2];
    if (!url) continue;
    const format = entry.match(/format\(\s*(['"]?)([^'")]+)\1\s*\)/i)?.[2]?.toLowerCase();
    let ext: FontExt | undefined = format ? FORMAT_EXT[format] : undefined;
    if (!ext) {
      const fromPath = url.split(/[?#]/)[0]!.split('.').pop()?.toLowerCase();
      ext = fromPath === 'woff2' || fromPath === 'woff' || fromPath === 'ttf' || fromPath === 'otf' ? fromPath : undefined;
    }
    if (!ext && /^data:font\/(woff2|woff|ttf|otf)/i.test(url)) ext = url.slice(10, url.indexOf(';')).toLowerCase() as FontExt;
    if (!ext) continue;
    let resolved: string;
    try {
      resolved = new URL(url, base).href;
    } catch {
      continue;
    }
    if (!best || RANK[ext] > RANK[best.ext]) best = { url: resolved, ext };
  }
  return best;
}

const WEIGHT_NAMES: Record<number, string> = {
  100: 'Thin',
  200: 'ExtraLight',
  300: 'Light',
  400: 'Regular',
  500: 'Medium',
  600: 'SemiBold',
  700: 'Bold',
  800: 'ExtraBold',
  900: 'Black',
};

/**
 * A plain file name such as Inter-SemiBold.woff2 or Inter-Italic.woff2, from
 * the face's family, weight and style. A weight range is a variable font.
 * At most 100 characters, as the contract asks.
 */
export function fontFileName(family: string, weight: string, style: string, ext: FontExt): string {
  const name =
    family
      .replace(/["']/g, '')
      .normalize('NFKD')
      .replace(/[̀-ͯ]/g, '')
      .split(/[^A-Za-z0-9]+/)
      .filter(Boolean)
      .map((w) => w[0]!.toUpperCase() + w.slice(1))
      .join('') || 'Font';
  const weights = (weight || '400')
    .trim()
    .toLowerCase()
    .split(/\s+/)
    .map((w) => (w === 'normal' ? 400 : w === 'bold' ? 700 : Number(w)));
  const variable = weights.length > 1 && weights[0] !== weights[1];
  const rounded = Math.min(900, Math.max(100, Math.round((weights[0] || 400) / 100) * 100));
  const italic = /italic|oblique/i.test(style);
  let tail = variable ? 'Variable' : WEIGHT_NAMES[rounded]!;
  if (italic) tail = tail === 'Regular' ? 'Italic' : `${tail}Italic`;
  return `${name.slice(0, 100 - tail.length - ext.length - 2)}-${tail}.${ext}`;
}

/** The font type from its first bytes, which wins over the URL or format(). */
export function sniffFontExt(b: Uint8Array): FontExt | null {
  const tag = String.fromCharCode(...b.subarray(0, 4));
  if (tag === 'wOF2') return 'woff2';
  if (tag === 'wOFF') return 'woff';
  if (tag === 'OTTO') return 'otf';
  if (tag === 'true' || (b[0] === 0 && b[1] === 1 && b[2] === 0 && b[3] === 0)) return 'ttf';
  return null;
}

/** Makes names unique in a save: Inter-Bold.woff2, Inter-Bold-2.woff2. */
export function uniqueName(name: string, taken: Set<string>): string {
  let candidate = name;
  const dot = name.lastIndexOf('.');
  for (let n = 2; taken.has(candidate.toLowerCase()); n++) candidate = `${name.slice(0, dot)}-${n}${name.slice(dot)}`;
  taken.add(candidate.toLowerCase());
  return candidate;
}

/**
 * True when a unicode-range covers basic Latin letters (it holds U+0041, "A"),
 * or when there is no range at all. Sites split a font into subsets; the
 * Latin one is the file that draws the page's text.
 */
export function coversLatin(range: string | null | undefined): boolean {
  if (!range?.trim()) return true;
  for (const token of range.split(',')) {
    const t = token.trim().toUpperCase().replace(/^U\+/, '');
    if (!t) continue;
    if (t.includes('?')) {
      const lo = parseInt(t.replace(/\?/g, '0'), 16);
      const hi = parseInt(t.replace(/\?/g, 'F'), 16);
      if (lo <= 0x41 && 0x41 <= hi) return true;
      continue;
    }
    const [a, b = a] = t.split('-');
    if (parseInt(a!, 16) <= 0x41 && 0x41 <= parseInt(b!, 16)) return true;
  }
  return false;
}

/**
 * The order to take faces in, with at most `max` files: first each family,
 * weight and style once, its Latin subset, in the order given; then the
 * other subsets. So ten files cover as many faces as they can.
 */
export function orderFaces<T extends { family: string; weight: string; style: string; range?: string | null }>(faces: T[], max: number): T[] {
  const key = (f: T) => `${f.family.toLowerCase()}|${f.weight}|${f.style}`;
  const main = new Map<string, T>();
  for (const f of faces) if (coversLatin(f.range) && !main.has(key(f))) main.set(key(f), f);
  // A face with only non Latin subsets still gets one file.
  for (const f of faces) if (!main.has(key(f))) main.set(key(f), f);
  const first = [...main.values()];
  const rest = faces.filter((f) => !first.includes(f));
  return [...first, ...rest].slice(0, max);
}
