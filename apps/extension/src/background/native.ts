// Talks to the Mac app through Chrome native messaging. One request per
// sendNativeMessage call: Chrome starts the host, sends the message, reads
// one reply and closes it. Simple and robust for a few saves a minute.

import {
  MAX_REQUEST_BYTES,
  NATIVE_HOST,
  listSpacesRequest,
  parseListSpacesReply,
  parsePingReply,
  parseSaveReply,
  pingRequest,
  requestBytes,
  saveRequest,
  type ErrorReply,
  type HostRequest,
  type ListSpacesReply,
  type PingReply,
  type Save,
  type SaveFilesPayload,
  type SaveReply,
} from '@creativevault/core';

const TIMEOUT_MS = { ping: 4000, listSpaces: 6000, save: 60000 } as const;

export type Send = (host: string, message: object) => Promise<unknown>;

/** Maps Chrome's runtime.lastError text to a contract error code. */
export function errorFromChrome(message: string): ErrorReply {
  const m = message.toLowerCase();
  if (m.includes('not found') || m.includes('forbidden') || m.includes('invalid native messaging host')) {
    return { ok: false, error: { code: 'not_installed', message } };
  }
  if (m.includes('exited') || m.includes('communicating') || m.includes('disconnected')) {
    return { ok: false, error: { code: 'disconnected', message } };
  }
  return { ok: false, error: { code: 'disconnected', message } };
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
  ) {}

  private async request(request: HostRequest, timeout: number): Promise<unknown> {
    try {
      return await withTimeout(this.send(this.host, request), timeout);
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      if (message === 'timeout') return { ok: false, error: { code: 'timeout', message: 'The app did not answer in time.' } };
      return errorFromChrome(message);
    }
  }

  async ping(): Promise<PingReply | ErrorReply> {
    return parsePingReply(await this.request(pingRequest(), TIMEOUT_MS.ping));
  }

  async listSpaces(): Promise<ListSpacesReply | ErrorReply> {
    return parseListSpacesReply(await this.request(listSpacesRequest(), TIMEOUT_MS.listSpaces));
  }

  async save(save: Save, files: SaveFilesPayload): Promise<SaveReply | ErrorReply> {
    const request = saveRequest(save, files);
    if (requestBytes(request) > MAX_REQUEST_BYTES) {
      return { ok: false, error: { code: 'too_big', message: 'The save is larger than 64 MB.' } };
    }
    return parseSaveReply(await this.request(request, TIMEOUT_MS.save));
  }
}
