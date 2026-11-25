// Build and check save objects. validateSave mirrors schema/save.schema.json
// by hand so it runs anywhere (the extension cannot use code generating
// validators under the Manifest V3 content security policy). The unit tests
// check it agrees with a real JSON Schema validator.

import {
  SAVE_KINDS,
  SCHEMA_VERSION,
  type Save,
  type SaveBoard,
  type SaveBox,
  type SaveCode,
  type SaveColour,
  type SaveFiles,
  type SaveFont,
  type SaveKind,
  type SaveMotion,
  type SavePrompt,
} from './types';
import { scrubUrl } from './privacy';
import { ulid } from './ulid';

export const TITLE_MAX = 200;

// Limits of the prompt, code and board kinds (save-kinds 1.2, 1.3). Text in UTF 8 bytes.
export const PROMPT_TEXT_MAX = 1_000_000;
export const CODE_TEXT_MAX = 2_000_000;
export const MAX_RESULTS = 12;
export const MAX_BOARD_ITEMS = 60;
export const MAX_SETTINGS = 40;
export const MAX_VARIABLES = 40;
export const CAPTION_MAX = 500;

/** True when a prompt's text is over 1 MB or a code save's over 2 MB (UTF 8). Other kinds have no text. */
export function textTooLong(kind: SaveKind, text: string): boolean {
  const max = kind === 'prompt' ? PROMPT_TEXT_MAX : kind === 'code' ? CODE_TEXT_MAX : Infinity;
  if (text.length * 3 <= max) return false;
  return new TextEncoder().encode(text).length > max;
}

/** The box fields that place a part on screenshot.png (see SaveBox). */
export const BOX_PLACE = ['x', 'y', 'scrollX', 'scrollY', 'viewportWidth', 'viewportHeight'] as const;

export interface NewSave {
  kind: SaveKind;
  title: string;
  url: string;
  pageTitle?: string;
  space: string;
  now?: Date;
  id?: string;
  note?: string;
  files?: SaveFiles;
  box?: { width: number; height: number } & Partial<Record<(typeof BOX_PLACE)[number], number>>;
  colours?: SaveColour[];
  fonts?: SaveFont[];
  motion?: SaveMotion;
  prompt?: SavePrompt;
  code?: SaveCode;
  board?: SaveBoard;
}

/** Domain shown for pages opened from a file, the same text the app uses for imports. */
export const LOCAL_DOMAIN = 'This Mac';

/** source.domain for a save: never empty, "This Mac" for file: pages. */
export function sourceDomain(url: string): string {
  if (/^file:/i.test(url)) return LOCAL_DOMAIN;
  return domainOf(url) || LOCAL_DOMAIN;
}

export function domainOf(url: string): string {
  try {
    const host = new URL(url).hostname;
    return host.replace(/^www\./, '') || host;
  } catch {
    return '';
  }
}

/** Whole characters as people see them, so an emoji or a flag is never split. */
function graphemes(text: string): string[] {
  if (typeof Intl !== 'undefined' && 'Segmenter' in Intl) {
    return Array.from(new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text), (s) => s.segment);
  }
  return Array.from(text);
}

/** Length as JSON Schema counts it: Unicode code points, not UTF 16 units. */
const codePoints = (text: string) => Array.from(text).length;

/**
 * Collapses white space and trims to the schema limit on a word boundary.
 * Cuts between whole characters: a cut inside a surrogate pair leaves a lone
 * half that the Mac app's JSON reader refuses, which rejected the whole save.
 */
export function cleanTitle(title: string, fallback = 'Untitled'): string {
  const t = title.replace(/\s+/g, ' ').trim();
  if (!t) return fallback;
  if (codePoints(t) <= TITLE_MAX) return t;
  let cut = '';
  let used = 0;
  for (const g of graphemes(t)) {
    const n = codePoints(g);
    // Keep one code point for the ellipsis.
    if (used + n > TITLE_MAX - 1) break;
    cut += g;
    used += n;
  }
  const space = cut.lastIndexOf(' ');
  return `${(space > cut.length * 0.6 ? cut.slice(0, space) : cut).trimEnd()}…`;
}

