#!/usr/bin/env node
// Mock native messaging host for CreativeVault. Chrome starts it for each
// sendNativeMessage call, sends one request on stdin and reads one reply on
// stdout. Only framed messages go to stdout; notes go to .mock/log.jsonl.
//
// Environment:
//   CV_MOCK_LIBRARY     library folder (required, the install script sets it)
//   CV_MOCK_FREE_SAVES  free saves before trial_ended (default 20)
//   CV_MOCK_FAIL        force an error code for saves, or "disconnected"
//   CV_MOCK_SPACES      spaces for a new library, "Name:colour,Name" (default none)
//   CV_MOCK_LICENSED    "1" acts as a licensed app: no freeSavesLeft, no limit
//   CV_MOCK_SUPPORT_DIR where the save counter, log and fail file live (default <library>/.mock)
// A file <library>/.mock/fail with an error code does the same as CV_MOCK_FAIL,
// so tests can switch errors on without restarting Chrome.

import { MockLibrary, parseSpaces } from './library.mjs';
import { MessageReader, encodeMessage, MAX_REPLY_BYTES } from './framing.mjs';

const root = process.env.CV_MOCK_LIBRARY;
if (!root) {
  process.stderr.write('CV_MOCK_LIBRARY is not set\n');
  process.exit(2);
}

const library = new MockLibrary(root, {
  freeSaves: Number(process.env.CV_MOCK_FREE_SAVES) || undefined,
  licensed: process.env.CV_MOCK_LICENSED === '1',
  legacy: process.env.CV_MOCK_LEGACY === '1',
  supportDir: process.env.CV_MOCK_SUPPORT_DIR || undefined,
  spaces: parseSpaces(process.env.CV_MOCK_SPACES),
});
const reader = new MessageReader();
const origin = process.argv[2] ?? '';

function reply(value) {
  let frame = encodeMessage(value);
  if (frame.length - 4 > MAX_REPLY_BYTES) frame = encodeMessage({ ok: false, error: { code: 'write_failed', message: 'Reply too large.' } });
  process.stdout.write(frame);
}

function summary(request) {
  if (request?.type !== 'save') return { type: request?.type };
  const files = Object.fromEntries(Object.entries(request.files ?? {}).map(([k, v]) => [k, typeof v === 'string' ? v.length : 0]));
  return { type: 'save', id: request.save?.id, kind: request.save?.kind, space: request.save?.space, files };
}

process.stdin.on('data', (chunk) => {
  for (const message of reader.push(chunk)) {
    if (message.error === 'too_big') {
      reply({ ok: false, error: { code: 'too_big', message: 'The message is larger than 64 MB.' } });
      process.exit(0);
    }
    if (message.error) {
      reply({ ok: false, error: { code: 'bad_request', message: 'The message is not JSON.' } });
      continue;
    }
    const request = message.value;
    let answer;
    try {
      answer = library.handle(request);
    } catch (e) {
      answer = { ok: false, error: { code: 'write_failed', message: e instanceof Error ? e.message : String(e) } };
    }
    try {
      library.log({ origin, request: summary(request), reply: answer });
    } catch {
      // The log is only for tests; never fail a save because of it.
    }
    // A null answer simulates the app going away without replying.
    if (answer === null) process.exit(1);
    reply(answer);
  }
});

process.stdin.on('end', () => process.exit(0));
