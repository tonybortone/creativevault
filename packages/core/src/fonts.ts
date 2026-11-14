// Font helpers: read the first real family from a font-family stack and
// aggregate font usage into the `fonts` list of a save.

const GENERIC = new Set([
  'serif',
  'sans-serif',
  'monospace',
  'cursive',
  'fantasy',
  'system-ui',
  'ui-serif',
  'ui-sans-serif',
  'ui-monospace',
  'ui-rounded',
  'emoji',
  'math',
  'fangsong',
  '-apple-system',
  'blinkmacsystemfont',
]);

/** Splits a font-family value into names, respecting quotes. */
export function splitFontFamily(value: string): string[] {
  const out: string[] = [];
  let current = '';
  let quote: string | null = null;
  for (const char of value) {
    if (quote) {
      if (char === quote) quote = null;
      else current += char;
    } else if (char === '"' || char === "'") {
      quote = char;
    } else if (char === ',') {
      if (current.trim()) out.push(current.trim());
      current = '';
    } else {
      current += char;
    }
  }
  if (current.trim()) out.push(current.trim());
  return out.map((name) => name.replace(/\s+/g, ' '));
}

export function isGenericFamily(name: string): boolean {
  return GENERIC.has(name.toLowerCase());
}

/**
 * The family the author asked for: the first non generic name in the stack,
 * or the first generic one when the stack has nothing else.
 */
export function primaryFamily(value: string): string | undefined {
  const names = splitFontFamily(value);
  return names.find((n) => !isGenericFamily(n)) ?? names[0];
}

/** Computed font-weight is a number string; keywords map to CSS numbers. */
export function parseWeight(value: string): number {
  const v = value.trim().toLowerCase();
  if (v === 'normal') return 400;
  if (v === 'bold') return 700;
  const n = Math.round(parseFloat(v));
  if (!Number.isFinite(n)) return 400;
  return Math.min(1000, Math.max(1, n));
}

export type FontUsage = 'headings' | 'body' | 'code' | 'ui';

export interface FontSample {
  family: string; // font-family value as computed
  weight: string; // font-weight value as computed
  size: number; // px
  tag: string; // lower case tag name
  /** How much text uses it, for ranking. */
  chars: number;
}

export interface FontEntry {
  family: string;
  weights: number[];
  usage: string;
  /** For ranking and the Found panel. */
  chars: number;
}

const HEADING_TAGS = new Set(['h1', 'h2', 'h3', 'h4', 'h5', 'h6']);
const CODE_TAGS = new Set(['code', 'pre', 'kbd', 'samp']);
const UI_TAGS = new Set(['button', 'input', 'select', 'textarea', 'label', 'nav', 'a']);

function usageOf(sample: FontSample): FontUsage {
  if (CODE_TAGS.has(sample.tag)) return 'code';
  if (HEADING_TAGS.has(sample.tag) || sample.size >= 28) return 'headings';
  if (UI_TAGS.has(sample.tag)) return 'ui';
  return 'body';
}

const USAGE_LABEL: Record<FontUsage, string> = {
  headings: 'Headings',
  body: 'Body',
  code: 'Code',
  ui: 'Buttons and links',
};

/** "Headings and body", "Code", "Body, buttons and links" */
export function describeUsage(usages: Iterable<FontUsage>): string {
  const order: FontUsage[] = ['headings', 'body', 'ui', 'code'];
  const set = new Set(usages);
  const labels = order.filter((u) => set.has(u)).map((u, i) => (i === 0 ? USAGE_LABEL[u] : USAGE_LABEL[u].toLowerCase()));
  if (labels.length <= 1) return labels[0] ?? 'Body';
  return `${labels.slice(0, -1).join(', ')} and ${labels.at(-1)}`;
}

export function aggregateFonts(samples: FontSample[]): FontEntry[] {
  const byFamily = new Map<string, { family: string; weights: Set<number>; usages: Map<FontUsage, number>; chars: number }>();
  for (const sample of samples) {
    const family = primaryFamily(sample.family);
    if (!family) continue;
    const key = family.toLowerCase();
    let entry = byFamily.get(key);
    if (!entry) {
      entry = { family, weights: new Set(), usages: new Map(), chars: 0 };
      byFamily.set(key, entry);
    }
    entry.weights.add(parseWeight(sample.weight));
    const usage = usageOf(sample);
    entry.usages.set(usage, (entry.usages.get(usage) ?? 0) + sample.chars);
    entry.chars += sample.chars;
  }
  return [...byFamily.values()]
    .sort((a, b) => b.chars - a.chars)
    .map((e) => ({
      family: e.family,
      weights: [...e.weights].sort((a, b) => a - b),
      usage: describeUsage([...e.usages.entries()].filter(([, chars]) => chars > 0 || e.chars === 0).map(([u]) => u)),
      chars: e.chars,
    }));
}
