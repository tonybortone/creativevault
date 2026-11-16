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

/** The text with fenced blocks and inline code spans blanked out (same length), for Markdown prompts. */
function outsideCode(text: string, format: PromptFormat): string {
  if (format !== 'markdown') return text;
  const blank = (s: string) => s.replace(/[^\n]/g, ' ');
  let out = text.replace(/(^|\n)(```|~~~)[^\n]*\n[\s\S]*?(\n\2[^\n]*(?=\n|$)|$)/g, (m) => blank(m));
  out = out.replace(/(`+)[^`\n][\s\S]*?\1/g, (m) => blank(m));
  return out;
}

const VARIABLE = /\{\{([^{}\n]*)\}\}|(?<!\{)\{([^{}\n]*)\}(?!\})/g;
const NAME = /^\p{L}[\p{L}\p{N} _-]{0,39}$/u;

interface Found {
  start: number;
  end: number;
  key: string;
  name: string;
}

function findVariables(text: string, format: PromptFormat): Found[] {
  const scan = outsideCode(text, format);
  const found: Found[] = [];
  for (const m of scan.matchAll(VARIABLE)) {
    const raw = (m[1] ?? m[2] ?? '').trim().replace(/\s+/g, ' ');
    if (!NAME.test(raw)) continue;
    found.push({ start: m.index!, end: m.index! + m[0].length, key: raw.toLowerCase(), name: raw });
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

/** At most 60 code points, cut on the last space when there is one, never inside a character, with an ellipsis. */
export function cutTitle(text: string): string {
  if (Array.from(text).length <= TITLE_LIMIT) return text;
  let cut = '';
  let used = 0;
  for (const g of graphemes(text)) {
    const n = Array.from(g).length;
    if (used + n > TITLE_LIMIT) break;
    cut += g;
    used += n;
  }
  const space = cut.lastIndexOf(' ');
  return `${(space > 0 ? cut.slice(0, space) : cut).trimEnd()}…`;
}

/**
 * A prompt's title: the skill name; else, in Markdown, the first # heading;
 * else the first line that is not empty, without a leading /imagine prompt:
 * and Markdown markers. Never empty.
 */
export function promptTitle(text: string, format: PromptFormat = 'text', skill?: SaveSkill | null): string {
  if (skill?.name?.trim()) return cutTitle(skill.name.trim().replace(/\s+/g, ' '));
  let lines = text.replace(/\r\n?/g, '\n').split('\n');
  // The front matter is not the title.
  if (lines[0]?.trim() === '---') {
    const close = lines.findIndex((l, i) => i > 0 && l.trim() === '---');
    if (close > 0) lines = lines.slice(close + 1);
  }
  const clean = (l: string) =>
    l
      .replace(/^\s*\/imagine\s+prompt:\s*/i, '')
      .replace(/^\s*(#{1,6}\s+|>\s*|[-*+]\s+)/, '')
      .replace(/\*\*|__|`/g, '')
      .replace(/\s+/g, ' ')
      .trim();
  let line: string | undefined;
  if (format === 'markdown') line = lines.find((l) => /^#\s+\S/.test(l));
  line ??= lines.find((l) => clean(l) !== '');
  const title = line ? clean(line) : '';
  return title ? cutTitle(title) : 'Untitled prompt';
}
