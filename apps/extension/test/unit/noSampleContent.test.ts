// Rule: no sample or demo content at runtime. Spaces, saves, previews and the
// free saves count come only from the Mac app. Test data lives in test/ and
// in the mock host, never in the shipped source.

import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const roots = [fileURLToPath(new URL('../../src/', import.meta.url)), fileURLToPath(new URL('../../../../packages/core/src/', import.meta.url))];

function files(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((d) => {
    const path = join(dir, d.name);
    if (d.isDirectory()) return files(path);
    return /\.(ts|html|css)$/.test(d.name) ? [path] : [];
  });
}

// Space names and words used by the tests and the mock, plus the usual demo markers.
const FORBIDDEN = [/\bInspiration\b/, /\bBrand moodboard\b/, /\bLanding pages\b/, /\bCreativeVault Mock\b/, /\blorem ipsum\b/i, /\bdemo\b/i, /\bdummy\b/i, /\bfake\b/i];

describe('shipped source', () => {
  const sources = roots.flatMap(files);

  it('is scanned', () => {
    expect(sources.length).toBeGreaterThan(20);
  });

  it.each(FORBIDDEN.map((re) => [re]))('has no %s', (re) => {
    const hits = sources.filter((path) => re.test(readFileSync(path, 'utf8')));
    expect(hits).toEqual([]);
  });

  it('promises no version 1.1 feature: no recording, no direct AI connection', () => {
    // User facing strings only: text between quotes.
    const strings = sources.flatMap((path) => readFileSync(path, 'utf8').match(/(['"`])(?:(?!\1).)*\1/g) ?? []);
    const promises = strings.filter((s) => /\brecord(s|ing)?\b|\bMCP\b|\b(Claude|ChatGPT|Gemini|Cursor)\b/.test(s));
    expect(promises).toEqual([]);
  });
});
