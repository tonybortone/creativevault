// Native messaging contract between the Chrome extension and the Mac app.
// docs/messaging.md is the source; this file follows it exactly.
// Host name: com.designcheer.creativevault
//
//   {"type":"ping","shortcut":"⌃⇧C"}
//                          -> {"ok":true,"version":"1","kinds":["section",...,"prompt","code"]}
//                             kinds is optional: the save kinds the app writes. Without it
//                             only the ten kinds of LEGACY_KINDS; board, note and book are never listed.
//                             ping succeeds even before a library is chosen. An older
//                             app may still send freeSavesLeft, which is ignored.
//                             shortcut is optional: the picker shortcut set in Chrome,
//                             for the app to show; "" means the user removed it, and
//                             a ping without it leaves the stored one alone. The app
//                             ignores a shortcut over 32 characters. The extension
//                             pings on install, update and Chrome start, so setup
//                             sees it at once.
//   {"type":"listSpaces"}  -> {"ok":true,"spaces":[{"name","folder","colour","count"}]}
//                             colour is one of the nine accent names; any other
//                             value shows as neutral. No spaces is an empty list.
//   {"type":"createSpace","name":"Moodboard"}
//                          -> {"ok":true,"created":true,"space":{"name","folder","colour","count"}}
//                             The name is trimmed. A space with the same name, ignoring
//                             case, is not made twice: the reply is that space with
//                             created false. An empty name, over 100 characters or
//                             control characters is bad_request. No library is
//                             library_missing. The colour is the next one the app picks.
//   {"type":"open","url":"creativevault://save/01JD..."}
//                          -> {"ok":true}
//                             The app opens one of its own links: creativevault://open,
//                             creativevault://settings or creativevault://save/<ULID>.
//                             Anything else is bad_request. An app that does not know
//                             open replies bad_request; the extension then opens the
//                             link through Chrome.
//   {"type":"save","save":<save.json>,"files":{"screenshot","preview","html","css","favicon","image","fonts","text","results"}}
//                             image: the original image (20 MB), fonts: [{name, data}] (10 of 5 MB),
//                             text: a prompt (1 MB) or code (2 MB) as plain text, results: [data URL] (12 of 20 MB),
//                             50 MB in all (MB = 1 000 000 bytes); fitFiles keeps a save within them.
//                          -> {"ok":true,"id":"...","path":"spaces/<space>/<folder>"}
//                             save.id is an idempotency key within a space: the same
//                             id again replies ok with the existing path and writes
//                             nothing. Saving has no limit. source.domain is never empty,
//                             "This Mac" for file: pages.
//   errors                 -> {"ok":false,"error":{"code":"...","message":"..."}}
//                             library_missing | no_space | too_big | write_failed |
//                             bad_request. A board save is bad_request: boards are
//                             made in the app. An older app may still answer
//                             trial_ended; the extension shows its general words.
//
// Chrome frames each message as a 32 bit length in native byte order followed
// by UTF-8 JSON. Messages to the host can be up to 64 MiB, replies up to 1 MB.
// The extension compares the version from ping and asks to update the older side.

import { LEGACY_KINDS, SPACE_COLOURS, type Save, type SaveKind, type Space, type SpaceColour } from './types';

export const NATIVE_HOST = 'com.designcheer.creativevault';
export const PROTOCOL_VERSION = '1';
/** Chrome limit for one message from the extension to the host. */
export const MAX_REQUEST_BYTES = 64 * 1024 * 1024;

export const HOST_ERROR_CODES = ['library_missing', 'no_space', 'too_big', 'write_failed', 'bad_request'] as const;
export type HostErrorCode = (typeof HOST_ERROR_CODES)[number];

/** Errors the extension raises itself, never sent by the host. */
export type ClientErrorCode =
  | 'not_installed'
  | 'not_allowed'
  | 'other_copy'
  | 'disconnected'
  | 'bad_reply'
  | 'timeout'
  | 'update_app'
  | 'update_extension'
  | 'kind_unsupported'
  | 'text_too_long';

/**
 * The id of the unpacked extension, fixed by the "key" in the extension's
 * manifest: every copy loaded from the app's setup, a release zip or a build
 * of the source has it.
 */
export const EXTENSION_ID = 'mlpepodlbdlfobmbcnfmamochhhnohgg';

/**
 * The id the Chrome Web Store gave the CreativeVault item, or null until the
 * item exists (docs/chrome-web-store.md). The Store copy is built without the
 * "key", so it has this id instead of EXTENSION_ID.
 */
