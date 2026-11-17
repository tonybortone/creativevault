// @vitest-environment happy-dom
// Code blocks as sites draw them (save-kinds 3.3), from hand written markup in test/fixtures/code.

import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { codeBlockFor, readCodeBlock } from '../../src/content/extract/codeBlock';

// Under happy-dom import.meta.url is not a file address, so the path comes from the test file's own.
const fixture = (name: string) => readFileSync(join(dirname(new URL(import.meta.url).pathname), '..', 'fixtures', 'code', name), 'utf8');
const byId = (id: string) => document.getElementById(id)!;
// Chrome's defaults: pre, p and div are blocks; code and span inline unless the page says otherwise.
const display = (el: Element) => ({ PRE: 'block', P: 'block', DIV: 'block', TEXTAREA: 'inline-block' })[el.tagName] ?? 'inline';
const still = { display, measure: () => ({ scrollHeight: 300, clientHeight: 300 }) };

describe('code blocks', () => {
  beforeEach(() => {
    document.body.innerHTML = fixture('blocks.html');
  });

  it('takes the pre around a word, and reads the language the page names', () => {
    expect(codeBlockFor(byId('ts-word'), still)).toBe(byId('ts'));
    expect(readCodeBlock(byId('ts'), undefined, still)).toMatchObject({ text: 'const a: number = 1;', language: { id: 'typescript', from: 'page' }, lines: 1, partial: false });
    expect(readCodeBlock(byId('hljs'), undefined, still).language).toEqual({ id: 'python', from: 'page' });
    expect(readCodeBlock(byId('shiki'), undefined, still).language).toEqual({ id: 'tsx', from: 'page' });
    expect(readCodeBlock(byId('mdn'), undefined, still).language).toEqual({ id: 'javascript', from: 'page' });
  });

  it('leaves out line numbers and a Copy button', () => {
    expect(readCodeBlock(byId('gutter'), undefined, still).text).toBe('first();\nsecond();');
    expect(readCodeBlock(byId('copy'), undefined, still).text).toBe('npm install');
  });

  it('reads an editor by its drawn lines, Monaco in the order of their top, and knows when only part is drawn', () => {
    expect(codeBlockFor(byId('cm6-line'), still)).toBe(byId('cm6'));
    expect(readCodeBlock(byId('cm6'), undefined, still)).toMatchObject({ text: 'let x = 1;\nx += 1;', partial: false, lines: 2 });
    expect(readCodeBlock(byId('cm6'), undefined, { ...still, measure: () => ({ scrollHeight: 900, clientHeight: 300 }) }).partial).toBe(true);
    expect(readCodeBlock(byId('monaco'), undefined, still).text).toBe('zero\nfirst\nsecond');
  });

  it('reads a CodePen pane by its title, else by the pane', () => {
    expect(readCodeBlock(byId('pen-css'), undefined, still).language).toEqual({ id: 'scss', from: 'page' });
    expect(readCodeBlock(byId('pen-js'), undefined, still).language).toEqual({ id: 'javascript', from: 'page' });
  });

  it('never takes inline code', () => {
    expect(codeBlockFor(byId('inline'), still)).toBeNull();
  });
});

describe('GitHub file view', () => {
  it('reads the whole file from the textarea, the language from its name, and the selected rows', () => {
    document.body.innerHTML = fixture('github.html');
    const block = codeBlockFor(byId('gh-word'), still)!;
    expect(block.contains(byId('read-only-cursor-text-area'))).toBe(true);
    const read = readCodeBlock(block, new URL('https://github.com/acme/hooks/blob/main/src/useDebounce.ts'), still);
    expect(read).toMatchObject({ fileName: 'useDebounce.ts', language: { id: 'typescript', from: 'file' }, lineAnchor: '#L3-L4', partial: false, lines: 6 });
    expect(read.text.startsWith("import { useEffect, useState } from 'react';")).toBe(true);
  });
});
