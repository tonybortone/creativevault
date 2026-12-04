// Code blocks on a page (save-kinds 3.3): which element is a block of code,
// and its text, language, file name and line anchor, read the way the page
// draws them. Pure DOM work, with `display` and `measure` passed in by tests,
// since happy-dom computes no layout.

import { detectLanguage, languageFromFileName, languageFromHint, type LanguageId } from '@creativevault/core';
import { quietDocument } from './html';

export interface CodeBlockCapture {
  el: Element;
  text: string;
  language: { id: LanguageId; from: 'page' | 'file' | 'detected' };
  fileName: string | null;
  lineAnchor: string | null;
  lines: number;
  /** Only the lines an editor had drawn were read. */
  partial: boolean;
}

export interface BlockEnv {
  /** Computed display; tests pass their own. */
  display?: (el: Element) => string;
  /** scrollHeight and clientHeight; tests pass their own. */
  measure?: (el: Element) => { scrollHeight: number; clientHeight: number };
}

const computedDisplay = (el: Element) => getComputedStyle(el).display;
const scrollSize = (el: Element) => ({ scrollHeight: el.scrollHeight, clientHeight: el.clientHeight });

/**
 * GitHub's file, gist and Markdown code, in one list since GitHub changes its
 * markup. Checked against test/fixtures/code/github.html, written by hand.
 */
export const GITHUB_CODE = ['#read-only-cursor-text-area', '.react-code-lines', '.blob-wrapper table.highlight', '.markdown-body div.highlight pre'] as const;
/** Editors: CodeMirror 6 (also CodePen), CodeMirror 5, Monaco, Ace. */
export const EDITORS = ['.cm-editor', '.CodeMirror', '.monaco-editor', '.ace_editor'] as const;

/** At most this many levels up from the element under the pointer. */
const LEVELS = 8;

/** The code block an element is in: a GitHub view, an editor, a pre, or a block code. Null for inline code or none. */
export function codeBlockFor(el: Element, env: BlockEnv = {}): Element | null {
  const display = env.display ?? computedDisplay;
  for (const selector of [...GITHUB_CODE, ...EDITORS]) {
    const hit = el.closest(selector);
    if (hit && depth(el, hit) <= LEVELS) return githubRoot(hit) ?? hit;
  }
  let e: Element | null = el;
  for (let i = 0; e && i <= LEVELS; i++, e = e.parentElement) {
    if (e.tagName === 'PRE') return e;
    if (e.tagName === 'CODE' && display(e) === 'block') return e.closest('pre') ?? e;
  }
  return null;
}

function depth(from: Element, to: Element): number {
  let n = 0;
  for (let e: Element | null = from; e && e !== to; e = e.parentElement) n++;
  return n;
}

/** On GitHub's file view, the line rows and the read only textarea share a parent: that is the block. */
function githubRoot(hit: Element): Element | null {
  if (hit.id === 'read-only-cursor-text-area' || hit.classList.contains('react-code-lines')) {
    const textarea = hit.ownerDocument.getElementById('read-only-cursor-text-area');
    let common: Element | null = hit;
    while (common && textarea && !common.contains(textarea)) common = common.parentElement;
    return common;
  }
  return null;
}

const GUTTER = /(^|\s)(line-number|line-numbers|linenos|gutter|ln-num|blob-num)(\s|$)/;

/** The text of a pre or block code: no buttons (Copy), no line number gutters. */
function preText(block: Element): string {
  // In a document of its own, so a picture inside the block is not fetched again.
  const copy = quietDocument().importNode(block, true);
  for (const node of copy.querySelectorAll('button, [class]')) {
    if (node.tagName === 'BUTTON' || GUTTER.test(node.getAttribute('class') ?? '')) node.remove();
  }
  // A table whose first column holds only line numbers (highlight tables).
  for (const row of copy.querySelectorAll('tr')) {
    const first = row.querySelector('td, th');
    if (first && /^\s*\d+\s*$/.test(first.textContent ?? '')) first.remove();
  }
  if (copy.querySelector('tr')) {
    return [...copy.querySelectorAll('tr')].map((r) => (r.textContent ?? '').replace(/\n$/, '')).join('\n');
  }
  return copy.textContent ?? '';
}

/** The drawn lines of an editor, in order, and whether more lines exist than are drawn. */
function editorText(block: Element, env: BlockEnv): { text: string; partial: boolean } | null {
  const measure = env.measure ?? scrollSize;
  const scroller = block.querySelector('.cm-scroller, .CodeMirror-scroll, .monaco-scrollable-element, .ace_scroller') ?? block;
  const size = measure(scroller);
  const partial = size.scrollHeight - size.clientHeight > 4;
  for (const selector of ['.cm-line', '.CodeMirror-line', '.ace_line']) {
    const lines = [...block.querySelectorAll(selector)];
    if (lines.length) return { text: lines.map((l) => l.textContent ?? '').join('\n'), partial };
  }
  // Monaco draws its lines out of order; their inline style.top gives the order.
  const view = [...block.querySelectorAll<HTMLElement>('.view-line')];
  if (view.length) {
    const top = (l: HTMLElement) => parseFloat(l.style.top) || 0;
    return { text: view.sort((a, b) => top(a) - top(b)).map((l) => (l.textContent ?? '').replace(/ /g, ' ')).join('\n'), partial };
  }
  return null;
}

