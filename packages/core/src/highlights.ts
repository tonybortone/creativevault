// highlights.md, the highlights of a book (docs/spec.md, section 1). The Mac app's
// HighlightsMarkdown.swift reads and writes the same text, and
// schema/fixtures/highlights-markdown.json holds the cases both must agree on.

import type { Highlight } from './types';

/** Between the parts of a details line: Page 27 · Location 401 · Added 2026-11-25. */
export const DETAILS_SEPARATOR = ' · ';
const DAY = /^\d{4}-\d{2}-\d{2}$/;

/** Page, location and date from a details line, or null when the line is not one. */
function parseDetails(line: string): Pick<Highlight, 'page' | 'location' | 'added'> | null {
  const found: Pick<Highlight, 'page' | 'location' | 'added'> = {};
  for (const part of line.split(DETAILS_SEPARATOR)) {
    const value = (prefix: string) => (part.startsWith(prefix) ? part.slice(prefix.length).trim() : null);
    const page = value('Page ');
    const location = value('Location ');
    const added = value('Added ');
    if (page && found.page === undefined) found.page = page;
    else if (location && found.location === undefined) found.location = location;
    else if (added && DAY.test(added) && found.added === undefined) found.added = added;
    else return null;
  }
  return found;
}

/** Every highlight of a highlights.md, in order. Never throws: what it cannot place is kept as text. */
export function parseHighlights(markdown: string): Highlight[] {
  const lines = markdown.replace(/^\ufeff/, '').replace(/\r\n?/g, '\n').split('\n');
  const blocks: string[][] = [];
  let block: string[] = [];
  for (const line of lines) {
    if (line.trim() === '') {
      if (block.length) blocks.push(block);
      block = [];
    } else block.push(line);
  }
  if (block.length) blocks.push(block);
  if (blocks[0]?.[0]?.startsWith('# ')) blocks.shift();

  const result: Highlight[] = [];
  for (const lines of blocks) {
    let passage: string[] = [];
    let note: string[] = [];
    let details: Pick<Highlight, 'page' | 'location' | 'added'> | null = null;
    // 0: the passage, 1: after the details, 2: in the note.
    let phase = 0;
    // A line with no quote mark is the passage only while no line had one.
    let quoted = false;
    const flush = () => {
      const text = passage.join('\n').trim();
      const own = note.join('\n').trim();
      if (text || own) {
        const highlight: Highlight = { text };
        if (own) highlight.note = own;
        if (details?.page) highlight.page = details.page;
        if (details?.location) highlight.location = details.location;
        if (details?.added) highlight.added = details.added;
        result.push(highlight);
      }
      passage = [];
      note = [];
      details = null;
      phase = 0;
      quoted = false;
    };
    for (const line of lines) {
      if (line.startsWith('>')) {
        // A quote after the details or the note starts the next highlight.
        if (phase > 0) flush();
        const rest = line.slice(1);
        passage.push(rest.startsWith(' ') ? rest.slice(1) : rest);
        quoted = true;
      } else if (phase < 2 && details === null && parseDetails(line)) {
        details = parseDetails(line);
        phase = 1;
      } else if (line.startsWith('Note:')) {
        const rest = line.slice(5);
        note.push(rest.startsWith(' ') ? rest.slice(1) : rest);
        phase = 2;
      } else if (phase === 0 && !quoted) {
        passage.push(line);
      } else {
        note.push(line);
        phase = 2;
      }
    }
    flush();
  }
  return result;
}

/** One line, with no separator dot and no line break, for a details line. */
function detail(value: string): string {
  return value.replace(/[·\r\n]+/g, ' ').replace(/ {2,}/g, ' ').trim();
}

/** highlights.md for a book: the header, then each highlight, LF line ends, ending with one. */
export function renderHighlights(title: string, authors: string[], highlights: Highlight[]): string {
  const blocks: string[][] = [];
  const header = [`# ${title.replace(/\s*[\r\n]+\s*/g, ' ').trim()}`];
  if (authors.length) header.push(authors.map((a) => a.replace(/[\r\n]+/g, ' ').trim()).join(', '));
  blocks.push(header);
  for (const h of highlights) {
    const lines: string[] = [];
    const text = h.text.replace(/\r\n?/g, '\n').trim();
    if (text) for (const line of text.split('\n')) lines.push(line ? `> ${line}` : '>');
    const parts: string[] = [];
    if (h.page && detail(h.page)) parts.push(`Page ${detail(h.page)}`);
    if (h.location && detail(h.location)) parts.push(`Location ${detail(h.location)}`);
    if (h.added && DAY.test(h.added)) parts.push(`Added ${h.added}`);
    if (parts.length) lines.push(parts.join(DETAILS_SEPARATOR));
    const note = (h.note ?? '').replace(/\r\n?/g, '\n').trim();
    if (note) for (const line of note.split('\n')) lines.push(`Note: ${line}`.trimEnd());
    if (lines.length) blocks.push(lines);
  }
  return `${blocks.map((b) => b.join('\n')).join('\n\n')}\n`;
}

/** The highlights part of a highlights.md: everything after its header block, trimmed. */
export function highlightsBody(markdown: string): string {
  const lines = markdown.replace(/^\ufeff/, '').replace(/\r\n?/g, '\n').split('\n');
  let start = 0;
  while (start < lines.length && (lines[start] ?? '').trim() === '') start++;
  if (lines[start]?.startsWith('# ')) {
    while (start < lines.length && (lines[start] ?? '').trim() !== '') start++;
  }
  return lines.slice(start).join('\n').trim();
}
