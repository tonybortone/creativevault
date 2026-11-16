// Prompt saves: the tools a prompt was written for, its variables, a skill's
// front matter and its title (save-kinds 1.5.1, 1.5.3, 1.5.4). The Mac app
// holds the same rules in PromptTool.swift and PromptText.swift; both read the
// cases in schema/fixtures/prompt-variables.json, front-matter.json and
// text-titles.json.

import type { Save, SaveSkill } from './types';

// Tool names label where a prompt was written. They promise no connection to
// any of these tools. The unit test that keeps such names out of the shipped
// source skips the block between the two markers, and checks it holds only
// rows of { id, name, domains }.
// prompt-tools:start
export const PROMPT_TOOLS = [
  { id: 'midjourney', name: 'Midjourney', domains: ['midjourney.com'] },
  { id: 'kling', name: 'Kling', domains: ['klingai.com'] },
  { id: 'veo', name: 'Veo', domains: ['labs.google'] },
  { id: 'runway', name: 'Runway', domains: ['runwayml.com'] },
  { id: 'sora', name: 'Sora', domains: ['sora.com', 'sora.chatgpt.com'] },
  { id: 'claude', name: 'Claude', domains: ['claude.ai'] },
  { id: 'chatgpt', name: 'ChatGPT', domains: ['chatgpt.com', 'chat.openai.com'] },
  { id: 'other', name: 'Other', domains: [] },
] as const;
// prompt-tools:end

export type ToolId = (typeof PROMPT_TOOLS)[number]['id'];

/** The tool a page's domain belongs to (the domain or any subdomain), the most specific one. Never other. */
export function toolForDomain(domain: string): ToolId | null {
  const d = domain.trim().toLowerCase().replace(/^www\./, '');
  let best: { id: ToolId; length: number } | null = null;
  for (const tool of PROMPT_TOOLS) {
    for (const known of tool.domains as readonly string[]) {
      if ((d === known || d.endsWith(`.${known}`)) && (!best || known.length > best.length)) best = { id: tool.id, length: known.length };
    }
  }
  return best?.id ?? null;
}

/** The tool a prompt shows: its name from the table, else toolName, else the raw id with a capital. Null with no tool. */
export function toolName(save: Pick<Save, 'prompt'>): string | null {
  const tool = save.prompt?.tool;
  const own = save.prompt?.toolName?.trim();
  if (!tool) return own || null;
  const known = PROMPT_TOOLS.find((t) => t.id === tool && t.id !== 'other');
  if (known) return known.name;
  if (own) return own;
  return tool === 'other' ? null : tool.charAt(0).toUpperCase() + tool.slice(1);
}

export type PromptFormat = 'text' | 'markdown';

export interface PromptVariable {
  /** Lower case, inner spaces collapsed: the same for {Subject} and {{subject}}. */
  key: string;
  /** The first spelling, inner spaces collapsed. */
  name: string;
  /** How many times it appears. */
  count: number;
}

export const MAX_PROMPT_VARIABLES = 40;

const INLINE_CODE = /(?<!`)(`+)(?!`)[\s\S]*?(?<!`)\1(?!`)/g;

/**
 * Where code is in a Markdown text, as [start, end) offsets: fenced blocks
 * (``` or ~~~, three or more, indented up to three spaces, to a closing fence
 * of the same character at least as long, or to the end) and inline code
 * spans outside them. Variables and headings there do not count.
 */
