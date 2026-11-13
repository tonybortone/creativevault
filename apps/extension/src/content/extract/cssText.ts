// Small CSS text helpers that do not need a page. Kept apart so unit tests
// can run them without a browser.

/** Splits a selector list at top level commas: "a, :is(b, c)" -> ["a", ":is(b, c)"]. */
export function splitSelectors(list: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote: string | null = null;
  let current = '';
  for (let i = 0; i < list.length; i++) {
    const c = list[i]!;
    if (quote) {
      current += c;
      if (c === '\\') current += list[++i] ?? '';
      else if (c === quote) quote = null;
      continue;
    }
    if (c === '"' || c === "'") quote = c;
    else if (c === '(' || c === '[') depth++;
    else if (c === ')' || c === ']') depth = Math.max(0, depth - 1);
    else if (c === ',' && depth === 0) {
      if (current.trim()) out.push(current.trim());
      current = '';
      continue;
    }
    current += c;
  }
  if (current.trim()) out.push(current.trim());
  return out;
}

/** Splits "a: b; c: url(x;y)" into declarations, respecting strings and brackets. */
export function splitDeclarations(text: string): string[] {
  const out: string[] = [];
  let depth = 0;
  let quote: string | null = null;
  let current = '';
  for (let i = 0; i < text.length; i++) {
    const c = text[i]!;
    if (quote) {
      current += c;
      if (c === '\\') current += text[++i] ?? '';
      else if (c === quote) quote = null;
      continue;
    }
    if (c === '"' || c === "'") quote = c;
    else if (c === '(' || c === '[') depth++;
    else if (c === ')' || c === ']') depth = Math.max(0, depth - 1);
    else if (c === ';' && depth === 0) {
      if (current.trim()) out.push(current.trim());
      current = '';
      continue;
    }
    current += c;
  }
  if (current.trim()) out.push(current.trim());
  return out;
}

export function declarationName(declaration: string): string {
  const i = declaration.indexOf(':');
  return (i < 0 ? declaration : declaration.slice(0, i)).trim().toLowerCase();
}

const PSEUDO_ELEMENTS =
  /::?(?:before|after|first-line|first-letter|placeholder|marker|selection|backdrop|file-selector-button|cue|target-text|spelling-error|grammar-error|view-transition[\w-]*(?:\([^)]*\))?|part\([^)]*\)|slotted\([^)]*\)|highlight\([^)]*\)|-webkit-[\w-]+(?:\([^)]*\))?|-moz-[\w-]+)/gi;

// State pseudo classes. Stripping them keeps rules for hover, focus and
// other states that apply to the captured elements.
const STATE_PSEUDO_CLASSES =
  /:(?:hover|focus-visible|focus-within|focus|active|visited|link|any-link|target-within|target|checked|indeterminate|placeholder-shown|autofill|-webkit-autofill|user-invalid|user-valid|invalid|valid|open|popover-open|modal|fullscreen|playing|paused|current|past|future)(?![\w-])/gi;

const NOT_ONLY_STATE = /:not\(\s*(?::[\w-]+\s*)+\)/gi;

/**
 * The selector without pseudo elements and state pseudo classes, so it can
 * be matched against elements as they are now. Returns null when nothing
 * is left to match.
 */
export function baseSelector(selector: string): string | null {
  let s = selector.replace(NOT_ONLY_STATE, (m) => {
    // Drop :not(:hover) style groups entirely, keep :not(.x).
    const inner = m.slice(5, -1);
    return inner.replace(STATE_PSEUDO_CLASSES, '').trim() === '' ? '' : m;
  });
  s = s.replace(PSEUDO_ELEMENTS, '').replace(STATE_PSEUDO_CLASSES, '').trim();
  if (!s) return '*';
  // A compound emptied by the removal ("a:hover > b" is fine, ":hover > b" is not).
  s = s.replace(/(^|[\s>+~(,])(?=$|[\s>+~),])/g, '$1*');
  s = s.replace(/^\s*[>+~]/, '* $&');
  s = s.replace(/[>+~]\s*$/, '$& *');
  return s.trim() || '*';
}

