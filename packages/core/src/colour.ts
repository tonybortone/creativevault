// Colour parsing for values that getComputedStyle returns, plus palette
// building. Computed colours come back as rgb(), rgba(), color(srgb ...),
// or in the space the author used (oklch, oklab, lab, lch, hsl in newer
// browsers). Everything is converted to sRGB hex.

export interface Rgba {
  r: number; // 0..255
  g: number;
  b: number;
  a: number; // 0..1
}

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

function num(token: string, percentScale: number): number {
  const t = token.trim();
  if (t === 'none') return 0;
  if (t.endsWith('%')) return (parseFloat(t) / 100) * percentScale;
  return parseFloat(t);
}

function hue(token: string): number {
  const t = token.trim();
  if (t === 'none') return 0;
  if (t.endsWith('deg')) return parseFloat(t);
  if (t.endsWith('rad')) return (parseFloat(t) * 180) / Math.PI;
  if (t.endsWith('turn')) return parseFloat(t) * 360;
  if (t.endsWith('grad')) return parseFloat(t) * 0.9;
  return parseFloat(t);
}

/** Splits "a b c / d" or "a, b, c, d" into channel tokens and alpha. */
function channels(body: string): { parts: string[]; alpha: string | undefined } {
  const [main, slashAlpha] = body.split('/');
  const parts = main!.trim().split(/[\s,]+/).filter(Boolean);
  let alpha = slashAlpha?.trim();
  if (alpha === undefined && parts.length === 4) alpha = parts.pop();
  return { parts, alpha };
}

function alphaOf(token: string | undefined): number {
  if (token === undefined) return 1;
  return clamp(num(token, 1), 0, 1);
}

// sRGB transfer functions
const toLinear = (c: number) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const fromLinear = (c: number) => (c <= 0.0031308 ? 12.92 * c : 1.055 * c ** (1 / 2.4) - 0.055);

function linearToRgba(lr: number, lg: number, lb: number, a: number): Rgba {
  return {
    r: clamp(Math.round(fromLinear(lr) * 255), 0, 255),
    g: clamp(Math.round(fromLinear(lg) * 255), 0, 255),
    b: clamp(Math.round(fromLinear(lb) * 255), 0, 255),
    a,
  };
}

function oklabToRgba(L: number, A: number, B: number, a: number): Rgba {
  const l_ = L + 0.3963377774 * A + 0.2158037573 * B;
  const m_ = L - 0.1055613458 * A - 0.0638541728 * B;
  const s_ = L - 0.0894841775 * A - 1.291485548 * B;
  const l = l_ ** 3;
  const m = m_ ** 3;
  const s = s_ ** 3;
  return linearToRgba(
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
    a,
  );
}

function labToRgba(L: number, A: number, B: number, a: number): Rgba {
  // CIE Lab (D50) to XYZ D50, then Bradford to D65, then linear sRGB.
  const fy = (L + 16) / 116;
  const fx = fy + A / 500;
  const fz = fy - B / 200;
  const e = 216 / 24389;
  const k = 24389 / 27;
  const xr = fx ** 3 > e ? fx ** 3 : (116 * fx - 16) / k;
  const yr = L > k * e ? fy ** 3 : L / k;
  const zr = fz ** 3 > e ? fz ** 3 : (116 * fz - 16) / k;
  const X50 = xr * 0.96422;
  const Y50 = yr;
  const Z50 = zr * 0.82521;
  const X = 0.9554734527042182 * X50 - 0.023098536874261423 * Y50 + 0.0632593086610217 * Z50;
  const Y = -0.028369706963208136 * X50 + 1.0099954580058226 * Y50 + 0.021041398966943008 * Z50;
  const Z = 0.012314001688319899 * X50 - 0.020507696433808315 * Y50 + 1.3303659366080753 * Z50;
  return linearToRgba(
    3.2409699419045226 * X - 1.537383177570094 * Y - 0.4986107602930034 * Z,
    -0.9692436362808796 * X + 1.8759675015077202 * Y + 0.04155505740717559 * Z,
    0.05563007969699366 * X - 0.20397695888897652 * Y + 1.0569715142428786 * Z,
    a,
  );
}

function hslToRgba(h: number, s: number, l: number, a: number): Rgba {
  const hh = ((h % 360) + 360) % 360;
  const f = (n: number) => {
    const k = (n + hh / 30) % 12;
    const c = s * Math.min(l, 1 - l);
    return l - c * Math.max(-1, Math.min(k - 3, 9 - k, 1));
  };
  return { r: Math.round(f(0) * 255), g: Math.round(f(8) * 255), b: Math.round(f(4) * 255), a };
}

