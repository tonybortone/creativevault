// Copy for AI Markdown, docs/spec.md section 5. Shared so the extension
// produces the same text the Mac app does; the app's MCP helper reuses the
// app's own text. Saves with code inside paste the code; animations, links,
// posts, videos and images paste their content and never code
// (schema/fixtures/copy-for-ai-kinds.json).

import { languageName } from './code';
import { highlightsBody, parseHighlights } from './highlights';
import { maskSecrets } from './privacy';
import { promptVariables, toolName } from './prompt';
import type { Save } from './types';

export interface CopyForAIOptions {
  html?: string;
  css?: string;
  /** Include the code blocks. Default true. A code save's own code is always included. */
  code?: boolean;
  /**
   * Mention that a picture is attached: the screenshot, a prompt's result
   * (one, or several on one sheet) or a board's sheet. Default true when the
   * save has a screenshot, a result or board pictures.
   */
  screenshot?: boolean;
  /** The text of a prompt, a code save, a note or a book's highlights, read from files.text. Secrets are masked. */
  text?: string;
  /** How many results a prompt has. Default: files.results. */
  results?: number;
  /** A board's captions, in order. Default: from board.items. */
  captions?: string[];
}

/** How many pictures one sheet holds. */
const SHEET_MAX = 12;

const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

