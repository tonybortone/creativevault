// What each MCP tool returns, as MCP content: text the AI reads and pictures
// it sees. Kept apart from the server so tests call them directly.

import { readFileSync, statSync } from 'node:fs';
import { extname, join } from 'node:path';
import { copyForAI, locateText, SAVE_KINDS } from '@creativevault/core';
import type { Entry, Library } from './library';
import { mainSite } from './site';

export type Content = { type: 'text'; text: string } | { type: 'image'; data: string; mimeType: string };

const MIME: Record<string, string> = { '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.gif': 'image/gif', '.webp': 'image/webp' };

export const LIMITS = {
  /** Claude takes a picture up to 5 MB once base64 encoded, so a larger file is left out and named instead. */
  pictureBytes: 3_500_000,
  /** Saves per get_space call. Each brings its text and one picture. */
  page: 8,
  pageMax: 25,
  /** Characters of each code or text file: in get_space, and in get_save. */
  spaceCode: 12_000,
  saveCode: 200_000,
  search: 30,
} as const;

const text = (value: string): Content => ({ type: 'text', text: value });
const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;

function picture(library: Library, entry: Entry, path: string): Content | null {
  const full = library.file(entry, path);
  const mimeType = full ? MIME[extname(full).toLowerCase()] : undefined;
  if (!full || !mimeType) return null;
  try {
    if (statSync(full).size > LIMITS.pictureBytes) return null;
    return { type: 'image', data: readFileSync(full).toString('base64'), mimeType };
  } catch {
    return null;
  }
}

/** The save's pictures, best first: the element alone, the original image, the full capture, a prompt's results, a board's pictures. */
function pictures(library: Library, entry: Entry, max: number): Content[] {
  const f = entry.save.files ?? {};
  const board = entry.save.board?.items?.map((i) => i.file) ?? library.list(entry, 'board');
  const paths = [f.preview, f.image, f.screenshot, ...(f.results ?? []), ...board].filter((p): p is string => Boolean(p));
  const found: Content[] = [];
  for (const path of new Set(paths)) {
    if (found.length >= max) break;
    const c = picture(library, entry, path);
    if (c) found.push(c);
  }
  return found;
}

/** What Copy for AI leaves out but an AI taking inspiration needs: size, motion, colour roles, font use. */
function details(entry: Entry): string[] {
  const s = entry.save;
  const lines: string[] = [];
  if (s.box?.width && s.box.height) lines.push(`Size: ${Math.round(s.box.width)} × ${Math.round(s.box.height)} px`);
  const m = s.motion;
  if (m) {
    const parts = [
      m.duration != null ? `${m.duration} ms` : '',
      m.easing ? `easing ${m.easing}` : '',
      m.delay ? `delay ${m.delay}` : '',
      m.properties?.length ? `animates ${m.properties.join(', ')}` : '',
      m.trigger ? `on ${m.trigger}` : '',
    ].filter(Boolean);
    if (parts.length) lines.push(`Motion: ${parts.join(', ')}`);
  }
  const roles = (s.colours ?? []).filter((c) => c.role || c.name);
  if (roles.length) lines.push(`Colour roles: ${roles.map((c) => `${c.hex.toUpperCase()} ${[c.name, c.role].filter(Boolean).join(', ')}`).join('; ')}`);
  const usage = (s.fonts ?? []).filter((f) => f.usage);
  if (usage.length) lines.push(`Font use: ${usage.map((f) => `${f.family} for ${f.usage}`).join('; ')}`);
  return lines;
}

/** One save as the AI gets it: Copy for AI text, the details, where its files are, then its pictures. */
export function describe(library: Library, entry: Entry, options: { code: boolean; codeMax: number; pictures: number }): Content[] {
  const s = entry.save;
  const f = s.files ?? {};
  const cut: string[] = [];
  const read = (path: string | undefined) => {
    const got = path ? library.text(entry, path, options.codeMax) : null;
    if (got?.cut) cut.push(join(entry.dir, path!));
    return got?.text;
  };
  const html = options.code ? read(f.html) : undefined;
  const css = options.code ? read(f.css) : undefined;
  const textFile = locateText(s, (p) => library.file(entry, p) !== null) ?? undefined;
  const body = read(textFile);
  const pics = pictures(library, entry, options.pictures);

  const lines = [copyForAI(s, { html, css, code: options.code, text: body, screenshot: pics.length > 0 }).trimEnd()];
  if (!lines[0]) lines[0] = `## ${s.title} (${s.kind})`;
  lines.push(...details(entry));
  if (cut.length) lines.push(`Cut to ${options.codeMax} characters. Full file: ${cut.join(', ')}`);
  lines.push(`Id: ${s.id}`, `Folder: ${entry.dir}`);
  const files = [f.html, f.css, f.text, f.video, ...(f.fonts ?? [])].filter((p): p is string => Boolean(p) && library.file(entry, p!) !== null);
  if (files.length) lines.push(`Files: ${files.join(', ')}`);
  return [text(lines.join('\n')), ...pics];
}

function top(counts: Map<string, number>, max: number): string {
  return [...counts]
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .slice(0, max)
    .map(([k, n]) => `${k} (${n})`)
    .join(', ');
}

