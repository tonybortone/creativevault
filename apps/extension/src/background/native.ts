// Talks to the Mac app through Chrome native messaging. One request per
// sendNativeMessage call: Chrome starts the host, sends the message, reads
// one reply and closes it. Simple and robust for a few saves a minute.

import {
  EXTENSION_IDS,
  MAX_REQUEST_BYTES,
  createSpaceRequest,
  isAppLink,
  openRequest,
  parseCreateSpaceReply,
  parseOpenReply,
  validSpaceName,
  type CreateSpaceReply,
  type OpenReply,
  NATIVE_HOST,
  listSpacesRequest,
  parseListSpacesReply,
  parsePingReply,
  parseSaveReply,
  pingRequest,
  appAcceptsKind,
  requestBytes,
  saveRequest,
  versionMismatch,
  type ErrorReply,
  type HostRequest,
  type ListSpacesReply,
  type PingReply,
  type Save,
  type SaveFilesPayload,
  type SaveReply,
} from '@creativevault/core';

const TIMEOUT_MS = { ping: 4000, listSpaces: 6000, save: 60000, createSpace: 6000, open: 4000 } as const;

export type Send = (host: string, message: object) => Promise<unknown>;

/**
 * Maps Chrome's runtime.lastError text to an error code, one per row of the
 * "When the app is not reachable" table in docs/messaging.md.
 */
export function errorFromChrome(message: string, ownId?: string): ErrorReply {
  const m = message.toLowerCase();
  const code = (c: string): ErrorReply => ({ ok: false, error: { code: c, message } });
  // "Specified native messaging host not found." The app is not installed,
  // was never opened, or was moved since (Chrome gives the same text for all three).
  if (m.includes('not found') || m.includes('invalid native messaging host')) return code('not_installed');
  // "Access to the specified native messaging host is forbidden." The id is
  // not in allowed_origins: another copy of the extension, or a manifest that lost our id
  // (or an app too old to know the Chrome Web Store copy's id).
  if (m.includes('forbidden')) return code(ownId && !EXTENSION_IDS.includes(ownId) ? 'other_copy' : 'not_allowed');
  // "Error when communicating with the native messaging host." Too big, or broken framing.
  if (m.includes('communicating')) return code('too_big');
  // "Native host has exited." and anything else: the app went away before replying.
  return code('disconnected');
}

const chromeSend: Send = (host, message) =>
  new Promise((resolve, reject) => {
    chrome.runtime.sendNativeMessage(host, message, (reply) => {
      const err = chrome.runtime.lastError;
      if (err) reject(new Error(err.message ?? 'Native messaging failed'));
      else resolve(reply);
    });
  });

function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('timeout')), ms);
    promise.then(
      (v) => {
        clearTimeout(timer);
        resolve(v);
      },
      (e) => {
        clearTimeout(timer);
        reject(e);
      },
    );
  });
}

export class NativeHost {
  constructor(
    private readonly send: Send = chromeSend,
    private readonly host: string = NATIVE_HOST,
    /** This extension's id: a refused copy with another id gets its own advice. */
    private readonly ownId: string | undefined = typeof chrome === 'undefined' ? undefined : chrome.runtime?.id,
  ) {}

  private async request(request: HostRequest, timeout: number): Promise<unknown> {
    try {
      return await withTimeout(this.send(this.host, request), timeout);
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      if (message === 'timeout') return { ok: false, error: { code: 'timeout', message: 'CreativeVault did not answer in time.' } };
      return errorFromChrome(message, this.ownId);
    }
  }

  /** Result of the last good ping: 'ok', or the update error when versions differ. */
  private version: 'ok' | ErrorReply | null = null;
  /** The kinds the app writes, from the last good ping; none means the ten every app writes. */
  private kinds: string[] | undefined;

  /** shortcut: the picker shortcut set in Chrome, for the app to show in setup and Settings. */
  async ping(shortcut?: string | null): Promise<PingReply | ErrorReply> {
    const reply = parsePingReply(await this.request(pingRequest(shortcut), TIMEOUT_MS.ping));
    if (reply.ok) {
      this.version = versionMismatch(reply.version) ?? 'ok';
      this.kinds = reply.kinds;
    }
    return reply;
  }

  /** Pings once before the first list or save, and refuses when the versions differ. */
  private async versionError(): Promise<ErrorReply | null> {
    if (this.version === null) await this.ping();
    return this.version && this.version !== 'ok' ? this.version : null;
  }

  async listSpaces(): Promise<ListSpacesReply | ErrorReply> {
    const mismatch = await this.versionError();
    if (mismatch) return mismatch;
    return parseListSpacesReply(await this.request(listSpacesRequest(), TIMEOUT_MS.listSpaces));
  }

  /** Makes a space, or gives back the one with that name. */
  async createSpace(name: string): Promise<CreateSpaceReply | ErrorReply> {
    if (!validSpaceName(name)) return { ok: false, error: { code: 'bad_request', message: 'A space name is 1 to 100 characters.' } };
    const mismatch = await this.versionError();
    if (mismatch) return mismatch;
    return parseCreateSpaceReply(await this.request(createSpaceRequest(name), TIMEOUT_MS.createSpace));
  }

  /** Asks the app to open one of its own links. */
  async open(url: string): Promise<OpenReply | ErrorReply> {
    if (!isAppLink(url)) return { ok: false, error: { code: 'bad_request', message: 'Not a CreativeVault link.' } };
    return parseOpenReply(await this.request(openRequest(url), TIMEOUT_MS.open));
  }

  async save(save: Save, files: SaveFilesPayload): Promise<SaveReply | ErrorReply> {
    const request = saveRequest(save, files);
    if (requestBytes(request) > MAX_REQUEST_BYTES) {
      return { ok: false, error: { code: 'too_big', message: 'The save is larger than 64 MB.' } };
    }
    const mismatch = await this.versionError();
    if (mismatch) return mismatch;
    // An app that does not list the kind would write the save and drop its text: send nothing.
    if (!appAcceptsKind({ kinds: this.kinds }, save.kind)) {
      return { ok: false, error: { code: 'kind_unsupported', message: `CreativeVault on this Mac does not write ${save.kind} saves.` } };
    }
    return parseSaveReply(await this.request(request, TIMEOUT_MS.save));
  }
}
