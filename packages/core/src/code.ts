// Code saves: the language table and the rules that read a language from a
// page hint, a file name or the text itself (save-kinds 1.5.2). The Mac app
// holds the same table and rules in CodeLanguage.swift; both read the cases
// in schema/fixtures/code-language.json and text-titles.json.

export interface CodeLanguage {
  id: string;
  name: string;
  /** The extension of code/snippet.<ext>. */
  ext: string;
  /** Page hints and file name extensions that mean this language. */
  aliases: readonly string[];
}

export const CODE_LANGUAGES: readonly CodeLanguage[] = [
  { id: 'html', name: 'HTML', ext: 'html', aliases: ['html', 'htm', 'markup', 'xhtml'] },
  { id: 'xml', name: 'XML', ext: 'xml', aliases: ['xml', 'svg', 'plist'] },
  { id: 'css', name: 'CSS', ext: 'css', aliases: ['css'] },
  { id: 'scss', name: 'SCSS', ext: 'scss', aliases: ['scss', 'sass', 'less'] },
  { id: 'javascript', name: 'JavaScript', ext: 'js', aliases: ['js', 'javascript', 'mjs', 'cjs', 'node'] },
  { id: 'jsx', name: 'JSX', ext: 'jsx', aliases: ['jsx'] },
  { id: 'typescript', name: 'TypeScript', ext: 'ts', aliases: ['ts', 'typescript', 'mts', 'cts'] },
  { id: 'tsx', name: 'TSX', ext: 'tsx', aliases: ['tsx'] },
  { id: 'json', name: 'JSON', ext: 'json', aliases: ['json', 'jsonc', 'json5'] },
  { id: 'swift', name: 'Swift', ext: 'swift', aliases: ['swift'] },
  { id: 'python', name: 'Python', ext: 'py', aliases: ['py', 'python', 'python3'] },
  { id: 'ruby', name: 'Ruby', ext: 'rb', aliases: ['rb', 'ruby'] },
  { id: 'go', name: 'Go', ext: 'go', aliases: ['go', 'golang'] },
  { id: 'rust', name: 'Rust', ext: 'rs', aliases: ['rs', 'rust'] },
  { id: 'java', name: 'Java', ext: 'java', aliases: ['java'] },
  { id: 'kotlin', name: 'Kotlin', ext: 'kt', aliases: ['kt', 'kts', 'kotlin'] },
  { id: 'c', name: 'C', ext: 'c', aliases: ['c', 'h'] },
  { id: 'cpp', name: 'C++', ext: 'cpp', aliases: ['cpp', 'cc', 'cxx', 'hpp', 'c++'] },
  { id: 'csharp', name: 'C#', ext: 'cs', aliases: ['cs', 'csharp', 'c#'] },
  { id: 'php', name: 'PHP', ext: 'php', aliases: ['php'] },
  { id: 'shell', name: 'Shell', ext: 'sh', aliases: ['sh', 'bash', 'zsh', 'shell', 'console', 'shell-session', 'terminal'] },
  { id: 'sql', name: 'SQL', ext: 'sql', aliases: ['sql', 'postgres', 'mysql', 'sqlite'] },
  { id: 'yaml', name: 'YAML', ext: 'yaml', aliases: ['yml', 'yaml'] },
  { id: 'markdown', name: 'Markdown', ext: 'md', aliases: ['md', 'markdown', 'mdx'] },
  { id: 'graphql', name: 'GraphQL', ext: 'graphql', aliases: ['graphql', 'gql'] },
  { id: 'glsl', name: 'GLSL', ext: 'glsl', aliases: ['glsl', 'frag', 'vert', 'wgsl', 'shader'] },
  { id: 'vue', name: 'Vue', ext: 'vue', aliases: ['vue'] },
  { id: 'svelte', name: 'Svelte', ext: 'svelte', aliases: ['svelte'] },
  { id: 'dart', name: 'Dart', ext: 'dart', aliases: ['dart'] },
  { id: 'text', name: 'Plain text', ext: 'txt', aliases: ['txt', 'text', 'plain', 'plaintext'] },
];

export type LanguageId = string;

const BY_ID = new Map(CODE_LANGUAGES.map((l) => [l.id, l]));
const BY_ALIAS = new Map(CODE_LANGUAGES.flatMap((l) => l.aliases.map((a) => [a, l.id] as const)));

/** The language an alias names (a page hint word or a file extension), ignoring case. */
function fromAlias(alias: string): LanguageId | null {
  return BY_ALIAS.get(alias.toLowerCase()) ?? null;
}

