// Folder rules from docs/spec.md section 1.
//
//   spaces/<space folder>/<yyyy-mm-dd>-<slug>-<ID>/save.json
//
// Save folder names start with the date and a slug, then the whole id in
// upper case, so they sort well in Finder. The same rules as the Mac app
// (apps/mac/Sources/CreativeVaultCore/Services/FolderNames.swift).

import { CODE_LANGUAGES, extensionFor } from './code';
import type { Save } from './types';

const MAX_SLUG = 48;
const MAX_ID = 32;

/**
 * Lower case ASCII letters and digits joined by single hyphens. Accents are
 * dropped ("Café Über" is "cafe-uber"), anything else is a separator, and a
 * long slug is cut at the limit with no hyphen left at the end.
 */
export function slugify(text: string, max: number = MAX_SLUG): string {
  const folded = text.normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  let slug = '';
  let separated = true;
  for (const ch of folded) {
    if (/^[a-z0-9]$/.test(ch)) {
      slug += ch;
      separated = false;
    } else if (!separated) {
      slug += '-';
      separated = true;
    }
  }
  slug = slug.replace(/-+$/, '');
  return slug.length > max ? slug.slice(0, max).replace(/-+$/, '') : slug;
}

/** yyyy-mm-dd in the local time zone of the date given. */
export function localDate(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function saveFolderName(input: { title: string; id: string; createdAt: Date }): string {
  const slug = slugify(input.title) || 'save';
  return `${localDate(input.createdAt)}-${slug}-${slugify(input.id, MAX_ID).toUpperCase()}`;
}

/** Space folder name from a space name, for example "Web pages" to "web-pages". */
export function spaceFolderName(name: string): string {
  return slugify(name) || 'space';
}

export const LIBRARY_FILES = {
  library: 'library.json',
  spaces: 'spaces',
  space: 'space.json',
  save: 'save.json',
  preview: 'preview.webp',
  screenshot: 'screenshot.png',
  html: 'code/index.html',
  css: 'code/styles.css',
  promptText: 'prompt.txt',
  promptMarkdown: 'prompt.md',
  snippet: 'code/snippet',
  results: 'results',
  board: 'board',
  cover: 'preview.jpg',
  note: 'note.md',
  highlights: 'highlights.md',
  bookCover: 'cover.jpg',
} as const;

/**
 * The name a new text gets when the store writes it or renames it (a format
 * or language change): prompt.txt, prompt.md, code/snippet.<ext>, note.md, highlights.md. Null for a
 * kind without text. Never used to read: readers open files.text (locateText).
 */
export function textPath(save: Pick<Save, 'kind' | 'prompt' | 'code'>): string | null {
  if (save.kind === 'prompt') return save.prompt?.format === 'markdown' ? LIBRARY_FILES.promptMarkdown : LIBRARY_FILES.promptText;
  if (save.kind === 'code') return `${LIBRARY_FILES.snippet}.${extensionFor(save.code?.language)}`;
  if (save.kind === 'note') return LIBRARY_FILES.note;
  if (save.kind === 'book') return LIBRARY_FILES.highlights;
  return null;
}

/**
 * Where a save's text is: files.text when that file is there; else
 * prompt.md, then prompt.txt, then note.md, then highlights.md, then the snippet in code/ (its language's
 * extension first, then any in the language table), so a save stopped halfway
 * through a rename still opens. Null when none is there.
 */
export function locateText(save: Pick<Save, 'files' | 'code'>, exists: (path: string) => boolean): string | null {
  const named = save.files?.text;
  if (named && exists(named)) return named;
  const snippets = [extensionFor(save.code?.language), ...CODE_LANGUAGES.map((l) => l.ext)].map((ext) => `${LIBRARY_FILES.snippet}.${ext}`);
  for (const path of new Set([LIBRARY_FILES.promptMarkdown, LIBRARY_FILES.promptText, LIBRARY_FILES.note, LIBRARY_FILES.highlights, ...snippets])) if (exists(path)) return path;
  return null;
}