function compact<T extends object>(obj: T): T {
  const out = {} as T;
  for (const [k, v] of Object.entries(obj)) {
    if (v === undefined) continue;
    if (Array.isArray(v) && v.length === 0) continue;
    if (v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length === 0) continue;
    (out as Record<string, unknown>)[k] = v;
  }
  return out;
}

export function createSave(input: NewSave): Save {
  const now = input.now ?? new Date();
  const save: Save = {
    schemaVersion: SCHEMA_VERSION,
    id: input.id ?? ulid(now.getTime()),
    kind: input.kind,
    title: cleanTitle(input.title, domainOf(input.url) || 'Untitled'),
    source: compact({
      // No tokens, signatures or OAuth fragments in a saved link.
      url: scrubUrl(input.url),
      domain: sourceDomain(input.url),
      pageTitle: input.pageTitle ? input.pageTitle.replace(/\s+/g, ' ').trim() || undefined : undefined,
    }),
    space: input.space,
    createdAt: now.toISOString(),
    starred: false,
  };
  if (input.note) save.note = input.note;
  if (input.files) {
    const files = compact(input.files);
    if (Object.keys(files).length) save.files = files;
  }
  if (input.box) {
    const box: SaveBox = { width: Math.round(input.box.width), height: Math.round(input.box.height) };
    // Where it was on screenshot.png: kept only when every value is there.
    if (BOX_PLACE.every((k) => Number.isFinite(input.box?.[k]))) for (const k of BOX_PLACE) box[k] = Math.round(input.box[k]!);
    save.box = box;
  }
  if (input.colours?.length) {
    save.colours = input.colours.map((c) =>
      compact({
        name: c.name,
        hex: c.hex.toUpperCase(),
        role: c.role,
        coverage: c.coverage === undefined ? undefined : Math.min(1, Math.max(0, c.coverage)),
      }),
    );
  }
  if (input.fonts?.length) {
    save.fonts = input.fonts.map((f) =>
      compact({ family: f.family, weights: f.weights?.map((w) => Math.round(w)), usage: f.usage }),
    );
  }
  if (input.motion) {
    const motion = compact(input.motion);
    if (Object.keys(motion).length) save.motion = motion;
  }
  if (input.prompt) {
    const p = input.prompt;
    const prompt = compact({
      ...p,
      settings: p.settings?.map((x) => ({ key: x.key, value: x.value })),
      variables: p.variables?.map((v) => compact({ name: v.name, default: v.default })),
      skill: p.skill ? compact({ ...p.skill }) : undefined,
    });
    if (Object.keys(prompt).length) save.prompt = prompt;
  }
  if (input.code) {
    const code = compact({ ...input.code });
    if (Object.keys(code).length) save.code = code;
  }
  if (input.board) {
    // A board with no pictures yet is still a board: board {} stays.
    save.board = compact({ ...input.board, items: input.board.items?.map((i) => compact({ ...i })) });
  }
  return save;
}

// Validation ---------------------------------------------------------------

export interface ValidationError {
  path: string;
  message: string;
}

const TOP_KEYS = new Set([
  'schemaVersion',
  'id',
  'kind',
  'title',
  'source',
  'space',
  'createdAt',
  'starred',
  'note',
  'files',
  'box',
  'colours',
  'fonts',
  'motion',
  'prompt',
  'code',
  'board',
  'book',
  'editedAt',
]);
const REQUIRED = ['schemaVersion', 'id', 'kind', 'title', 'source', 'space', 'createdAt'];
const HEX = /^#[0-9A-Fa-f]{6}$/;
// RFC 3339 date time, as JSON Schema "date-time".
const DATE_TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/i;

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);
const isString = (v: unknown): v is string => typeof v === 'string';
const isNumber = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const isWhole = (v: unknown, min: number): v is number => Number.isInteger(v) && (v as number) >= min;
/** Length as JSON Schema counts it: Unicode code points. */
const within = (v: unknown, min: number, max: number) => isString(v) && [...v].length >= min && [...v].length <= max;