/** What the whole space has in common: kinds, palette, fonts, motion and sites, counted by save. */
function overview(name: string, entries: Entry[]): string {
  const kinds = new Map<string, number>();
  const colours = new Map<string, number>();
  const fonts = new Map<string, number>();
  const easings = new Map<string, number>();
  const sites = new Map<string, number>();
  const durations: number[] = [];
  const add = (map: Map<string, number>, key: string) => map.set(key, (map.get(key) ?? 0) + 1);
  for (const { save: s } of entries) {
    add(kinds, s.kind);
    new Set((s.colours ?? []).map((c) => c.hex.toUpperCase())).forEach((hex) => add(colours, hex));
    new Set((s.fonts ?? []).map((f) => f.family)).forEach((family) => add(fonts, family));
    if (s.motion?.easing) add(easings, s.motion.easing);
    if (s.motion?.duration != null) durations.push(s.motion.duration);
    if (s.source?.domain) add(sites, mainSite(s.source.domain));
  }
  const lines = [`# Space: ${name}`, `${plural(entries.length, 'save')}: ${top(kinds, SAVE_KINDS.length)}`];
  if (colours.size) lines.push(`Palette across the space, by how many saves use it: ${top(colours, 16)}`);
  if (fonts.size) lines.push(`Fonts across the space: ${top(fonts, 12)}`);
  if (easings.size) lines.push(`Easings: ${top(easings, 8)}`);
  if (durations.length) lines.push(`Durations: ${Math.min(...durations)} to ${Math.max(...durations)} ms`);
  if (sites.size) lines.push(`Sites: ${top(sites, 12)}`);
  return lines.join('\n');
}

export function listSpaces(library: Library): Content[] {
  const spaces = library.spaces();
  if (!spaces.length) return [text('The library has no spaces yet.')];
  return [text(spaces.map((s) => `- ${s.name} (folder ${s.folder}): ${plural(s.saves, 'save')}`).join('\n'))];
}

export function listSites(library: Library): Content[] {
  const sites = new Map<string, number>();
  for (const { save } of library.saves()) {
    if (save.source?.domain) sites.set(mainSite(save.source.domain), (sites.get(mainSite(save.source.domain)) ?? 0) + 1);
  }
  if (!sites.size) return [text('No saves have a website yet.')];
  return [text([...sites].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).map(([site, n]) => `- ${site}: ${plural(n, 'save')}`).join('\n'))];
}

export interface SearchInput {
  query: string;
  kind?: string;
  space?: string;
  site?: string;
  limit?: number;
}

export function searchSaves(library: Library, input: SearchInput): Content[] {
  const space = input.space ? library.findSpace(input.space) : undefined;
  if (input.space && !space) return [text(`No space called "${input.space}". Call list_spaces to see them.`)];
  const site = input.site ? mainSite(input.site) : undefined;
  const words = input.query.toLowerCase().split(/\s+/).filter(Boolean);
  const matches = library.saves(space ?? undefined).filter(({ save: s }) => {
    if (input.kind && s.kind !== input.kind) return false;
    if (site && (!s.source?.domain || mainSite(s.source.domain) !== site)) return false;
    const hay = [s.title, s.note, s.kind, s.source?.url, s.source?.pageTitle, s.source?.domain, ...(s.fonts ?? []).map((f) => f.family), ...(s.colours ?? []).map((c) => c.hex)]
      .filter(Boolean)
      .join(' ')
      .toLowerCase();
    return words.every((w) => hay.includes(w));
  });
  if (!matches.length) return [text('No saves match.')];
  const limit = Math.min(input.limit ?? LIMITS.search, 100);
  const lines = matches.slice(0, limit).map(({ save: s, space }) => `- ${s.title} (${s.kind}) · id ${s.id} · space ${space}${s.source?.url ? ` · ${s.source.url}` : ''}`);
  const more = matches.length > limit ? `\n${matches.length - limit} more; narrow the search or raise limit.` : '';
  return [text(`${plural(matches.length, 'save')} match. Call get_save with an id for its code and picture.\n${lines.join('\n')}${more}`)];
}

export function getSave(library: Library, id: string): Content[] {
  const entry = library.find(id);
  if (!entry) return [text(`No save with id ${id}. Call search_saves to find one.`)];
  return describe(library, entry, { code: true, codeMax: LIMITS.saveCode, pictures: 4 });
}

export interface SpaceInput {
  space: string;
  offset?: number;
  limit?: number;
  code?: boolean;
  pictures?: boolean;
}

export function getSpace(library: Library, input: SpaceInput): Content[] {
  const folder = library.findSpace(input.space);
  if (!folder) return [text(`No space called "${input.space}". Call list_spaces to see them.`)];
  const name = library.spaces().find((s) => s.folder === folder)?.name ?? folder;
  const entries = library.saves(folder);
  const offset = Math.max(0, Math.floor(input.offset ?? 0));
  const limit = Math.min(Math.max(1, Math.floor(input.limit ?? LIMITS.page)), LIMITS.pageMax);
  const page = entries.slice(offset, offset + limit);
  const end = offset + page.length;

  const head: string[] = [];
  if (offset === 0) head.push(overview(name, entries));
  if (!entries.length) head.push('The space is empty.');
  else if (!page.length) head.push(`The space has ${plural(entries.length, 'save')}; offset ${offset} is past the end.`);
  else {
    head.push(`Saves ${offset + 1} to ${end} of ${entries.length}, newest first.`);
    head.push(end < entries.length ? `Call get_space again with offset ${end} for the next ones, until you have seen them all.` : 'That is every save in the space.');
  }
  const content: Content[] = [text(head.join('\n\n'))];
  for (const entry of page) {
    content.push(...describe(library, entry, { code: input.code !== false, codeMax: LIMITS.spaceCode, pictures: input.pictures === false ? 0 : 1 }));
  }
  return content;
}