export const STORE_EXTENSION_ID: string | null = null;

/**
 * Every id the Mac app lets in (its host manifest's allowed_origins, the same
 * list as HostInstaller.extensionIDs in the app). Chrome refuses a copy with
 * any other id, such as one built without the key and loaded from a folder.
 */
export const EXTENSION_IDS: readonly string[] = STORE_EXTENSION_ID ? [EXTENSION_ID, STORE_EXTENSION_ID] : [EXTENSION_ID];

export interface SaveFilesPayload {
  /** data:image/png;base64,... */
  screenshot?: string;
  /** data:image/webp;base64,... */
  preview?: string;
  html?: string;
  css?: string;
  /** data:image/png;base64,..., the site icon, 128 px. The app writes favicon.png and fills source.favicon. */
  favicon?: string;
  /** Image saves: the original image file as the page serves it, up to 20 MB. Written as image.<ext>. */
  image?: string;
  /** Font saves: the font files the page serves, at most 10 of 5 MB. Written as fonts/<name>. */
  fonts?: FontFile[];
  /** Prompt and code saves: the text, plain (never a data URL). Written as prompt.txt, prompt.md or code/snippet.<ext>. */
  text?: string;
  /** Prompt saves: what the prompt made, image data URLs in order, at most 12 of 20 MB. Written as results/<n>.<ext>. */
  results?: string[];
  /** Motion saves: the recording of the part or area, data:video/mp4 or data:video/webm, under 20 MB. Written as motion.<ext>, with motion.video set. */
  video?: string;
}

export interface FontFile {
  /** A plain file name such as Inter-SemiBold.woff2. */
  name: string;
  /** data:font/woff2;base64,... matching the name's extension. */
  data: string;
}

/** Limits on decoded bytes, docs/messaging.md. Here 1 MB is 1 000 000 bytes. */
export const FILE_LIMITS = { total: 50_000_000, image: 20_000_000, font: 5_000_000, fonts: 10, results: 12 } as const;

/** The data URL types of an image file, and of a prompt's result. */
export const IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/avif', 'image/svg+xml', 'image/x-icon', 'image/vnd.microsoft.icon'] as const;

/** True for a data URL of one of the image types. */
export function isImageDataUrl(value: string): boolean {
  const type = /^data:([^;,]+)[;,]/.exec(value)?.[1]?.toLowerCase();
  return Boolean(type && (IMAGE_TYPES as readonly string[]).includes(type));
}

const FONT_TYPES: Record<string, string> = { woff2: 'font/woff2', woff: 'font/woff', ttf: 'font/ttf', otf: 'font/otf' };

/**
 * A font file name the app accepts: at most 100 characters, no / \ : or
 * control character, not starting with a dot, a font extension. Unique in
 * the save ignoring case (fitFiles checks that).
 */
export function validFontName(name: string): boolean {
  // eslint-disable-next-line no-control-regex
  return name.length > 0 && name.length <= 100 && !/[\\/:\u0000-\u001f\u007f]/.test(name) && !name.startsWith('.') && /\.(woff2|woff|ttf|otf)$/i.test(name);
}

/** The data URL type a font name needs. */
export function fontType(name: string): string | null {
  return FONT_TYPES[name.split('.').pop()?.toLowerCase() ?? ''] ?? null;
}

/** Bytes a data URL holds once decoded, or the UTF 8 length of plain text. */
export function decodedBytes(value: string): number {
  const comma = value.startsWith('data:') ? value.indexOf(',') : -1;
  if (comma < 0) return new TextEncoder().encode(value).length;
  const body = value.length - comma - 1;
  const padding = value.endsWith('==') ? 2 : value.endsWith('=') ? 1 : 0;
  return /;base64,/.test(value.slice(0, comma + 1)) ? Math.floor((body * 3) / 4) - padding : body;
}

/** All decoded bytes of a save's files. */
export function filesBytes(files: SaveFilesPayload): number {
  let total = 0;
  for (const [key, v] of Object.entries(files)) {
    if (key === 'fonts' && Array.isArray(v)) total += v.reduce((sum, f: FontFile) => sum + decodedBytes(f.data), 0);
    else if (key === 'results' && Array.isArray(v)) total += v.reduce((sum, r: string) => sum + decodedBytes(r), 0);
    else if (typeof v === 'string') total += decodedBytes(v);
  }
  return total;
}

