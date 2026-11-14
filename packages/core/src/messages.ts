// Native messaging contract between the Chrome extension and the Mac app.
// Host name: com.designcheer.creativevault
//
//   {"type":"ping"}        -> {"ok":true,"version":"1"}
//   {"type":"listSpaces"}  -> {"ok":true,"spaces":[{"name","folder","colour","count"}]}
//   {"type":"save","save":<save.json>,"files":{"screenshot","preview","html","css"}}
//                          -> {"ok":true,"id":"...","path":"spaces/<space>/<folder>"}
//   errors                 -> {"ok":false,"error":{"code":"no_space|too_big|write_failed|trial_ended","message":"..."}}
//
// Chrome frames each message as a 32 bit length in native byte order followed
// by UTF-8 JSON. Messages to the host can be up to 64 MiB, replies up to 1 MB.

import type { Save, Space } from './types';

export const NATIVE_HOST = 'com.designcheer.creativevault';
export const PROTOCOL_VERSION = '1';
/** Chrome limit for one message from the extension to the host. */
export const MAX_REQUEST_BYTES = 64 * 1024 * 1024;
/** Chrome limit for one reply from the host. */
export const MAX_REPLY_BYTES = 1024 * 1024;

export const HOST_ERROR_CODES = ['no_space', 'too_big', 'write_failed', 'trial_ended'] as const;
export type HostErrorCode = (typeof HOST_ERROR_CODES)[number];

/** Errors the extension raises itself, never sent by the host. */
export type ClientErrorCode = 'not_installed' | 'not_allowed' | 'disconnected' | 'bad_reply' | 'timeout';

export interface SaveFilesPayload {
  /** data:image/png;base64,... */
  screenshot?: string;
  /** data:image/webp;base64,... */
  preview?: string;
  html?: string;
  css?: string;
}

export type HostRequest =
  | { type: 'ping' }
  | { type: 'listSpaces' }
  | { type: 'save'; save: Save; files: SaveFilesPayload };

export interface HostError {
  code: HostErrorCode | ClientErrorCode | string;
  message: string;
}

export type PingReply = { ok: true; version: string; freeSavesLeft?: number };
export type ListSpacesReply = { ok: true; spaces: Space[] };
export type SaveReply = { ok: true; id: string; path: string };
export type ErrorReply = { ok: false; error: HostError };

export const pingRequest = (): HostRequest => ({ type: 'ping' });
export const listSpacesRequest = (): HostRequest => ({ type: 'listSpaces' });
export const saveRequest = (save: Save, files: SaveFilesPayload): HostRequest => {
  const clean: SaveFilesPayload = {};
  for (const key of ['screenshot', 'preview', 'html', 'css'] as const) {
    const v = files[key];
    if (typeof v === 'string' && v.length > 0) clean[key] = v;
  }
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
  if (typeof reply.freeSavesLeft === 'number' && Number.isFinite(reply.freeSavesLeft)) out.freeSavesLeft = reply.freeSavesLeft;
  return out;
}

export function parseListSpacesReply(reply: unknown): ListSpacesReply | ErrorReply {
  if (!isObject(reply)) return badReply('listSpaces');
  if (reply.ok === false) return parseError(reply);
  if (reply.ok !== true || !Array.isArray(reply.spaces)) return badReply('listSpaces');
  const spaces: Space[] = [];
  for (const s of reply.spaces) {
    if (!isObject(s) || typeof s.name !== 'string' || typeof s.folder !== 'string') continue;
    spaces.push({
      name: s.name,
      folder: s.folder,
      colour: typeof s.colour === 'string' ? s.colour : 'blue',
      count: typeof s.count === 'number' && Number.isFinite(s.count) ? s.count : 0,
    });
  }
  return { ok: true, spaces };
}

export function parseSaveReply(reply: unknown): SaveReply | ErrorReply {
  if (!isObject(reply)) return badReply('save');
  if (reply.ok === false) return parseError(reply);
  if (reply.ok !== true || typeof reply.id !== 'string' || typeof reply.path !== 'string') return badReply('save');
  return { ok: true, id: reply.id, path: reply.path };
}

/** Words for the user, per error code. Short, says what to do. */
export function describeHostError(error: HostError): { title: string; detail: string } {
  switch (error.code) {
    case 'not_installed':
      return {
        title: 'CreativeVault app not found',
        detail: 'Install the Mac app and open it once. It connects Chrome to your library.',
      };
    case 'not_allowed':
      return {
        title: 'Chrome is not allowed to reach the app',
        detail: 'Open CreativeVault and run the Chrome step of setup again.',
      };
    case 'disconnected':
    case 'timeout':
      return { title: 'The app did not answer', detail: 'Open CreativeVault on your Mac and try again.' };
    case 'no_space':
      return { title: 'That space is gone', detail: 'Pick another space, or create it again in the app.' };
    case 'too_big':
      return { title: 'This part is too big to save', detail: 'Pick a smaller part of the page and try again.' };
    case 'write_failed':
      return { title: 'Could not write to your library', detail: 'Check that the library folder exists and has free space.' };
    case 'trial_ended':
      return { title: 'Your free saves are used', detail: 'Unlock CreativeVault in the app to keep saving. Your library stays yours.' };
    default:
      return { title: 'Something went wrong', detail: error.message || 'Try again in a moment.' };
  }
}