/** Names used in var(--name) references. */
export function referencedVariables(text: string): Set<string> {
  const out = new Set<string>();
  for (const m of text.matchAll(/var\(\s*(--[\w-]+)/g)) out.add(m[1]!);
  return out;
}

/** Inherited CSS properties (CSS specs plus Chrome specific ones). */
export const INHERITED = new Set([
  'border-collapse',
  'border-spacing',
  'caption-side',
  'caret-color',
  'accent-color',
  'color',
  'color-scheme',
  'cursor',
  'direction',
  'dominant-baseline',
  'empty-cells',
  'fill',
  'fill-opacity',
  'fill-rule',
  'font',
  'font-family',
  'font-feature-settings',
  'font-kerning',
  'font-language-override',
  'font-optical-sizing',
  'font-palette',
  'font-size',
  'font-size-adjust',
  'font-stretch',
  'font-style',
  'font-synthesis',
  'font-synthesis-small-caps',
  'font-synthesis-style',
  'font-synthesis-weight',
  'font-variant',
  'font-variant-alternates',
  'font-variant-caps',
  'font-variant-east-asian',
  'font-variant-emoji',
  'font-variant-ligatures',
  'font-variant-numeric',
  'font-variant-position',
  'font-variation-settings',
  'font-weight',
  'forced-color-adjust',
  'hanging-punctuation',
  'hyphenate-character',
  'hyphens',
  'image-orientation',
  'image-rendering',
  'letter-spacing',
  'line-break',
  'line-height',
  'list-style',
  'list-style-image',
  'list-style-position',
  'list-style-type',
  'marker',
  'marker-end',
  'marker-mid',
  'marker-start',
  'math-depth',
  'math-shift',
  'math-style',
  'orphans',
  'overflow-wrap',
  'paint-order',
  'pointer-events',
  'print-color-adjust',
  'quotes',
  'ruby-position',
  'shape-rendering',
  'stroke',
  'stroke-dasharray',
  'stroke-dashoffset',
  'stroke-linecap',
  'stroke-linejoin',
  'stroke-miterlimit',
  'stroke-opacity',
  'stroke-width',
  'tab-size',
  'text-align',
  'text-align-last',
  'text-anchor',
  'text-combine-upright',
  'text-decoration-skip-ink',
  'text-emphasis',
  'text-emphasis-color',
  'text-emphasis-position',
  'text-emphasis-style',
  'text-indent',
  'text-justify',
  'text-orientation',
  'text-rendering',
  'text-shadow',
  'text-size-adjust',
  'text-spacing-trim',
  'text-transform',
  'text-underline-offset',
  'text-underline-position',
  'text-wrap',
  'text-wrap-mode',
  'text-wrap-style',
  'visibility',
  'white-space',
  'white-space-collapse',
  'widows',
  'word-break',
  'word-spacing',
  'word-wrap',
  'writing-mode',
  'clip-rule',
  'color-interpolation',
  'color-interpolation-filters',
  'color-rendering',
  '-webkit-font-smoothing',
  '-webkit-text-fill-color',
  '-webkit-text-stroke',
  '-webkit-text-stroke-color',
  '-webkit-text-stroke-width',
  '-webkit-text-security',
  '-webkit-tap-highlight-color',
  '-webkit-hyphenate-character',
  '-webkit-locale',
  '-webkit-print-color-adjust',
  '-webkit-rtl-ordering',
  '-webkit-user-modify',
  '-webkit-text-size-adjust',
  '-webkit-line-break',
  '-webkit-text-orientation',
  '-webkit-writing-mode',
  '-webkit-border-horizontal-spacing',
  '-webkit-border-vertical-spacing',
  '-webkit-text-decorations-in-effect',
]);

/** Indents a block of CSS by `depth` levels of two spaces. */
export function indent(text: string, depth: number): string {
  if (depth <= 0) return text;
  const pad = '  '.repeat(depth);
  return text
    .split('\n')
    .map((line) => (line ? pad + line : line))
    .join('\n');
}

/** "a{b:c;d:e}" style rule into a readable block. */
export function formatRule(selector: string, declarations: string[]): string {
  if (!declarations.length) return '';
  return `${selector} {\n${declarations.map((d) => `  ${d};`).join('\n')}\n}`;
}

/** CSS identifiers used as animation names inside a declaration block. */
export function mentionsName(text: string, name: string): boolean {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return new RegExp(`(^|[\\s,:"'])${escaped}($|[\\s,;"')])`).test(text);
}

export function kebab(name: string): string {
  if (name.startsWith('--')) return name;
  if (name === 'cssFloat') return 'float';
  if (name === 'cssOffset') return 'offset';
  return name.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);
}