export function codeRanges(text: string): [number, number][] {
  const ranges: [number, number][] = [];
  const outside: [number, number][] = [];
  let open: { start: number; fence: string; length: number } | null = null;
  let outsideStart = 0;
  let lineStart = 0;
  while (lineStart < text.length) {
    const newline = text.indexOf('\n', lineStart);
    const lineEnd = newline < 0 ? text.length : newline;
    const next = newline < 0 ? text.length : newline + 1;
    const line = text.slice(lineStart, lineEnd);
    const indent = /^ */.exec(line)![0].length;
    const rest = line.slice(indent);
    const first = rest[0];
    if (indent <= 3 && (first === '`' || first === '~')) {
      const run = /^(`+|~+)/.exec(rest)![0].length;
      if (open) {
        if (first === open.fence && run >= open.length && rest.slice(run).trim() === '') {
          ranges.push([open.start, next]);
          open = null;
          outsideStart = next;
        }
      } else if (run >= 3) {
        outside.push([outsideStart, lineStart]);
        open = { start: lineStart, fence: first, length: run };
      }
    }
    lineStart = next;
  }
  if (open) ranges.push([open.start, text.length]);
  else outside.push([outsideStart, text.length]);
  for (const [from, to] of outside) {
    if (to <= from) continue;
    for (const m of text.slice(from, to).matchAll(INLINE_CODE)) ranges.push([from + m.index!, from + m.index! + m[0].length]);
  }
  return ranges.sort((x, y) => x[0] - y[0]);
}

const VARIABLE = /(?<!\{)\{\{([^{}\n]*)\}\}(?!\})|(?<!\{)\{([^{}\n]*)\}(?!\})/g;
const NAME = /^\p{L}[\p{L}\p{N} _-]{0,39}$/u;

interface Found {
  start: number;
  end: number;
  key: string;
  name: string;
}

function findVariables(text: string, format: PromptFormat): Found[] {
  const skipped = format === 'markdown' ? codeRanges(text) : [];
  const found: Found[] = [];
  for (const m of text.matchAll(VARIABLE)) {
    const start = m.index!;
    const end = start + m[0].length;
    if (skipped.some(([from, to]) => start < to && from < end)) continue;
    const trimmed = (m[1] ?? m[2] ?? '').trim();
    if (!NAME.test(trimmed)) continue;
    const name = trimmed.split(/[ \t]+/).join(' ');
    found.push({ start, end, key: name.toLowerCase(), name });
  }
  return found;
}

/** The variables of a prompt, in the order they first appear, at most 40. */
export function promptVariables(text: string, format: PromptFormat = 'text'): PromptVariable[] {
  const out = new Map<string, PromptVariable>();
  for (const f of findVariables(text, format)) {
    const known = out.get(f.key);
    if (known) known.count++;
    else if (out.size < MAX_PROMPT_VARIABLES) out.set(f.key, { key: f.key, name: f.name, count: 1 });
  }
  return [...out.values()];
}

/**
 * The text with each variable filled in, both brace styles. A missing or
 * empty value leaves that variable as written, braces and all. Values are
 * looked up by key (lower case).
 */
export function fillPrompt(text: string, format: PromptFormat, values: Record<string, string>): string {
  const keys = new Set(promptVariables(text, format).map((v) => v.key));
  const lookup = new Map(Object.entries(values).map(([k, v]) => [k.trim().replace(/\s+/g, ' ').toLowerCase(), v]));
  let out = '';
  let at = 0;
  for (const f of findVariables(text, format)) {
    const value = keys.has(f.key) ? lookup.get(f.key) : undefined;
    if (!value) continue;
    out += text.slice(at, f.start) + value;
    at = f.end;
  }
  return out + text.slice(at);
}

/** Cut to at most `max` code points, the length JSON Schema counts. */
const cutCodePoints = (s: string, max: number) => Array.from(s).slice(0, max).join('');

/**
 * The keys of a front matter block (the text starts with a --- line, up to
 * the next --- line). Plain values lose their quotes; > and | blocks are
 * folded or kept; lists and nested maps are skipped. Null without one.
 */
export function readFrontMatter(text: string): Record<string, string> | null {
  const lines = text.replace(/^﻿/, '').replace(/\r\n?/g, '\n').split('\n');
  if (lines[0]?.trim() !== '---') return null;
  const close = lines.findIndex((l, i) => i > 0 && l.trim() === '---');
  if (close < 0) return null;
  const body = lines.slice(1, close);
  const out: Record<string, string> = {};
  let i = 0;
  const indent = (l: string) => l.length - l.trimStart().length;
  while (i < body.length) {
    const line = body[i]!;
    const m = /^([A-Za-z0-9_-]+):(?:\s+(.*))?$/.exec(line);
    i++;
    if (!m) continue;
    const key = m[1]!;
    const value = (m[2] ?? '').trim();
    const block = /^([>|])(-?)$/.exec(value);
    if (block) {
      const taken: string[] = [];
      while (i < body.length && (body[i]!.trim() === '' || indent(body[i]!) > 0)) taken.push(body[i++]!);
      while (taken.length && taken[taken.length - 1]!.trim() === '') taken.pop();
      const shared = Math.min(...taken.filter((l) => l.trim()).map(indent), Infinity);
      const plain = taken.map((l) => (l.trim() ? l.slice(shared) : ''));
      out[key] = block[1] === '|' ? plain.join('\n') : plain.reduce((acc, l) => (l === '' ? `${acc}\n` : acc === '' || acc.endsWith('\n') ? acc + l : `${acc} ${l}`), '');
      continue;
    }
    if (value === '') {
      // A list or a nested map: skip its lines.
      while (i < body.length && (body[i]!.trim() === '' || indent(body[i]!) > 0 || /^\s*-/.test(body[i]!))) i++;
      continue;
    }
    if (/^[[{&*!]/.test(value)) continue;
    out[key] = /^(["']).*\1$/.test(value) ? value.slice(1, -1) : value;
  }
  return out;
}

/** The skill a prompt's front matter names: name and description both there and not empty, cut to the schema limits. */
export function promptSkill(text: string): SaveSkill | null {
  const fm = readFrontMatter(text);
  const name = fm?.name?.trim();
  const description = fm?.description?.trim();
  if (!name || !description) return null;
  return { name: cutCodePoints(name, 100), description: cutCodePoints(description, 1024) };
}

const TITLE_LIMIT = 60;

/** Whole characters as people see them, so a joined emoji is never split. */
function graphemes(text: string): string[] {
  if (typeof Intl !== 'undefined' && 'Segmenter' in Intl) {
    return Array.from(new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text), (s) => s.segment);
  }
  return Array.from(text);
}

/** Collapses runs of white space to one space and trims. */
const collapseWhite = (text: string) => text.split(/\s+/).filter(Boolean).join(' ');

/**
 * At most 60 code points: cut on the last space within the first 61 (so a
 * word that ends at 60 stays whole); with no space, at 60 code points moved
 * back so a character made of several is never split. Both end in an ellipsis.
 */
export function cutTitle(text: string): string {
  const scalars = Array.from(text);
  if (scalars.length <= TITLE_LIMIT) return text;
  const space = scalars.slice(0, TITLE_LIMIT + 1).lastIndexOf(' ');
  if (space > 0) {
    const kept = scalars.slice(0, space).join('').trim();
    if (kept) return `${kept}…`;
  }
  let cut = '';
  let used = 0;
  for (const g of graphemes(text)) {
    const n = Array.from(g).length;
    if (used + n > TITLE_LIMIT) break;
    cut += g;
    used += n;
  }
  return `${cut}…`;
}

const LEADING_MARKERS = /^(?:#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+)+/;
const INLINE_MARKERS = /\*\*|__|~~|`|\*/g;

/** A line without Markdown markers (repeated leading ones, and **, __, ~~, ` and *), white space collapsed. */
function cleanLine(line: string): string {
  return collapseWhite(line.trim().replace(LEADING_MARKERS, '').replace(INLINE_MARKERS, ''));
}

/**
 * A prompt's title: the skill name; else, in Markdown, the first # heading
 * outside code; else the first line that is not empty, without a leading
 * /imagine prompt: and Markdown markers. Never empty.
 */
export function promptTitle(text: string, format: PromptFormat = 'text', skill?: SaveSkill | null): string {
  if (skill?.name?.trim()) return cutTitle(collapseWhite(skill.name));
  let body = text.replace(/\r\n?/g, '\n');
  // The front matter is not the title.
  if (readFrontMatter(body)) {
    const lines = body.split('\n');
    const close = lines.findIndex((l, i) => i > 0 && l.trim() === '---');
    if (close > 0) body = lines.slice(close + 1).join('\n');
  }
  if (format === 'markdown') {
    const code = codeRanges(body);
    let at = 0;
    for (const line of body.split('\n')) {
      const start = at;
      at += line.length + 1;
      const trimmed = line.replace(/^ +/, '');
      if (!trimmed.startsWith('# ') || code.some(([from, to]) => start >= from && start < to)) continue;
      const heading = cleanLine(trimmed.slice(2));
      if (heading) return cutTitle(heading);
    }
  }
  for (const line of body.split('\n')) {
    let cleaned = line.trim();
    if (cleaned.toLowerCase().startsWith('/imagine prompt:')) cleaned = cleaned.slice('/imagine prompt:'.length);
    cleaned = cleanLine(cleaned);
    if (cleaned) return cutTitle(cleaned);
  }
  return 'Untitled prompt';
}