/**
 * The language a class or attribute value names: language-ts, lang-js,
 * hljs language-python, highlight-source-swift, highlight-ts, brush: js, or
 * a bare alias.
 */
export function languageFromHint(hint: string): LanguageId | null {
  const h = hint.trim().toLowerCase();
  const brush = /brush:\s*([\w#+-]+)/.exec(h);
  if (brush) return fromAlias(brush[1]!);
  for (const token of h.split(/\s+/)) {
    const m = /^(?:language-|lang-|highlight-source-|highlight-)([\w#+-]+)$/.exec(token);
    if (m) {
      const id = fromAlias(m[1]!);
      if (id) return id;
    }
  }
  for (const token of h.split(/\s+/)) {
    const id = fromAlias(token);
    if (id) return id;
  }
  return null;
}

/** The language of a file name, by its extension. Null with no extension. */
export function languageFromFileName(name: string): LanguageId | null {
  const base = name.trim().split(/[\\/]/).pop() ?? '';
  const dot = base.lastIndexOf('.');
  if (dot <= 0 || dot === base.length - 1) return null;
  return fromAlias(base.slice(dot + 1));
}

/** The lines that are not empty. */
const textLines = (text: string) => text.replace(/\r\n?/g, '\n').split('\n').filter((l) => l.trim() !== '');

function isJson(text: string): boolean {
  const t = text.trim();
  if (!/^[[{]/.test(t)) return false;
  try {
    const v: unknown = JSON.parse(t);
    return typeof v === 'object' && v !== null;
  } catch {
    return false;
  }
}

/** Returns markup: return <Tag, return (<Tag or => <Tag. */
const returnsMarkup = (t: string) => /\breturn\s*\(?\s*<[A-Za-z]/.test(t) || /=>\s*\(?\s*<[A-Za-z]/.test(t);

/** The language of a text, by the rules of save-kinds 1.5.2, in order. */
export function detectLanguage(text: string): LanguageId {
  const t = text.replace(/\r\n?/g, '\n');
  const trimmed = t.trim();
  const lines = textLines(t);
  if (isJson(trimmed)) return 'json';
  if (trimmed.startsWith('<?xml')) return 'xml';
  if (trimmed.startsWith('<') && (/<\/[A-Za-z][\w-]*\s*>/.test(trimmed) || trimmed.includes('/>'))) return 'html';
  const yamlLine = (l: string) => {
    const s = l.trim();
    return /^#/.test(s) || /^-(\s.*)?$/.test(s) || /^(?:[A-Za-z0-9_.-]+|"[^"]*"|'[^']*'):(\s.*)?$/.test(s);
  };
  if (lines.length >= 2 && lines.every(yamlLine) && !lines.some((l) => /[{;)]\s*$/.test(l))) return 'yaml';
  if (t.includes('{') && lines.some((l) => /^\s*[\w-]+\s*:\s*[^;{}]+;\s*$/.test(l)) && !/\bfunction\b|=>|\bconst |\blet |\breturn\b/.test(t)) {
    return /\$[\w-]+\s*:|@mixin\b|@include\b/.test(t) || lines.some((l) => l.trim().startsWith('&')) ? 'scss' : 'css';
  }
  if (/\bimport (SwiftUI|Foundation|UIKit|AppKit)\b/.test(t) || /\bstruct \w+\s*:\s*View\b/.test(t) || /@State\b|@Observable\b/.test(t) || /\bfunc \w+\s*\([^)]*\)\s*->/.test(t)) {
    return 'swift';
  }
  const firstCode = lines.find((l) => !/^\s*\/\//.test(l));
  if ((firstCode && /^\s*package \w+/.test(firstCode)) || (t.includes('func ') && t.includes(':='))) return 'go';
  if (/\bfn \w+\s*[(<]/.test(t) || t.includes('let mut ') || /(^|\n)\s*impl\b/.test(t) || t.includes('pub fn ') || t.includes('use std::')) return 'rust';
  if (/\bgl_FragColor\b|\bgl_Position\b/.test(t) || /\buniform\s+(vec|float|mat|sampler)/.test(t) || /@fragment\b|@vertex\b/.test(t)) return 'glsl';
  if (
    lines.some((l) => /^\s*def \w+\s*\(.*\)\s*(->\s*[^:]+)?:\s*$/.test(l) || /^\s*from \S+ import \S+/.test(l) || /^\s*class \w+\s*(\(.*\))?:\s*$/.test(l)) ||
    t.includes('if __name__ ==')
  ) {
    return 'python';
  }
  if (/^#!\/(?:bin\/|usr\/bin\/env\s+)\S*(?:sh|bash|zsh)\b/.test(lines[0] ?? '') || lines.some((l) => /^\s*(\$ |npm |npx |pnpm |yarn |brew |git |cd |curl )/.test(l))) return 'shell';
  if (/\binterface \w+\s*\{/.test(t) || /\btype \w+\s*=/.test(t) || /:\s*(string|number|boolean)\b/.test(t) || /\bas const\b/.test(t)) {
    return returnsMarkup(t) ? 'tsx' : 'typescript';
  }
  if (
    lines.some((l) => /^\s*(const|let|var) [\w$]+\s*=/.test(l)) ||
    /\bfunction [\w$]+\s*\(/.test(t) ||
    t.includes('=>') ||
    /\bimport\b.+\bfrom\s+['"]/.test(t) ||
    t.includes('require(') ||
    /\bexport (default|const|function)\b/.test(t)
  ) {
    return returnsMarkup(t) ? 'jsx' : 'javascript';
  }
  if (/\bSELECT\b[\s\S]+\bFROM\b/i.test(t) || /\bCREATE TABLE\b/i.test(t) || /\bINSERT INTO\b/i.test(t) || /\bUPDATE \w+ SET\b/i.test(t)) return 'sql';
  return 'text';
}

/**
 * Whether a selection reads as code rather than prose or a prompt. Midjourney
 * parameters (--ar 16:9, --v 7) are taken out first. Four signals, and the
 * prose rule against them.
 */
export function looksLikeCode(text: string): boolean {
  if (isJson(text)) return true;
  const t = text.replace(/\r\n?/g, '\n').replace(/(^|\s)--[A-Za-z][\w-]*(?:\s+(?!--)[^\s]+)?/g, '$1');
  const lines = textLines(t);
  if (!lines.length) return false;
  const third = lines.length / 3;
  const endings = lines.filter((l) => /[;{}),]\s*$/.test(l)).length >= third;
  const tokens = ['=>', '===', '::', '</', '#include', 'func ', 'def ', 'const ', 'import '].some((s) => t.includes(s));
  const visible = t.replace(/\s/g, '');
  const symbols = visible.length > 0 && (visible.match(/[{}[\]();=<>]/g)?.length ?? 0) / visible.length >= 0.06;
  const indented = lines.filter((l) => /^( {2}|\t)/.test(l)).length >= third;
  const signals = [endings, tokens, symbols, indented].filter(Boolean).length;
  const prose = lines.filter((l) => /[.!?]\s*$/.test(l) && l.trim().split(/\s+/).length >= 6).length > lines.length / 2;
  return signals >= 2 && !prose;
}

export function languageName(id: LanguageId): string {
  return BY_ID.get(id)?.name ?? 'Plain text';
}

/** The extension of code/snippet.<ext> for a language; txt when it is not known. */
export function extensionFor(id: LanguageId | undefined): string {
  return (id && BY_ID.get(id)?.ext) || 'txt';
}

/**
 * A code save's title: the file name; else the first name the code declares;
 * else "<Language> snippet", "Code snippet" for plain text.
 */
export function codeTitle(text: string, language: LanguageId, fileName?: string): string {
  if (fileName?.trim()) return fileName.trim();
  const t = text.replace(/\r\n?/g, '\n');
  const patterns = [
    /\bfunction\s+([A-Za-z_$][\w$]*)/,
    /\bclass\s+([A-Za-z_$][\w$]*)/,
    /\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=/,
    /(?:^|\n)\s*def\s+([A-Za-z_]\w*)/,
    /\bfunc\s+([A-Za-z_]\w*)/,
    /\bstruct\s+([A-Za-z_]\w*)/,
    /\bfn\s+([A-Za-z_]\w*)/,
  ];
  let best: { at: number; name: string } | null = null;
  for (const re of patterns) {
    const m = re.exec(t);
    if (m && (!best || m.index < best.at)) best = { at: m.index, name: m[1]! };
  }
  if (best) return best.name;
  if (language === 'css' || language === 'scss') {
    const selector = textLines(t).find((l) => /\{\s*$/.test(l) && !l.trim().startsWith('@'));
    if (selector) return selector.replace(/\{\s*$/, '').trim();
  }
  return language === 'text' || !BY_ID.has(language) ? 'Code snippet' : `${languageName(language)} snippet`;
}