/** Only the schemes a page can be saved from; never javascript: or data:. */
function isUri(value: string): boolean {
  try {
    return ['http:', 'https:', 'file:'].includes(new URL(value).protocol);
  } catch {
    return false;
  }
}

export function validateSave(value: unknown): ValidationError[] {
  const errors: ValidationError[] = [];
  const err = (path: string, message: string) => errors.push({ path, message });

  if (!isObject(value)) return [{ path: '', message: 'must be an object' }];
  for (const key of REQUIRED) if (!(key in value)) err(key, 'is required');
  for (const key of Object.keys(value)) if (!TOP_KEYS.has(key)) err(key, 'is not allowed');

  if ('schemaVersion' in value && value.schemaVersion !== SCHEMA_VERSION) err('schemaVersion', `must be ${SCHEMA_VERSION}`);
  if ('id' in value && !isString(value.id)) err('id', 'must be a string');
  if ('kind' in value && !(SAVE_KINDS as readonly unknown[]).includes(value.kind)) err('kind', 'is not a known kind');
  if ('title' in value) {
    if (!isString(value.title)) err('title', 'must be a string');
    else if ([...value.title].length > TITLE_MAX) err('title', `must be at most ${TITLE_MAX} characters`);
  }
  if ('space' in value && !isString(value.space)) err('space', 'must be a string');
  if ('createdAt' in value && !(isString(value.createdAt) && DATE_TIME.test(value.createdAt))) {
    err('createdAt', 'must be an ISO date time');
  }
  if ('editedAt' in value && !(isString(value.editedAt) && DATE_TIME.test(value.editedAt))) {
    err('editedAt', 'must be an ISO date time');
  }
  if ('starred' in value && typeof value.starred !== 'boolean') err('starred', 'must be true or false');
  if ('note' in value && !isString(value.note)) err('note', 'must be a string');

  if ('source' in value) {
    const s = value.source;
    if (!isObject(s)) err('source', 'must be an object');
    else {
      if (!isString(s.url) || !isUri(s.url)) err('source.url', 'must be a URL');
      if (!isString(s.domain)) err('source.domain', 'must be a string');
      else if (s.domain.length === 0) err('source.domain', 'must not be empty');
      for (const k of ['pageTitle', 'favicon'] as const) if (k in s && !isString(s[k])) err(`source.${k}`, 'must be a string');
    }
  }

  if ('files' in value) {
    const f = value.files;
    if (!isObject(f)) err('files', 'must be an object');
    else {
      for (const k of ['preview', 'screenshot', 'html', 'css', 'video', 'image', 'text'] as const) {
        if (k in f && !isString(f[k])) err(`files.${k}`, 'must be a string');
      }
      if ('fonts' in f && !(Array.isArray(f.fonts) && f.fonts.every(isString))) err('files.fonts', 'must be a list of strings');
      if ('results' in f && !(Array.isArray(f.results) && f.results.length <= MAX_RESULTS && f.results.every(isString))) {
        err('files.results', `must be a list of at most ${MAX_RESULTS} strings`);
      }
    }
  }

  if ('box' in value) {
    const b = value.box;
    if (!isObject(b)) err('box', 'must be an object');
    else for (const k of ['width', 'height', ...BOX_PLACE] as const) if (k in b && !isNumber(b[k])) err(`box.${k}`, 'must be a number');
  }

  if ('colours' in value) {
    const list = value.colours;
    if (!Array.isArray(list)) err('colours', 'must be a list');
    else
      list.forEach((c, i) => {
        const p = `colours.${i}`;
        if (!isObject(c)) return err(p, 'must be an object');
        if (!isString(c.hex) || !HEX.test(c.hex)) err(`${p}.hex`, 'must be #RRGGBB');
        for (const k of ['name', 'role'] as const) if (k in c && !isString(c[k])) err(`${p}.${k}`, 'must be a string');
        if ('coverage' in c && !(isNumber(c.coverage) && c.coverage >= 0 && c.coverage <= 1)) err(`${p}.coverage`, 'must be 0 to 1');
      });
  }

  if ('fonts' in value) {
    const list = value.fonts;
    if (!Array.isArray(list)) err('fonts', 'must be a list');
    else
      list.forEach((f, i) => {
        const p = `fonts.${i}`;
        if (!isObject(f)) return err(p, 'must be an object');
        if (!isString(f.family)) err(`${p}.family`, 'is required');
        if ('weights' in f && !(Array.isArray(f.weights) && f.weights.every((w) => Number.isInteger(w)))) {
          err(`${p}.weights`, 'must be a list of whole numbers');
        }
        if ('usage' in f && !isString(f.usage)) err(`${p}.usage`, 'must be a string');
      });
  }

  if ('motion' in value) {
    const m = value.motion;
    if (!isObject(m)) err('motion', 'must be an object');
    else {
      for (const k of ['video', 'easing', 'delay', 'trigger'] as const) if (k in m && !isString(m[k])) err(`motion.${k}`, 'must be a string');
      if ('duration' in m && !isNumber(m.duration)) err('motion.duration', 'must be a number');
      if ('properties' in m && !(Array.isArray(m.properties) && m.properties.every(isString))) {
        err('motion.properties', 'must be a list of strings');
      }
    }
  }

  if ('prompt' in value) validatePrompt(value.prompt, err);
  if ('code' in value) validateCode(value.code, err);
  if ('board' in value) validateBoard(value.board, err);
  if ('book' in value) validateBook(value.book, err);

  return errors;
}

