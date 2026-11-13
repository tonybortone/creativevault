// Chrome native messaging framing: every message is a 32 bit length in the
// native byte order of the machine, followed by that many bytes of UTF-8 JSON.
// https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging

import { endianness } from 'node:os';

const LITTLE = endianness() === 'LE';

/** Chrome refuses replies over 1 MB. */
export const MAX_REPLY_BYTES = 1024 * 1024;
/** Chrome sends at most 64 MiB to the host. */
export const MAX_REQUEST_BYTES = 64 * 1024 * 1024;

export function encodeMessage(value) {
  const body = Buffer.from(JSON.stringify(value), 'utf8');
  const head = Buffer.alloc(4);
  if (LITTLE) head.writeUInt32LE(body.length, 0);
  else head.writeUInt32BE(body.length, 0);
  return Buffer.concat([head, body]);
}

/**
 * Collects chunks from a stream and hands out whole messages. A length over
 * `max` is reported once and the reader stops, without allocating the body.
 */
export class MessageReader {
  constructor(max = MAX_REQUEST_BYTES) {
    this.max = max;
    this.buffer = Buffer.alloc(0);
    this.failed = false;
  }

  /** Returns the messages completed by this chunk: { value } or { error }. */
  push(chunk) {
    if (this.failed) return [];
    this.buffer = this.buffer.length ? Buffer.concat([this.buffer, chunk]) : chunk;
    const out = [];
    while (this.buffer.length >= 4) {
      const length = LITTLE ? this.buffer.readUInt32LE(0) : this.buffer.readUInt32BE(0);
      if (length > this.max) {
        this.failed = true;
        this.buffer = Buffer.alloc(0);
        out.push({ error: 'too_big', length });
        return out;
      }
      if (this.buffer.length < 4 + length) break;
      const body = this.buffer.subarray(4, 4 + length).toString('utf8');
      this.buffer = this.buffer.subarray(4 + length);
      try {
        out.push({ value: JSON.parse(body) });
      } catch {
        out.push({ error: 'bad_json' });
      }
    }
    return out;
  }
}
