// Build and check save objects. validateSave mirrors schema/save.schema.json
// by hand so it runs anywhere (the extension cannot use code generating
// validators under the Manifest V3 content security policy). The unit tests
// check it agrees with a real JSON Schema validator.

import {
  SAVE_KINDS,
  SCHEMA_VERSION,
  type Save,
  type SaveBox,
  type SaveColour,
  type SaveFiles,
  type SaveFont,
  type SaveKind,
  type SaveMotion,
} from './types';
import { scrubUrl } from './privacy';
import { ulid } from './ulid';

export const TITLE_MAX = 200;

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
]);
const REQUIRED = ['schemaVersion', 'id', 'kind', 'title', 'source', 'space', 'createdAt'];
const HEX = /^#[0-9A-Fa-f]{6}$/;
// RFC 3339 date time, as JSON Schema "date-time".
const DATE_TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/i;

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);
const isString = (v: unknown): v is string => typeof v === 'string';
const isNumber = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);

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
      for (const k of ['preview', 'screenshot', 'html', 'css', 'video'] as const) {
        if (k in f && !isString(f[k])) err(`files.${k}`, 'must be a string');
      }
      if ('fonts' in f && !(Array.isArray(f.fonts) && f.fonts.every(isString))) err('files.fonts', 'must be a list of strings');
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

  return errors;
}

export function isValidSave(value: unknown): value is Save {
  return validateSave(value).length === 0;
}
