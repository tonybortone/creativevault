// Rule: no sample or demo content at runtime. Spaces, saves and previews
// come only from the Mac app. Test data lives in test/ and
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

const TOOL_TABLE = /\/\/ prompt-tools:start\n([\s\S]*?)\/\/ prompt-tools:end/;
const withoutToolTable = (text: string) => text.replace(TOOL_TABLE, '');

describe('shipped source', () => {
  const sources = roots.flatMap(files);

  it('is scanned', () => {
    expect(sources.length).toBeGreaterThan(20);
  });

  it.each(FORBIDDEN.map((re) => [re]))('has no %s', (re) => {
    const hits = sources.filter((path) => re.test(readFileSync(path, 'utf8')));
    expect(hits).toEqual([]);
  });

  // CreativeVault is free and open source: saving has no limit, and nothing asks to pay.
  it('shows no trial, price or licence state', () => {
    const paywall = /free saves?|\btrial\b|licen[cs]e|unlock|\bbuy\b|purchase|€|freeSavesLeft/i;
    // Comments may say that an older app still sends a trial code; code and strings never use it.
    const code = sources.map((path) => [path, readFileSync(path, 'utf8').replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, '')] as const);
    expect(code.filter(([, text]) => paywall.test(text)).map(([path]) => path)).toEqual([]);
  });

  // Recording an area in Motion was approved for this release (extension-popup-area-recording 4); a direct AI connection was not.
  it('promises no direct AI connection', () => {
    // User facing strings only: text between quotes. The tool table in
    // packages/core/src/prompt.ts names the tool a prompt was written for,
    // which promises no connection to it (founder answer, save-kinds 1.5.1
    // option a): that block alone is left out, and checked below.
    const strings = sources.flatMap((path) => withoutToolTable(readFileSync(path, 'utf8')).match(/(['"`])(?:(?!\1).)*\1/g) ?? []);
    const promises = strings.filter((s) => /\bMCP\b|\b(Claude|ChatGPT|Gemini|Cursor)\b/.test(s));
    expect(promises).toEqual([]);
  });

  it('the tool table holds only rows of id, name and domains, and appears once', () => {
    const prompt = readFileSync(fileURLToPath(new URL('../../../../packages/core/src/prompt.ts', import.meta.url)), 'utf8');
    const blocks = sources.filter((path) => TOOL_TABLE.test(readFileSync(path, 'utf8')));
    expect(blocks.map((path) => path.split('/').slice(-2).join('/'))).toEqual(['src/prompt.ts']);
    const body = TOOL_TABLE.exec(prompt)![1]!.trim().split('\n');
    expect(body[0]).toBe('export const PROMPT_TOOLS = [');
    expect(body[body.length - 1]).toBe('] as const;');
    const row = /^ {2}\{ id: '[a-z0-9]{1,32}', name: '[^']{1,40}', domains: \[('[a-z0-9.-]+'(, '[a-z0-9.-]+')*)?\] \},$/;
    for (const line of body.slice(1, -1)) expect(line, line).toMatch(row);
  });
});