/**
 * Keeps a save within the limits: files over their own limit are left out,
 * then, while the total is over 50 MB, the screenshot goes first, then the
 * largest results, then the largest fonts, then the original image. The text
 * is never dropped. Returns what was left out.
 */
export function fitFiles(input: SaveFilesPayload): { files: SaveFilesPayload; dropped: string[] } {
  const files: SaveFilesPayload = { ...input, fonts: input.fonts ? [...input.fonts] : undefined, results: input.results ? [...input.results] : undefined };
  const dropped: string[] = [];
  if (files.results) {
    // Each result keeps its place in the list it was sent in, as results/<n> follows that order.
    files.results = files.results.filter((r, i) => {
      const ok = typeof r === 'string' && isImageDataUrl(r) && decodedBytes(r) <= FILE_LIMITS.image;
      if (!ok) dropped.push(`results/${i + 1}`);
      return ok;
    });
    for (const _ of files.results.splice(FILE_LIMITS.results)) dropped.push('results');
  }
  if (files.image && decodedBytes(files.image) > FILE_LIMITS.image) {
    delete files.image;
    dropped.push('image');
  }
  if (files.fonts) {
    const seen = new Set<string>();
    files.fonts = files.fonts.filter((f) => {
      const ok = validFontName(f.name) && !seen.has(f.name.toLowerCase()) && f.data.startsWith(`data:${fontType(f.name)};`) && decodedBytes(f.data) <= FILE_LIMITS.font;
      seen.add(f.name.toLowerCase());
      if (!ok) dropped.push(`fonts/${f.name}`);
      return ok;
    });
    for (const f of files.fonts.splice(FILE_LIMITS.fonts)) dropped.push(`fonts/${f.name}`);
  }
  if (filesBytes(files) > FILE_LIMITS.total && files.screenshot) {
    delete files.screenshot;
    dropped.push('screenshot');
  }
  while (filesBytes(files) > FILE_LIMITS.total && files.results?.length) {
    const largest = files.results.reduce((best, r, i) => (decodedBytes(r) > decodedBytes(files.results![best]!) ? i : best), 0);
    files.results.splice(largest, 1);
    dropped.push('results');
  }
  while (filesBytes(files) > FILE_LIMITS.total && files.fonts?.length) {
    files.fonts.sort((a, b) => decodedBytes(b.data) - decodedBytes(a.data));
    dropped.push(`fonts/${files.fonts.shift()!.name}`);
  }
  if (filesBytes(files) > FILE_LIMITS.total && files.image) {
    delete files.image;
    dropped.push('image');
  }
  if (!files.fonts?.length) delete files.fonts;
  if (!files.results?.length) delete files.results;
  return { files, dropped };
}

export type HostRequest =
  | { type: 'ping'; shortcut?: string }
  | { type: 'listSpaces' }
  | { type: 'createSpace'; name: string }
  | { type: 'open'; url: string }
  | { type: 'save'; save: Save; files: SaveFilesPayload };

export interface HostError {
  code: HostErrorCode | ClientErrorCode | string;
  message: string;
}

export type PingReply = { ok: true; version: string; kinds?: string[] };
export type ListSpacesReply = { ok: true; spaces: Space[] };
export type SaveReply = { ok: true; id: string; path: string };
export type CreateSpaceReply = { ok: true; created: boolean; space: Space };
export type OpenReply = { ok: true };
export type ErrorReply = { ok: false; error: HostError };

/**
 * shortcut: the picker shortcut set in Chrome; '' means the user removed it.
 * Left out (undefined or null) when this ping does not say, so the app keeps
 * the one it has. The app ignores one over 32 characters.
 */
export const pingRequest = (shortcut?: string | null): HostRequest => (typeof shortcut === 'string' ? { type: 'ping', shortcut } : { type: 'ping' });
export const listSpacesRequest = (): HostRequest => ({ type: 'listSpaces' });
export const createSpaceRequest = (name: string): HostRequest => ({ type: 'createSpace', name: name.trim() });
export const openRequest = (url: string): HostRequest => ({ type: 'open', url });

/** A space name the app takes: trimmed, 1 to 100 characters, no control characters. */
export function validSpaceName(name: string): boolean {
  const n = name.trim();
  return n.length > 0 && [...n].length <= 100 && !/[\u0000-\u001f\u007f]/.test(n);
}

/** Where a CreativeVault link goes. */
export type AppTarget = 'library' | 'settings' | { save: string };

/**
 * The creativevault:// link for a target: open (the library), settings, or
 * save/<ULID>. Null for a save id that is not a ULID, so nothing else is ever opened.
 */