type Report = (path: string, message: string) => void;

function validatePrompt(p: unknown, err: Report) {
  if (!isObject(p)) return err('prompt', 'must be an object');
  if ('tool' in p && !(isString(p.tool) && /^[a-z0-9]{1,32}$/.test(p.tool))) err('prompt.tool', 'must be 1 to 32 lower case letters or digits');
  if ('toolName' in p && !within(p.toolName, 1, 40)) err('prompt.toolName', 'must be 1 to 40 characters');
  if ('format' in p && p.format !== 'text' && p.format !== 'markdown') err('prompt.format', 'must be text or markdown');
  if ('settings' in p) {
    if (!Array.isArray(p.settings) || p.settings.length > MAX_SETTINGS) err('prompt.settings', `must be a list of at most ${MAX_SETTINGS}`);
    else
      p.settings.forEach((x, i) => {
        if (!isObject(x)) return err(`prompt.settings.${i}`, 'must be an object');
        if (!within(x.key, 1, 60)) err(`prompt.settings.${i}.key`, 'must be 1 to 60 characters');
        if (!within(x.value, 0, 4000)) err(`prompt.settings.${i}.value`, 'must be up to 4000 characters');
      });
  }
  if ('variables' in p) {
    if (!Array.isArray(p.variables) || p.variables.length > MAX_VARIABLES) err('prompt.variables', `must be a list of at most ${MAX_VARIABLES}`);
    else
      p.variables.forEach((v, i) => {
        if (!isObject(v)) return err(`prompt.variables.${i}`, 'must be an object');
        if (!within(v.name, 1, 40)) err(`prompt.variables.${i}.name`, 'must be 1 to 40 characters');
        if ('default' in v && !within(v.default, 0, 4000)) err(`prompt.variables.${i}.default`, 'must be up to 4000 characters');
      });
  }
  if ('skill' in p) {
    const k = p.skill;
    if (!isObject(k)) err('prompt.skill', 'must be an object');
    else {
      if ('name' in k && !within(k.name, 0, 100)) err('prompt.skill.name', 'must be up to 100 characters');
      if ('description' in k && !within(k.description, 0, 1024)) err('prompt.skill.description', 'must be up to 1024 characters');
    }
  }
  if ('nextResult' in p && !isWhole(p.nextResult, 1)) err('prompt.nextResult', 'must be a whole number from 1');
}

function validateCode(c: unknown, err: Report) {
  if (!isObject(c)) return err('code', 'must be an object');
  if ('language' in c && !(isString(c.language) && /^[a-z0-9]{1,24}$/.test(c.language))) err('code.language', 'must be 1 to 24 lower case letters or digits');
  if ('languageFrom' in c && !['page', 'file', 'detected', 'user'].includes(c.languageFrom as string)) err('code.languageFrom', 'must be page, file, detected or user');
  if ('fileName' in c && !within(c.fileName, 1, 100)) err('code.fileName', 'must be 1 to 100 characters');
  if ('lines' in c && !isWhole(c.lines, 0)) err('code.lines', 'must be a whole number');
  if ('partial' in c && typeof c.partial !== 'boolean') err('code.partial', 'must be true or false');
}

