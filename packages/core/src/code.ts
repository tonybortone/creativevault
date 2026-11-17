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
const RETURNS_MARKUP = /(\breturn\s*\(?\s*|=>\s*\(?\s*)<[A-Za-z]/;

// The patterns of detectLanguage and codeTitle. CodeLanguage.swift holds the same
// expressions; NOTES/reviews/x3-rules.md says which side decided each one.
const P = {
  closingTag: /<\/[A-Za-z][A-Za-z0-9:-]*\s*>/,
  yamlKey: /^[\p{L}\p{N}_.\-"']+:(\s.*)?$/u,
  cssDeclaration: /^\s*[-A-Za-z]+\s*:\s*[^;]+;\s*$/,
  scssVariable: /\$[\w-]+\s*:/,
  swiftView: /struct\s+\w+\s*:\s*View\b/,
  swiftFunc: /func\s+\w+\s*(<[^>]*>)?\s*\([^)]*\)\s*(async\s+)?(throws\s+)?->/,
  goPackage: /^\s*package\s+\w+\s*$/,
  rustFn: /\bfn\s+\w+\s*[(<]/,
  rustImpl: /^\s*impl\b/m,
  glslUniform: /\buniform\s+(vec|float|mat|sampler)/,
  pythonDef: /^\s*(async\s+)?def\s+\w+\s*\(.*\)\s*(->\s*[^:\n]+)?:\s*$/m,
  pythonFrom: /^\s*from\s+[\w.]+\s+import\s+\S/m,
  pythonClass: /^\s*class\s+\w+\s*(\([^)\n]*\))?\s*:\s*$/m,
  shebang: /^#!\s*\/(bin\/|usr\/bin\/env\s+)(ba|z)?sh\b/,
  tsInterface: /\binterface\s+\w+(\s*<[^>]*>)?(\s+extends\s+[^{]+)?\s*\{/,
  tsType: /\btype\s+\w+(\s*<[^>]*>)?\s*=/,
  tsAnnotation: /:\s*(string|number|boolean)\b/,
  jsDeclaration: /^\s*(export\s+)?(const|let|var)\s+[\w$]+\s*=/m,
  jsFunction: /\bfunction\s*\*?\s*[\w$]+\s*\(/,
  jsImport: /\bimport\s+[^;\n]+\s+from\s+['"]/,
  sql: /\bselect\b[\s\S]+?\bfrom\b|\bcreate\s+table\b|\binsert\s+into\b|\bupdate\s+\w+\s+set\b/i,
  midjourneyParameter: /(?<!\S)--[A-Za-z]+(?:[ \t]+(?!--)\S+)?/g,
  /** Declared names, in the order of codeTitle; the earliest in the text wins. */
  declarations: [
    /\bexport\s+default\s+function\s+([A-Za-z_$][\w$]*)/,
    /\bfunction\s*\*?\s*([A-Za-z_$][\w$]*)\s*[(<]/,
    /\bclass\s+([A-Za-z_$][\w$]*)/,
    /\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=\n]+)?=/,
    /\bdef\s+([A-Za-z_]\w*)/,
    /\bfunc\s+([A-Za-z_]\w*)/,
    /\bstruct\s+([A-Za-z_]\w*)/,
    /\bfn\s+([A-Za-z_]\w*)/,
  ],
};

/** Two lines or more, each key: value, key:, - item or a # comment, none ending in {, ; or ). */
function isYaml(lines: string[]): boolean {
  if (lines.length < 2) return false;
  return lines.every((line) => {
    const t = line.trim();
    if (/[{;)]$/.test(t)) return false;
    if (t.startsWith('#')) return true;
    if (t === '-' || t.startsWith('- ')) return true;
    return P.yamlKey.test(t);
  });
}

/** The language of a text, by the rules of save-kinds 1.5.2, in order. */
export function detectLanguage(text: string): LanguageId {
  const t = text.replace(/\r\n?/g, '\n');
  const trimmed = t.trim();
  const lines = textLines(t);
  if (isJson(trimmed)) return 'json';
  if (trimmed.startsWith('<?xml')) return 'xml';
  if (trimmed.startsWith('<') && (P.closingTag.test(trimmed) || trimmed.includes('/>'))) return 'html';
  if (isYaml(lines)) return 'yaml';
  if (trimmed.includes('{') && lines.some((l) => P.cssDeclaration.test(l)) && !['function', '=>', 'const ', 'let ', 'return'].some((s) => trimmed.includes(s))) {
    const scss = P.scssVariable.test(trimmed) || trimmed.includes('@mixin') || trimmed.includes('@include') || lines.some((l) => l.trim().startsWith('&'));
    return scss ? 'scss' : 'css';
  }
  if (['import SwiftUI', 'import Foundation', 'import UIKit', 'import AppKit', '@State', '@Observable'].some((s) => trimmed.includes(s)) || P.swiftView.test(trimmed) || P.swiftFunc.test(trimmed)) {
    return 'swift';
  }
  const firstCode = lines.find((l) => !l.trim().startsWith('//'));
  if (firstCode !== undefined && P.goPackage.test(firstCode)) return 'go';
  if (trimmed.includes('func ') && trimmed.includes(':=')) return 'go';
  if (P.rustFn.test(trimmed) || P.rustImpl.test(trimmed) || ['let mut ', 'pub fn ', 'use std::'].some((s) => trimmed.includes(s))) return 'rust';
  if (['gl_FragColor', 'gl_Position', '@fragment', '@vertex'].some((s) => trimmed.includes(s)) || P.glslUniform.test(trimmed)) return 'glsl';
  if (P.pythonDef.test(t) || P.pythonFrom.test(t) || P.pythonClass.test(t) || trimmed.includes('if __name__ ==')) return 'python';
  if (lines[0] !== undefined && P.shebang.test(lines[0])) return 'shell';
  const commands = ['$ ', 'npm ', 'npx ', 'pnpm ', 'yarn ', 'brew ', 'git ', 'cd ', 'curl '];
  if (lines.some((l) => commands.some((c) => l.replace(/^[ \t]+/, '').startsWith(c)))) return 'shell';
  const markup = RETURNS_MARKUP.test(trimmed);
  if (P.tsInterface.test(trimmed) || P.tsType.test(trimmed) || P.tsAnnotation.test(trimmed) || trimmed.includes('as const')) return markup ? 'tsx' : 'typescript';
  if (P.jsDeclaration.test(t) || P.jsFunction.test(trimmed) || trimmed.includes('=>') || P.jsImport.test(trimmed) || trimmed.includes('require(') || ['export default', 'export const', 'export function'].some((s) => trimmed.includes(s))) {
    return markup ? 'jsx' : 'javascript';
  }
  if (P.sql.test(trimmed)) return 'sql';
  return 'text';
}

/**
 * Whether a selection reads as code rather than prose or a prompt. Midjourney
 * parameters (--ar 16:9, --v 7) are taken out first. Four signals, and the
 * prose rule against them.
 */
export function looksLikeCode(text: string): boolean {
  const normal = text.replace(/\r\n?/g, '\n');
  if (isJson(normal.trim())) return true;
  const t = normal.replace(P.midjourneyParameter, '');
  const lines = textLines(t);
  if (!lines.length) return false;
  const third = lines.length / 3;
  const endings = lines.filter((l) => /[;{}),]$/.test(l.trim())).length >= third;
  const tokens = ['=>', '===', '::', '</', '#include', 'func ', 'def ', 'const ', 'import '].some((s) => t.includes(s));
  const visible = t.replace(/\s/g, '');
  const symbols = visible.length > 0 && (visible.match(/[{}[\]();=<>]/g)?.length ?? 0) / Array.from(visible).length >= 0.06;
  const indented = lines.filter((l) => l.startsWith('  ') || l.startsWith('\t')).length >= third;
  const signals = [endings, tokens, symbols, indented].filter(Boolean).length;
  const prose = lines.filter((l) => /[.!?]$/.test(l.trim()) && l.trim().split(/\s+/).length >= 6).length > lines.length / 2;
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
 * A code save's title: the file name; for CSS and SCSS, the first selector
 * (the text before the first { on its line, not an @ rule); else the first
 * name the code declares; else "<Language> snippet", "Code snippet" for plain text.
 */
export function codeTitle(text: string, language: LanguageId, fileName?: string): string {
  if (fileName?.trim()) return fileName.trim();
  const t = text.replace(/\r\n?/g, '\n');
  if (language === 'css' || language === 'scss') {
    for (const line of t.split('\n')) {
      const brace = line.indexOf('{');
      if (brace < 0) continue;
      const selector = line.slice(0, brace).trim();
      if (selector && !selector.startsWith('@')) return selector;
    }
  }
  let best: { at: number; name: string } | null = null;
  for (const re of P.declarations) {
    const m = re.exec(t);
    if (m?.[1] && (!best || m.index < best.at)) best = { at: m.index, name: m[1] };
  }
  if (best) return best.name;
  return language === 'text' || !BY_ID.has(language) ? 'Code snippet' : `${languageName(language)} snippet`;
}