function fence(lang: string, body: string): string {
  // Use a fence longer than any backtick run inside the body.
  const longest = Math.max(2, ...[...body.matchAll(/`+/g)].map((m) => m[0].length));
  const ticks = '`'.repeat(longest + 1);
  return `${ticks}${lang}\n${body.trimEnd()}\n${ticks}`;
}

/** The domain of a picture's address, for a board's list. */
function domain(url: string | undefined): string | null {
  if (!url) return null;
  try {
    return new URL(url).hostname.replace(/^www\./, '') || null;
  } catch {
    return null;
  }
}

function promptMarkdown(save: Save, options: CopyForAIOptions): string[] {
  const p = save.prompt ?? {};
  const skill = Boolean(p.skill?.name);
  const markdown = p.format === 'markdown' || skill;
  const lines = [`## ${save.title} (${skill ? 'skill' : 'prompt'})`];
  const tool = toolName(save);
  if (tool) lines.push(`Tool: ${tool}`);
  if (skill && p.skill?.description) lines.push(`Description: ${p.skill.description}`);
  lines.push(`Source: ${save.source.url}`);
  if (p.settings?.length) lines.push('Settings:', ...p.settings.map((x) => `- ${x.key}: ${x.value}`));
  const text = options.text ?? '';
  const names = promptVariables(text, markdown ? 'markdown' : 'text').map((v) => v.name);
  if (names.length) lines.push(`Variables: ${names.join(', ')}`);
  if (text) lines.push(fence(markdown ? 'markdown' : 'text', maskSecrets(text)));
  const results = options.results ?? save.files?.results?.length ?? 0;
  if (results > 0) {
    const attached = options.screenshot ?? true;
    lines.push(`Results: ${plural(results, 'image', 'images')}${attached ? (results === 1 ? ', attached' : ', attached as one sheet') : ''}`);
  }
  if (save.note) lines.push(`Note: ${save.note}`);
  return lines;
}

function codeMarkdown(save: Save, options: CopyForAIOptions): string[] {
  const c = save.code ?? {};
  const language = c.language ?? 'text';
  const lines = [`## ${save.title} (code)`, `Source: ${save.source.url}`, `Language: ${languageName(language)}`];
  if (c.fileName) lines.push(`File: ${c.fileName}`);
  if (options.text) lines.push(fence(language === 'text' ? 'text' : language, maskSecrets(options.text)));
  if (save.note) lines.push(`Note: ${save.note}`);
  return lines;
}

function boardMarkdown(save: Save, options: CopyForAIOptions): string[] {
  const items = save.board?.items ?? [];
  const captions = options.captions ?? items.map((i) => i.caption ?? '');
  const count = Math.max(items.length, captions.length);
  const lines = [`## ${save.title} (board)`];
  // Only a board whose pictures all come from one website has a source.
  if (!/^file:/i.test(save.source.url)) lines.push(`Source: ${save.source.url}`);
  const attached = count > 0 && (options.screenshot ?? true);
  if (count > 0) {
    let line = `Images: ${count}`;
    if (attached && count <= SHEET_MAX) line += `, attached as one sheet numbered 1 to ${count}`;
    else if (attached) line += `, the first ${SHEET_MAX} attached as one sheet numbered 1 to ${SHEET_MAX}, ${count - SHEET_MAX} more not attached`;
    lines.push(line);
  }
  for (let i = 0; i < count; i++) {
    const caption = captions[i]?.trim();
    const site = domain(items[i]?.sourceURL);
    lines.push(`${i + 1}. ${caption ? (site ? `${caption} (${site})` : caption) : site ? `Picture from ${site}` : 'Picture'}`);
  }
  if (save.note) lines.push(`Note: ${save.note}`);
  return lines;
}

/** A note is its own Markdown, as written: the first line is its title. */
function noteMarkdown(save: Save, options: CopyForAIOptions): string {
  const text = maskSecrets(options.text ?? '').trimEnd();
  return text ? `${text}\n` : `## ${save.title} (note)\n`;
}

const BOOK_STATUS_WORDS = { toRead: 'To read', reading: 'Reading', finished: 'Finished' } as const;

/** Where the Open Library id leads: a work (OL…W) or an edition (OL…M). */
export function openLibraryURL(id: string): string {
  return `https://openlibrary.org/${id.endsWith('M') ? 'books' : 'works'}/${id}`;
}

/** A book: its details, then its highlights as highlights.md holds them, without the header. */
function bookMarkdown(save: Save, options: CopyForAIOptions): string[] {
  const book = save.book ?? {};
  const lines = [`## ${save.title} (book)`];
  const authors = book.authors ?? [];
  if (authors.length) lines.push(`${authors.length === 1 ? 'Author' : 'Authors'}: ${authors.join(', ')}`);
  const status = book.status ?? 'toRead';
  if (status in BOOK_STATUS_WORDS) {
    let line = `Status: ${BOOK_STATUS_WORDS[status as keyof typeof BOOK_STATUS_WORDS]}`;
    if (status === 'reading' && book.pages && book.currentPage) line += `, page ${book.currentPage} of ${book.pages}`;
    else if (status === 'reading' && book.percent !== undefined) line += `, ${Math.round(book.percent)}%`;
    else if (status !== 'reading' && book.pages) line += `, ${book.pages} pages`;
    lines.push(line);
  }
  if (book.startedOn) lines.push(`Started: ${book.startedOn}`);
  if (book.finishedOn) lines.push(`Finished: ${book.finishedOn}`);
  if (book.year !== undefined) lines.push(`Published: ${book.year}`);
  if (book.isbn) lines.push(`ISBN: ${book.isbn}`);
  if (book.openLibrary) lines.push(`Open Library: ${openLibraryURL(book.openLibrary)}`);
  if (save.note) lines.push(`Note: ${save.note}`);
  const text = maskSecrets(options.text ?? '');
  const count = parseHighlights(text).length;
  if (count === 0) lines.push('', 'No highlights yet.');
  else lines.push('', `Highlights (${count}):`, '', highlightsBody(text));
  return lines;
}

/** The kinds that paste their content instead of code. */
export const CONTENT_KINDS = ['motion', 'link', 'post', 'video', 'image'] as const;

export function isContentKind(kind: string): boolean {
  return (CONTENT_KINDS as readonly string[]).includes(kind);
}

/**
 * The link to paste, or null for the app's stand ins (file:clipboard, file:board,
 * file:<name>), which say only "This Mac". A page opened from a file keeps its
 * file:// address.
 */
function contentLink(save: Save): string | null {
  const url = save.source.url;
  if (!/^file:/i.test(url)) return url;
  return /^file:\/\//i.test(url) ? url : null;
}

/**
 * An animation: its link alone, since its video goes as a file where a file can
 * go (the Mac app). Links, posts, videos and images: their title and link as two
 * plain lines, the note after. Never code, fonts, colours or a heading.
 */
function contentMarkdown(save: Save): string[] {
  const link = contentLink(save);
  if (save.kind === 'motion') return link ? [link] : [];
  const lines = [save.title];
  if (link) lines.push(link);
  if (save.note?.trim()) lines.push(`Note: ${save.note}`);
  return lines;
}

export function copyForAI(save: Save, options: CopyForAIOptions = {}): string {
  if (isContentKind(save.kind)) {
    const lines = contentMarkdown(save);
    return lines.length ? `${lines.join('\n')}\n` : '';
  }
  if (save.kind === 'note') return noteMarkdown(save, options);
  if (save.kind === 'book') return `${bookMarkdown(save, options).join('\n')}\n`;
  if (save.kind === 'prompt') return `${promptMarkdown(save, options).join('\n')}\n`;
  if (save.kind === 'code') return `${codeMarkdown(save, options).join('\n')}\n`;
  if (save.kind === 'board') return `${boardMarkdown(save, options).join('\n')}\n`;
  const lines: string[] = [`## ${save.title} (${save.kind})`, `Source: ${save.source.url}`];
  if (save.fonts?.length) {
    const fonts = save.fonts.flatMap((f) => (f.weights?.length ? f.weights.map((w) => `${f.family} ${w}`) : [f.family]));
    lines.push(`Fonts: ${fonts.join(', ')}`);
  }
  if (save.colours?.length) lines.push(`Colours: ${save.colours.map((c) => c.hex.toUpperCase()).join(', ')}`);
  if (save.note) lines.push(`Note: ${save.note}`);
  if (options.code !== false) {
    if (options.html) lines.push(fence('html', options.html));
    if (options.css) lines.push(fence('css', options.css));
  }
  const screenshot = options.screenshot ?? Boolean(save.files?.screenshot);
  if (screenshot) lines.push('Screenshot: attached');
  return `${lines.join('\n')}\n`;
}