const NAMED: Record<string, string> = {
  black: '#000000',
  white: '#FFFFFF',
  red: '#FF0000',
  green: '#008000',
  blue: '#0000FF',
  gray: '#808080',
  grey: '#808080',
  silver: '#C0C0C0',
  orange: '#FFA500',
  yellow: '#FFFF00',
  purple: '#800080',
  navy: '#000080',
  teal: '#008080',
};

/** Parses a CSS colour string. Returns undefined for keywords like currentcolor. */
export function parseColour(input: string): Rgba | undefined {
  const value = input.trim().toLowerCase();
  if (!value || value === 'none' || value === 'currentcolor' || value === 'inherit') return undefined;
  if (value === 'transparent') return { r: 0, g: 0, b: 0, a: 0 };
  if (NAMED[value]) return parseColour(NAMED[value]!);

  const hex = value.match(/^#([0-9a-f]{3,8})$/);
  if (hex) {
    let h = hex[1]!;
    if (h.length === 3 || h.length === 4) h = [...h].map((c) => c + c).join('');
    if (h.length !== 6 && h.length !== 8) return undefined;
    return {
      r: parseInt(h.slice(0, 2), 16),
      g: parseInt(h.slice(2, 4), 16),
      b: parseInt(h.slice(4, 6), 16),
      a: h.length === 8 ? Math.round((parseInt(h.slice(6, 8), 16) / 255) * 1000) / 1000 : 1,
    };
  }

  const fn = value.match(/^([a-z-]+)\((.*)\)$/);
  if (!fn) return undefined;
  const [, name, body] = fn as unknown as [string, string, string];

  if (name === 'rgb' || name === 'rgba') {
    const { parts, alpha } = channels(body);
    if (parts.length < 3) return undefined;
    return {
      r: clamp(Math.round(num(parts[0]!, 255)), 0, 255),
      g: clamp(Math.round(num(parts[1]!, 255)), 0, 255),
      b: clamp(Math.round(num(parts[2]!, 255)), 0, 255),
      a: alphaOf(alpha),
    };
  }
  if (name === 'hsl' || name === 'hsla') {
    const { parts, alpha } = channels(body);
    if (parts.length < 3) return undefined;
    return hslToRgba(hue(parts[0]!), num(parts[1]!, 100) / 100, num(parts[2]!, 100) / 100, alphaOf(alpha));
  }
  if (name === 'oklab') {
    const { parts, alpha } = channels(body);
    return oklabToRgba(num(parts[0]!, 1), num(parts[1]!, 0.4), num(parts[2]!, 0.4), alphaOf(alpha));
  }
  if (name === 'oklch') {
    const { parts, alpha } = channels(body);
    const L = num(parts[0]!, 1);
    const C = num(parts[1]!, 0.4);
    const H = (hue(parts[2]!) * Math.PI) / 180;
    return oklabToRgba(L, C * Math.cos(H), C * Math.sin(H), alphaOf(alpha));
  }
  if (name === 'lab') {
    const { parts, alpha } = channels(body);
    return labToRgba(num(parts[0]!, 100), num(parts[1]!, 125), num(parts[2]!, 125), alphaOf(alpha));
  }
  if (name === 'lch') {
    const { parts, alpha } = channels(body);
    const C = num(parts[1]!, 150);
    const H = (hue(parts[2]!) * Math.PI) / 180;
    return labToRgba(num(parts[0]!, 100), C * Math.cos(H), C * Math.sin(H), alphaOf(alpha));
  }
  if (name === 'color') {
    const space = body.trim().split(/\s+/)[0];
    const rest = body.trim().slice(space!.length);
    const { parts, alpha } = channels(rest);
    const [x, y, z] = parts.map((p) => num(p, 1));
    if (x === undefined || y === undefined || z === undefined) return undefined;
    if (space === 'srgb') {
      return {
        r: clamp(Math.round(x * 255), 0, 255),
        g: clamp(Math.round(y * 255), 0, 255),
        b: clamp(Math.round(z * 255), 0, 255),
        a: alphaOf(alpha),
      };
    }
    if (space === 'srgb-linear') return linearToRgba(x, y, z, alphaOf(alpha));
    if (space === 'display-p3') {
      const [lr, lg, lb] = [x, y, z].map(toLinear) as [number, number, number];
      return linearToRgba(
        1.2249401 * lr - 0.2249404 * lg + 0 * lb,
        -0.0420569 * lr + 1.0420571 * lg + 0 * lb,
        -0.0196376 * lr - 0.0786361 * lg + 1.0982735 * lb,
        alphaOf(alpha),
      );
    }
    return undefined;
  }
  return undefined;
}

export function toHex(c: Pick<Rgba, 'r' | 'g' | 'b'>): string {
  const h = (n: number) => clamp(Math.round(n), 0, 255).toString(16).padStart(2, '0');
  return `#${h(c.r)}${h(c.g)}${h(c.b)}`.toUpperCase();
}

/** Blends a translucent colour over a backdrop, both sRGB. */
export function flatten(top: Rgba, backdrop: Rgba = { r: 255, g: 255, b: 255, a: 1 }): Rgba {
  const a = top.a;
  return {
    r: top.r * a + backdrop.r * (1 - a),
    g: top.g * a + backdrop.g * (1 - a),
    b: top.b * a + backdrop.b * (1 - a),
    a: 1,
  };
}

/** Relative luminance, WCAG 2. */
export function luminance(c: Pick<Rgba, 'r' | 'g' | 'b'>): number {
  const [r, g, b] = [c.r, c.g, c.b].map((v) => toLinear(v / 255)) as [number, number, number];
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/** Distance in sRGB weighted for the eye ("redmean"). 0 to about 765. */
export function colourDistance(a: Pick<Rgba, 'r' | 'g' | 'b'>, b: Pick<Rgba, 'r' | 'g' | 'b'>): number {
  const rm = (a.r + b.r) / 2;
  const dr = a.r - b.r;
  const dg = a.g - b.g;
  const db = a.b - b.b;
  return Math.sqrt((2 + rm / 256) * dr * dr + 4 * dg * dg + (2 + (255 - rm) / 256) * db * db);
}

export type ColourRole = 'background' | 'text' | 'border' | 'accent' | 'fill';

export interface ColourSample {
  value: string;
  role: ColourRole;
  /** Area in square pixels this colour covers (background, fill) or text length weight. */
  weight: number;
}

export interface PaletteEntry {
  hex: string;
  role: ColourRole;
  coverage: number;
  name: string;
}

/** Plain names so a palette reads well in Copy for AI and in Finder. */
export function nameColour(hex: string): string {
  const c = parseColour(hex);
  if (!c) return 'Colour';
  const max = Math.max(c.r, c.g, c.b);
  const min = Math.min(c.r, c.g, c.b);
  const l = (max + min) / 2 / 255;
  const s = max === min ? 0 : (max - min) / 255 / (1 - Math.abs(2 * l - 1));
  if (s < 0.12) {
    if (l < 0.08) return 'Black';
    if (l > 0.95) return 'White';
    if (l < 0.3) return 'Dark grey';
    if (l > 0.8) return 'Light grey';
    return 'Grey';
  }
  let h = 0;
  const d = max - min;
  if (max === c.r) h = ((c.g - c.b) / d) % 6;
  else if (max === c.g) h = (c.b - c.r) / d + 2;
  else h = (c.r - c.g) / d + 4;
  h = (h * 60 + 360) % 360;
  const names: [number, string][] = [
    [15, 'Red'],
    [40, 'Orange'],
    [65, 'Yellow'],
    [160, 'Green'],
    [195, 'Teal'],
    [250, 'Blue'],
    [285, 'Indigo'],
    [330, 'Purple'],
    [360, 'Red'],
  ];
  const base = names.find(([limit]) => h < limit)?.[1] ?? 'Red';
  const prefix = l < 0.3 ? 'Dark ' : l > 0.8 ? 'Light ' : '';
  return prefix + (prefix ? base.toLowerCase() : base);
}

/**
 * Builds a palette from colour samples: flattens alpha over white, merges
 * near duplicates, ranks by weight and returns at most `max` colours.
 */
export function buildPalette(samples: ColourSample[], options: { max?: number; mergeDistance?: number } = {}): PaletteEntry[] {
  const max = options.max ?? 12;
  const mergeDistance = options.mergeDistance ?? 18;
  const buckets: { rgba: Rgba; hex: string; weight: number; roles: Map<ColourRole, number> }[] = [];
  let total = 0;

  for (const sample of samples) {
    const parsed = parseColour(sample.value);
    if (!parsed || parsed.a < 0.05 || sample.weight <= 0) continue;
    const flat = parsed.a < 1 ? flatten(parsed) : parsed;
    total += sample.weight;
    const near = buckets.find((b) => colourDistance(b.rgba, flat) <= mergeDistance);
    if (near) {
      near.weight += sample.weight;
      near.roles.set(sample.role, (near.roles.get(sample.role) ?? 0) + sample.weight);
    } else {
      buckets.push({ rgba: flat, hex: toHex(flat), weight: sample.weight, roles: new Map([[sample.role, sample.weight]]) });
    }
  }

  return buckets
    .sort((a, b) => b.weight - a.weight)
    .slice(0, max)
    .map((b) => {
      const role = [...b.roles.entries()].sort((x, y) => y[1] - x[1])[0]![0];
      return {
        hex: b.hex,
        role,
        coverage: total > 0 ? Math.round((b.weight / total) * 1000) / 1000 : 0,
        name: nameColour(b.hex),
      };
    });
}