export function appLink(target: AppTarget): string | null {
  if (target === 'library') return 'creativevault://open';
  if (target === 'settings') return 'creativevault://settings';
  return /^[0-9A-HJKMNP-TV-Z]{26}$/i.test(target.save) ? `creativevault://save/${target.save.toUpperCase()}` : null;
}

/** True for the three links the app answers, as the host checks them. */
export function isAppLink(url: string): boolean {
  return url === 'creativevault://open' || url === 'creativevault://settings' || /^creativevault:\/\/save\/[0-9A-HJKMNP-TV-Z]{26}$/.test(url);
}
export const saveRequest = (save: Save, files: SaveFilesPayload): HostRequest => {
  const clean: SaveFilesPayload = {};
  const fitted = fitFiles(files).files;
  for (const key of ['screenshot', 'preview', 'html', 'css', 'favicon', 'image', 'video'] as const) {
    const v = fitted[key];
    if (typeof v === 'string' && v.length > 0) clean[key] = v;
  }
  if (fitted.fonts?.length) clean.fonts = fitted.fonts;
  if (typeof fitted.text === 'string' && fitted.text.length > 0) clean.text = fitted.text;
  if (fitted.results?.length) clean.results = fitted.results;
  return { type: 'save', save, files: clean };
};

/** Size of a request once JSON encoded, in UTF-8 bytes. */
export function requestBytes(request: HostRequest): number {
  return new TextEncoder().encode(JSON.stringify(request)).length;
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

function parseError(reply: Record<string, unknown>): ErrorReply {
  const e = isObject(reply.error) ? reply.error : {};
  return {
    ok: false,
    error: {
      code: typeof e.code === 'string' ? e.code : 'bad_reply',
      message: typeof e.message === 'string' ? e.message : 'The app sent an error without a message.',
    },
  };
}

const badReply = (what: string): ErrorReply => ({ ok: false, error: { code: 'bad_reply', message: `Unexpected reply to ${what}.` } });

export function parsePingReply(reply: unknown): PingReply | ErrorReply {
  if (!isObject(reply)) return badReply('ping');
  if (reply.ok === false) return parseError(reply);
  if (reply.ok !== true || typeof reply.version !== 'string') return badReply('ping');
  const out: PingReply = { ok: true, version: reply.version };
  // The kinds the app writes: strings only, at most 64; anything that is not a list is ignored.
  if (Array.isArray(reply.kinds)) out.kinds = reply.kinds.filter((k): k is string => typeof k === 'string').slice(0, 64);
  return out;
}

/**
 * Whether the app writes this kind: the kinds in its ping reply, or the ten
 * every app writes when the reply has none. The extension never sends a save
 * the app does not list.
 */
export function appAcceptsKind(ping: Pick<PingReply, 'kinds'>, kind: SaveKind | string): boolean {
  const kinds: readonly string[] = ping.kinds ?? LEGACY_KINDS;
  return kinds.includes(kind);
}

function parseSpace(s: unknown): Space | null {
  if (!isObject(s) || typeof s.name !== 'string' || typeof s.folder !== 'string') return null;
  return {
    name: s.name,
    folder: s.folder,
    colour: spaceColour(s.colour),
    count: typeof s.count === 'number' && Number.isFinite(s.count) ? s.count : 0,
  };
}

export function parseCreateSpaceReply(reply: unknown): CreateSpaceReply | ErrorReply {
  if (!isObject(reply)) return badReply('createSpace');
  if (reply.ok === false) return parseError(reply);
  const space = reply.ok === true ? parseSpace(reply.space) : null;
  if (!space) return badReply('createSpace');
  return { ok: true, created: reply.created !== false, space };
}

export function parseOpenReply(reply: unknown): OpenReply | ErrorReply {
  if (!isObject(reply)) return badReply('open');
  if (reply.ok === false) return parseError(reply);
  return reply.ok === true ? { ok: true } : badReply('open');
}

/** One of the nine accent names, or neutral for anything else. */
export function spaceColour(value: unknown): SpaceColour | 'neutral' {
  return typeof value === 'string' && (SPACE_COLOURS as readonly string[]).includes(value) ? (value as SpaceColour) : 'neutral';
}

/**
 * Compares the contract version from ping with ours. Null when they match,
 * else an error that says which side to update: the older one.
 */
export function versionMismatch(appVersion: string, ours: string = PROTOCOL_VERSION): ErrorReply | null {
  if (appVersion === ours) return null;
  const app = Number.parseInt(appVersion, 10);
  const mine = Number.parseInt(ours, 10);
  const appOlder = Number.isFinite(app) && Number.isFinite(mine) && app < mine;
  return {
    ok: false,
    error: { code: appOlder ? 'update_app' : 'update_extension', message: `The app speaks contract version ${appVersion}, the extension ${ours}.` },
  };
}

export function parseListSpacesReply(reply: unknown): ListSpacesReply | ErrorReply {
  if (!isObject(reply)) return badReply('listSpaces');
  if (reply.ok === false) return parseError(reply);
  if (reply.ok !== true || !Array.isArray(reply.spaces)) return badReply('listSpaces');
  const spaces = reply.spaces.map(parseSpace).filter((s): s is Space => s !== null);
  return { ok: true, spaces };
}

export function parseSaveReply(reply: unknown): SaveReply | ErrorReply {
  if (!isObject(reply)) return badReply('save');
  if (reply.ok === false) return parseError(reply);
  if (reply.ok !== true || typeof reply.id !== 'string' || typeof reply.path !== 'string') return badReply('save');
  return { ok: true, id: reply.id, path: reply.path };
}

/**
 * Words for the user, per error code. Short, says what to do. `selection`
 * is for saves of selected text, where ↓ (pick something smaller) does not apply.
 */
export function describeHostError(error: HostError, context: 'pick' | 'selection' = 'pick'): { title: string; detail: string } {
  // Voice (polish-decisions.md): what happened, then the one thing to do,
  // naming CreativeVault and the button as it appears. Never "we", never a
  // code or a raw message.
  switch (error.code) {
    // Chrome says the same "host not found" whether the app is missing, was
    // never opened, or was moved: opening it once fixes the last two.
    case 'not_installed':
      return {
        title: 'Open the CreativeVault app once',
        detail: 'Opening it connects Chrome to your library. Not installed yet? Install CreativeVault on your Mac first, then open it.',
      };
    case 'update_app':
      return { title: 'Update CreativeVault', detail: 'CreativeVault on your Mac is older than this extension. Update it, then save again.' };
    case 'update_extension':
      return { title: 'Update the extension', detail: 'CreativeVault on your Mac is newer. Quit and reopen Chrome to load the new extension, then save again.' };
    // This extension, but the host manifest on the Mac does not list it: the app adds it again on
    // launch. An app older than the Chrome Web Store copy does not know that copy's id, so updating
    // the app is the fix when opening it is not enough.
    case 'not_allowed':
      return {
        title: 'Chrome can’t reach CreativeVault',
        detail: 'Open CreativeVault on your Mac once. It lets Chrome in again. Still not working? Update CreativeVault.',
      };
    // Another copy of the extension, with another id: the app only lets in its own.
    case 'other_copy':
      return {
        title: 'Chrome can’t reach CreativeVault',
        detail: 'This copy of the extension isn’t the one CreativeVault knows. Remove it and add the one from CreativeVault’s setup.',
      };
    case 'disconnected':
    case 'timeout':
      return { title: 'CreativeVault didn’t answer', detail: 'Open CreativeVault on your Mac, then try again. It doesn’t need to stay open.' };
    case 'library_missing':
      return { title: 'Finish setup in the CreativeVault app', detail: 'Open CreativeVault and choose where your library lives, then save again.' };
    case 'no_space':
      return { title: 'That space is gone', detail: 'Pick another space, or type its name to make it again.' };
    case 'too_big':
      if (context === 'selection') return { title: 'This is too large to save', detail: 'Save it again with fewer pictures, or select less text.' };
      return { title: 'This part is too large', detail: 'Press ↓ to pick something smaller, or save the page as a link.' };
    case 'kind_unsupported':
      return { title: 'Update CreativeVault to save this', detail: 'CreativeVault on your Mac can’t keep prompts and code yet. Update it, then save again.' };
    case 'text_too_long':
      return { title: 'This text is too long', detail: 'A prompt can be up to 1 MB and code up to 2 MB. Select less, then try again.' };
    case 'write_failed':
      return { title: 'Couldn’t save to your library', detail: 'Your Mac may be out of space. Free some up, then click Try again.' };
    case 'bad_request':
      return { title: 'CreativeVault couldn’t read this save', detail: 'Try again. If it keeps happening, update CreativeVault and the extension.' };
    default:
      return { title: 'Couldn’t save', detail: 'Try again. If it keeps happening, quit and reopen CreativeVault on your Mac.' };
  }
}