function validateBoard(b: unknown, err: Report) {
  if (!isObject(b)) return err('board', 'must be an object');
  if ('items' in b) {
    if (!Array.isArray(b.items) || b.items.length > MAX_BOARD_ITEMS) err('board.items', `must be a list of at most ${MAX_BOARD_ITEMS}`);
    else
      b.items.forEach((item, i) => {
        const p = `board.items.${i}`;
        if (!isObject(item)) return err(p, 'must be an object');
        if (!isString(item.file)) err(`${p}.file`, 'is required');
        if ('caption' in item && !within(item.caption, 0, CAPTION_MAX)) err(`${p}.caption`, `must be up to ${CAPTION_MAX} characters`);
        // Stricter than the schema's uri format: only web addresses.
        if ('sourceURL' in item && !(isString(item.sourceURL) && /^https?:\/\//i.test(item.sourceURL) && isUri(item.sourceURL))) err(`${p}.sourceURL`, 'must be an http or https URL');
        if ('from' in item && !isString(item.from)) err(`${p}.from`, 'must be a string');
        for (const k of ['width', 'height'] as const) if (k in item && !isNumber(item[k])) err(`${p}.${k}`, 'must be a number');
      });
  }
  if ('nextNumber' in b && !isWhole(b.nextNumber, 1)) err('board.nextNumber', 'must be a whole number from 1');
}

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const ISBN = /^([0-9]{9}[0-9X]|[0-9]{13})$/;
const BOOK_STATUS = /^[A-Za-z]{1,32}$/;
const OPEN_LIBRARY = /^OL[0-9]+[A-Z]$/;
export const MAX_BOOK_AUTHORS = 20;

/** A calendar date as JSON Schema "date" reads it: YYYY-MM-DD, and a real day. */
function isDay(v: unknown): boolean {
  if (!isString(v) || !DATE.test(v)) return false;
  const [y = 0, m = 0, d = 0] = v.split('-').map(Number);
  const date = new Date(Date.UTC(y, m - 1, d));
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d;
}

function validateBook(b: unknown, err: Report) {
  if (!isObject(b)) return err('book', 'must be an object');
  if ('authors' in b && !(Array.isArray(b.authors) && b.authors.length <= MAX_BOOK_AUTHORS && b.authors.every((a) => within(a, 1, TITLE_MAX)))) {
    err('book.authors', `must be a list of at most ${MAX_BOOK_AUTHORS} names`);
  }
  // toRead, reading or finished; another word is a newer app's, kept as written.
  if ('status' in b && !(isString(b.status) && BOOK_STATUS.test(b.status))) err('book.status', 'must be a word of 1 to 32 letters, such as toRead, reading or finished');
  for (const k of ['startedOn', 'finishedOn'] as const) if (k in b && !isDay(b[k])) err(`book.${k}`, 'must be a date, YYYY-MM-DD');
  if ('pages' in b && !isWhole(b.pages, 1)) err('book.pages', 'must be a whole number from 1');
  if ('currentPage' in b && !isWhole(b.currentPage, 0)) err('book.currentPage', 'must be a whole number from 0');
  if ('percent' in b && !(isNumber(b.percent) && b.percent >= 0 && b.percent <= 100)) err('book.percent', 'must be 0 to 100');
  if ('isbn' in b && !(isString(b.isbn) && ISBN.test(b.isbn))) err('book.isbn', 'must be an ISBN 10 or 13, digits only');
  if ('openLibrary' in b && !(isString(b.openLibrary) && OPEN_LIBRARY.test(b.openLibrary))) err('book.openLibrary', 'must be an Open Library id such as OL1W');
  if ('year' in b && !Number.isInteger(b.year)) err('book.year', 'must be a whole number');
}

export function isValidSave(value: unknown): value is Save {
  return validateSave(value).length === 0;
}