/** The same clean up as a selection, plus spaces at the end of each line. */
export function cleanCode(text: string): string {
  return text
    .replace(/\r\n?/g, '\n')
    .replace(/ /g, ' ')
    .split('\n')
    .map((l) => l.replace(/[ \t]+$/, ''))
    .join('\n')
    .replace(/^(\s*\n)+/, '')
    .replace(/(\n\s*)+$/, '');
}

const LANGUAGE_ATTRIBUTES = ['data-language', 'data-lang', 'data-code-language', 'data-mode-id'];
const CODEPEN_PANES: Record<string, LanguageId> = { 'box-html': 'html', 'box-css': 'css', 'box-js': 'javascript' };

/** The language the page names for a block: attributes, then class names, on the block, its code child and two ancestors. */
function pageLanguage(block: Element): LanguageId | null {
  const places = [block, block.querySelector('code'), block.parentElement, block.parentElement?.parentElement].filter((e): e is Element => Boolean(e));
  for (const e of places) {
    for (const attribute of LANGUAGE_ATTRIBUTES) {
      const value = e.getAttribute(attribute);
      const id = value ? languageFromHint(value) : null;
      if (id) return id;
    }
  }
  for (const e of places) {
    const id = languageFromHint(e.getAttribute('class') ?? '');
    if (id) return id;
  }
  // A CodePen pane, or the preprocessor its title names (SCSS, TypeScript).
  const pane = block.closest('#box-html, #box-css, #box-js');
  if (pane) {
    const title = pane.querySelector('.box-title, .editor-title, h2')?.textContent ?? '';
    return languageFromHint(title.trim().split(/\s+/)[0] ?? '') ?? CODEPEN_PANES[pane.id] ?? null;
  }
  return null;
}

/** The file a GitHub /blob/ or gist page shows. */
function githubFileName(loc: Location | URL | undefined, block: Element): string | null {
  if (!loc || !/(^|\.)github\.com$/.test(loc.hostname)) return null;
  const blob = /\/blob\/[^/]+\/(.+)$/.exec(loc.pathname);
  if (blob) return decodeURIComponent(blob[1]!.split('/').pop()!);
  if (/(^|\.)gist\.github\.com$/.test(loc.hostname)) {
    const file = block.closest('.file')?.querySelector('.gist-blob-name, .file-info strong, [data-file-name]');
    return file?.getAttribute('data-file-name') ?? file?.textContent?.trim() ?? null;
  }
  return null;
}

/** #L12 or #L12-L40: the line rows the user selected on a GitHub file view. */
function githubLineAnchor(loc: Location | URL | undefined, block: Element): string | null {
  if (!loc || !/\/blob\//.test(loc.pathname)) return null;
  const selected = [...block.querySelectorAll('[data-line-number][aria-selected="true"], .selected-line [data-line-number], tr.highlighted [data-line-number]')]
    .map((e) => Number(e.getAttribute('data-line-number')))
    .filter((n) => Number.isInteger(n) && n > 0);
  let lines = selected;
  const textarea = block.ownerDocument.getElementById('read-only-cursor-text-area') as HTMLTextAreaElement | null;
  if (!lines.length && textarea && block.contains(textarea) && textarea.selectionEnd > textarea.selectionStart) {
    const before = textarea.value.slice(0, textarea.selectionStart).split('\n').length;
    const through = textarea.value.slice(0, textarea.selectionEnd).replace(/\n$/, '').split('\n').length;
    lines = [before, through];
  }
  if (!lines.length) return null;
  const first = Math.min(...lines);
  const last = Math.max(...lines);
  return first === last ? `#L${first}` : `#L${first}-L${last}`;
}

/** Reads a code block found by codeBlockFor. */
export function readCodeBlock(block: Element, loc?: Location | URL, env: BlockEnv = {}): CodeBlockCapture {
  const textarea = block.ownerDocument.getElementById('read-only-cursor-text-area') as HTMLTextAreaElement | null;
  let raw: string;
  let partial = false;
  if (textarea && block.contains(textarea)) raw = textarea.value;
  else {
    const editor = EDITORS.some((s) => block.matches(s)) ? editorText(block, env) : null;
    if (editor) ({ text: raw, partial } = editor);
    else raw = preText(block);
  }
  const text = cleanCode(raw);
  const fileName = githubFileName(loc, block);
  const fromPage = pageLanguage(block);
  const fromFile = fileName ? languageFromFileName(fileName) : null;
  const language: CodeBlockCapture['language'] = fromPage ? { id: fromPage, from: 'page' } : fromFile ? { id: fromFile, from: 'file' } : { id: detectLanguage(text), from: 'detected' };
  return {
    el: block,
    text,
    language,
    fileName,
    lineAnchor: githubLineAnchor(loc, block),
    lines: text ? text.split('\n').length : 0,
    partial,
  };
}
