// The prompt, code and board kinds (save-kinds 1 and 2). Every case in
// schema/fixtures/*.json runs through its TypeScript function here; the Mac
// app's SharedFixtureTests run the same cases in Swift, so the two agree.

import { readFileSync } from 'node:fs';
import {
  appAcceptsKind,
  codeTitle,
  copyForAI,
  createSave,
  describeHostError,
  detectLanguage,
  filesBytes,
  fillPrompt,
  fitFiles,
  languageFromFileName,
  languageFromHint,
  languageName,
  locateText,
  looksLikeCode,
  maskSecrets,
  parseHighlights,
  parsePingReply,
  promptSkill,
  promptTitle,
  promptVariables,
  renderHighlights,
  saveRequest,
  scrubUrl,
  secretSpans,
  textPath,
  textTooLong,
  toolForDomain,
  toolName,
  validateSave,
  LEGACY_KINDS,
  SAVE_KINDS,
  type Save,
} from '../src/index';

const fixture = <T>(name: string): T[] => JSON.parse(readFileSync(new URL(`../../../schema/fixtures/${name}`, import.meta.url), 'utf8')).cases;

describe('shared fixtures', () => {
  // Copy for AI by what a save is: code for saves with code inside, the link
  // alone for an animation, the title and link for links, posts, videos and images.
  type KindCase = { name: string; save: Save; html?: string; css?: string; attached: boolean; markdown: string };
  it.each(fixture<KindCase>('copy-for-ai-kinds.json').map((c) => [c.name, c] as const))('Copy for AI by kind: %s', (_name, c) => {
    expect(copyForAI(c.save, { html: c.html, css: c.css, screenshot: c.attached })).toBe(c.markdown);
  });

  type VariableCase = { name: string; text: string; format: 'text' | 'markdown'; variables: { key: string; name: string; count: number }[]; fill?: { values: Record<string, string>; text: string } };
  it.each(fixture<VariableCase>('prompt-variables.json').map((c) => [c.name, c] as const))('prompt variables: %s', (_name, c) => {
    expect(promptVariables(c.text, c.format)).toEqual(c.variables);
    if (c.fill) expect(fillPrompt(c.text, c.format, c.fill.values)).toBe(c.fill.text);
  });

  type LanguageCase = { name: string; check: 'hint' | 'fileName' | 'detect' | 'looksLikeCode' | 'languageName'; input: string; expected: string | boolean | null };
  it.each(fixture<LanguageCase>('code-language.json').map((c) => [c.name, c] as const))('code language: %s', (_name, c) => {
    const run = { hint: languageFromHint, fileName: languageFromFileName, detect: detectLanguage, looksLikeCode, languageName }[c.check];
    expect(run(c.input)).toBe(c.expected);
  });

  type TitleCase = { name: string; for: 'prompt' | 'code'; text: string; format?: 'text' | 'markdown'; language?: string; fileName?: string; title: string };
  it.each(fixture<TitleCase>('text-titles.json').map((c) => [c.name, c] as const))('title: %s', (_name, c) => {
    const title = c.for === 'prompt' ? promptTitle(c.text, c.format ?? 'text', promptSkill(c.text)) : codeTitle(c.text, c.language ?? 'text', c.fileName);
    expect(title).toBe(c.title);
  });

  type FrontMatterCase = { name: string; text: string; skill: { name: string; description: string } | null };
  it.each(fixture<FrontMatterCase>('front-matter.json').map((c) => [c.name, c] as const))('front matter: %s', (_name, c) => {
    expect(promptSkill(c.text)).toEqual(c.skill);
  });

  type SecretCase = { name: string; text: string; masked: string };
  it.each(fixture<SecretCase>('secrets.json').map((c) => [c.name, c] as const))('secrets: %s', (_name, c) => {
    expect(maskSecrets(c.text)).toBe(c.masked);
    // The spans are not part of the contract, but they never overlap.
    const spans = secretSpans(c.text);
    spans.forEach(([, end], i) => expect(i + 1 < spans.length ? end <= spans[i + 1]![0] : true).toBe(true));
  });

  type ToolCase = { name: string; prompt: { tool?: string; toolName?: string }; toolName: string | null };
  it.each(fixture<ToolCase>('tool-names.json').map((c) => [c.name, c] as const))('tool name: %s', (_name, c) => {
    expect(toolName({ prompt: c.prompt })).toBe(c.toolName);
  });

  type UrlCase = { name: string; url: string; unchanged?: boolean; params?: string[]; fragment?: boolean };
  it.each(fixture<UrlCase>('scrub-url.json').map((c) => [c.name, c] as const))('scrubbed address: %s', (_name, c) => {
    const out = scrubUrl(c.url);
    if (c.unchanged) return expect(out).toBe(c.url);
    const url = new URL(out);
    expect([...url.searchParams.keys()]).toEqual(c.params);
    expect(url.hash !== '').toBe(c.fragment);
  });
});

describe('tools', () => {
  it('finds the tool of a page, the most specific domain first', () => {
    expect(toolForDomain('www.midjourney.com')).toBe('midjourney');
    expect(toolForDomain('sora.chatgpt.com')).toBe('sora');
    expect(toolForDomain('chatgpt.com')).toBe('chatgpt');
    expect(toolForDomain('labs.google')).toBe('veo');
    expect(toolForDomain('example.com')).toBeNull();
  });

  it('shows a tool by its name, toolName, or its id with a capital', () => {
    expect(toolName({ prompt: { tool: 'midjourney' } })).toBe('Midjourney');
    expect(toolName({ prompt: { tool: 'other', toolName: 'Ideogram' } })).toBe('Ideogram');
    expect(toolName({ prompt: { tool: 'flux' } })).toBe('Flux');
    expect(toolName({ prompt: {} })).toBeNull();
  });
});

const base = { title: 'Neon fox portrait', url: 'https://www.midjourney.com/jobs/7c1e', space: 'inspiration', now: new Date('2026-11-15T10:04:00Z') };

describe('the new kinds in a save', () => {
  it('createSave keeps prompt, code and board and drops what is empty', () => {
    const prompt = createSave({
      ...base,
      kind: 'prompt',
      files: { text: 'prompt.txt', results: [] },
      prompt: { tool: 'midjourney', format: 'text', settings: [{ key: 'seed', value: '1234' }], variables: [], skill: {} },
    });
    expect(prompt.prompt).toEqual({ tool: 'midjourney', format: 'text', settings: [{ key: 'seed', value: '1234' }] });
    expect(prompt.files).toEqual({ text: 'prompt.txt' });
    expect(validateSave(prompt)).toEqual([]);
    const code = createSave({ ...base, kind: 'code', title: 'useDebounce', code: { language: 'typescript', languageFrom: 'file', lines: 24 } });
    expect(code.code).toEqual({ language: 'typescript', languageFrom: 'file', lines: 24 });
    // A board with no pictures yet is still a board.
    const board = createSave({ ...base, kind: 'board', url: 'file:board', board: {} });
    expect(board.board).toEqual({});
    expect(validateSave(board)).toEqual([]);
  });

  it('every kind is known, and the ten older kinds are the ones every app writes', () => {
    expect([...SAVE_KINDS].slice(-5)).toEqual(['prompt', 'code', 'board', 'note', 'book']);
    expect([...LEGACY_KINDS]).toEqual(SAVE_KINDS.slice(0, 10));
  });

  it('names a new text by kind, format and language', () => {
    expect(textPath({ kind: 'prompt' })).toBe('prompt.txt');
    expect(textPath({ kind: 'prompt', prompt: { format: 'markdown' } })).toBe('prompt.md');
    expect(textPath({ kind: 'code', code: { language: 'typescript' } })).toBe('code/snippet.ts');
    expect(textPath({ kind: 'code', code: { language: 'klingon' } })).toBe('code/snippet.txt');
    expect(textPath({ kind: 'section' })).toBeNull();
  });

  it('finds the text: files.text, else prompt.md, prompt.txt, then the snippet', () => {
    const on = (...paths: string[]) => (p: string) => paths.includes(p);
    expect(locateText({ files: { text: 'prompt.txt' } }, on('prompt.txt', 'prompt.md'))).toBe('prompt.txt');
    expect(locateText({ files: { text: 'prompt.txt' } }, on('prompt.md'))).toBe('prompt.md');
    expect(locateText({ code: { language: 'swift' } }, on('code/snippet.swift'))).toBe('code/snippet.swift');
    expect(locateText({}, on('code/snippet.rs'))).toBe('code/snippet.rs');
    expect(locateText({}, on())).toBeNull();
  });

  it('knows when a text is too long to send', () => {
    expect(textTooLong('prompt', 'x'.repeat(1_000_000))).toBe(false);
    expect(textTooLong('prompt', 'x'.repeat(1_000_001))).toBe(true);
    expect(textTooLong('code', 'x'.repeat(1_000_001))).toBe(false);
    // Bytes, not characters: é is two.
    expect(textTooLong('prompt', 'é'.repeat(500_001))).toBe(true);
    expect(textTooLong('section', 'x'.repeat(3_000_000))).toBe(false);
  });
});

describe('ping kinds', () => {
  it('keeps kinds as strings, at most 64, and ignores anything that is not a list', () => {
    expect(parsePingReply({ ok: true, version: '1', kinds: ['section', 'prompt', 3] })).toEqual({ ok: true, version: '1', kinds: ['section', 'prompt'] });
    expect((parsePingReply({ ok: true, version: '1', kinds: Array.from({ length: 70 }, (_, i) => `k${i}`) }) as { kinds: string[] }).kinds).toHaveLength(64);
    expect(parsePingReply({ ok: true, version: '1', kinds: 'prompt' })).toEqual({ ok: true, version: '1' });
  });

  it('sends a kind only to an app that lists it', () => {
    expect(appAcceptsKind({ kinds: ['section', 'prompt', 'code'] }, 'prompt')).toBe(true);
    expect(appAcceptsKind({ kinds: ['section', 'prompt', 'code'] }, 'board')).toBe(false);
    // An app without kinds writes the ten older kinds only.
    expect(appAcceptsKind({}, 'section')).toBe(true);
    expect(appAcceptsKind({}, 'prompt')).toBe(false);
  });
});

/** A data URL that decodes to exactly `bytes` bytes, with the padding base 64 needs. */
const dataUrl = (type: string, bytes: number) => {
  const pad = (3 - (bytes % 3)) % 3;
  return `data:${type};base64,${'A'.repeat(Math.ceil(bytes / 3) * 4 - pad)}${'='.repeat(pad)}`;
};
const MB = 1_000_000;

describe('text and results in a save request', () => {
  const save = createSave({ ...base, kind: 'prompt', files: { text: 'prompt.txt' } });

  it('saveRequest keeps text and results, and filesBytes counts both', () => {
    const files = { text: 'a {subject} portrait', results: [dataUrl('image/png', 300)] };
    expect(saveRequest(save, files)).toMatchObject({ type: 'save', files: { text: 'a {subject} portrait', results: [files.results[0]] } });
    expect(filesBytes(files)).toBe(20 + 300);
  });

  it('fitFiles never drops the text', () => {
    const { files, dropped } = fitFiles({ text: 'x'.repeat(2 * MB), screenshot: dataUrl('image/png', 49 * MB) });
    expect(files.text).toHaveLength(2 * MB);
    expect(dropped).toEqual(['screenshot']);
  });

  it('fitFiles keeps two of four 20 MB results', () => {
    const { files, dropped } = fitFiles({ results: Array.from({ length: 4 }, () => dataUrl('image/png', 20 * MB)) });
    expect(files.results).toHaveLength(2);
    expect(dropped).toEqual(['results', 'results']);
  });

  it('fitFiles drops the largest results first', () => {
    const results = [dataUrl('image/png', 20 * MB), dataUrl('image/png', 19 * MB), dataUrl('image/jpeg', 17 * MB), dataUrl('image/webp', 16 * MB)];
    expect(fitFiles({ results }).files.results).toEqual([results[2], results[3]]);
  });

  it('fitFiles drops a result over 20 MB, one that is not an image, and any past twelve', () => {
    expect(fitFiles({ results: [dataUrl('image/png', 21 * MB)] }).files.results).toBeUndefined();
    expect(fitFiles({ results: [dataUrl('text/html', 10)] }).dropped).toEqual(['results/1']);
    expect(fitFiles({ results: Array.from({ length: 13 }, () => dataUrl('image/png', 10)) }).files.results).toHaveLength(12);
  });

  it('after the screenshot, results go before fonts', () => {
    const font = { name: 'Inter.woff2', data: dataUrl('font/woff2', 4 * MB) };
    const { files, dropped } = fitFiles({ screenshot: dataUrl('image/png', 5 * MB), results: [dataUrl('image/png', 19 * MB), dataUrl('image/png', 18 * MB), dataUrl('image/png', 17 * MB)], fonts: [font] });
    expect(dropped).toEqual(['screenshot', 'results']);
    expect(files.fonts).toEqual([font]);
  });
});

describe('Copy for AI for the new kinds', () => {
  it('a prompt: tool, source, settings, variables, the text, results and note, secrets masked', () => {
    const save: Save = {
      ...createSave({ ...base, kind: 'prompt', note: 'For the March campaign', files: { text: 'prompt.txt', results: ['results/1.png', 'results/2.png'] } }),
      prompt: { tool: 'midjourney', format: 'text', settings: [{ key: 'aspect ratio', value: '16:9' }] },
    };
    expect(copyForAI(save, { text: 'a {subject} portrait sk-test-not-a-real-key-0000000000', screenshot: true })).toBe(
      [
        '## Neon fox portrait (prompt)',
        'Tool: Midjourney',
        'Source: https://www.midjourney.com/jobs/7c1e',
        'Settings:',
        '- aspect ratio: 16:9',
        'Variables: subject',
        '```text',
        'a {subject} portrait [secret removed]',
        '```',
        'Results: 2 images, attached as one sheet',
        'Note: For the March campaign',
        '',
      ].join('\n'),
    );
    expect(copyForAI(save, { text: 'x', screenshot: false })).toContain('Results: 2 images\n');
  });

  it('a skill: (skill), a Description line, a Markdown fence', () => {
    const save: Save = { ...createSave({ ...base, kind: 'prompt', title: 'brand-voice', url: 'file:///skills/SKILL.md' }), prompt: { tool: 'claude', format: 'markdown', skill: { name: 'brand-voice', description: 'Writes in the brand voice' } } };
    const md = copyForAI(save, { text: '# Voice' });
    expect(md.split('\n').slice(0, 3)).toEqual(['## brand-voice (skill)', `Tool: ${toolName(save)}`, 'Description: Writes in the brand voice']);
    expect(md).toContain('```markdown\n# Voice\n```');
  });

  it('code: language name, file name and a fence in the language', () => {
    const save: Save = { ...createSave({ ...base, kind: 'code', title: 'useDebounce', url: 'https://github.com/acme/hooks/blob/main/src/useDebounce.ts' }), code: { language: 'typescript', fileName: 'useDebounce.ts' } };
    expect(copyForAI(save, { text: 'export const x = 1;' })).toBe(
      ['## useDebounce (code)', 'Source: https://github.com/acme/hooks/blob/main/src/useDebounce.ts', 'Language: TypeScript', 'File: useDebounce.ts', '```typescript', 'export const x = 1;', '```', ''].join('\n'),
    );
  });

  it('a board: numbered captions with their sites, and the 12 picture sheet', () => {
    const items = Array.from({ length: 20 }, (_, i) => ({ file: `board/${i + 1}.jpg`, ...(i === 0 ? { caption: 'Front view', sourceURL: 'https://www.artstation.com/artwork/abc' } : {}), ...(i === 2 ? { sourceURL: 'https://pinterest.com/pin/1' } : {}) }));
    const save: Save = { ...createSave({ ...base, kind: 'board', title: 'Mira character sheet', url: 'file:board', note: 'Always the yellow scarf.' }), board: { items } };
    const lines = copyForAI(save).split('\n');
    expect(lines[0]).toBe('## Mira character sheet (board)');
    expect(lines[1]).toBe('Images: 20, the first 12 attached as one sheet numbered 1 to 12, 8 more not attached');
    expect(lines.slice(2, 5)).toEqual(['1. Front view (artstation.com)', '2. Picture', '3. Picture from pinterest.com']);
    expect(lines).toContain('20. Picture');
    expect(lines).toContain('Note: Always the yellow scarf.');
    expect(lines.some((l) => l.startsWith('Source:'))).toBe(false);
  });
});

describe('words for the new errors', () => {
  it('has words for kind_unsupported and text_too_long, and for too_big on a selection', () => {
    expect(describeHostError({ code: 'kind_unsupported', message: '' }).title).toBe('Update CreativeVault to save this');
    expect(describeHostError({ code: 'text_too_long', message: '' }).title).toBe('This text is too long');
    const selection = describeHostError({ code: 'too_big', message: '' }, 'selection');
    expect(selection.detail).not.toContain('↓');
    expect(describeHostError({ code: 'too_big', message: '' }).detail).toContain('↓');
    for (const code of ['kind_unsupported', 'text_too_long']) expect(describeHostError({ code, message: '' }).title).not.toMatch(/\.$/);
    expect(selection.title).not.toMatch(/\.$/);
  });
});

describe('notes', () => {
  const note = (extra: Partial<Save> = {}): Save => ({
    ...createSave({ ...base, kind: 'note', title: 'Shopping list', url: 'file:note', files: { text: 'note.md' } }),
    editedAt: '2026-11-16T09:30:00.000Z',
    ...extra,
  });

  it('is a kind of its own, written in the Mac app and never one of the older kinds', () => {
    expect(SAVE_KINDS).toContain('note');
    expect(LEGACY_KINDS as readonly string[]).not.toContain('note');
    // An app lists the kinds the extension may send; notes are never among them.
    expect(appAcceptsKind({}, 'note')).toBe(false);
  });

  it('keeps its text in note.md, and finds it there when files.text is missing', () => {
    expect(textPath({ kind: 'note' })).toBe('note.md');
    expect(locateText({}, (p) => p === 'note.md')).toBe('note.md');
    expect(locateText({ files: { text: 'note.md' } }, (p) => p === 'note.md')).toBe('note.md');
  });

  it('is a valid save, with the date its text was last edited', () => {
    expect(validateSave(note())).toEqual([]);
    expect(validateSave(note({ editedAt: 'yesterday' })).map((e) => e.path)).toEqual(['editedAt']);
  });

  it('Copy for AI gives the note’s own Markdown, with secrets masked', () => {
    const text = '# Shopping list\n- [ ] milk\n- [x] bread\nkey sk-test-not-a-real-key-0000000000\n';
    expect(copyForAI(note(), { text })).toBe('# Shopping list\n- [ ] milk\n- [x] bread\nkey [secret removed]\n');
    // An empty note still says what it is.
    expect(copyForAI(note(), { text: '' })).toBe('## Shopping list (note)\n');
  });
});

describe('books', () => {
  const book = (extra: Partial<Save> = {}): Save => ({
    ...createSave({ ...base, kind: 'book', title: 'Atomic Habits', url: 'file:book', files: { text: 'highlights.md', preview: 'cover.jpg' } }),
    book: { authors: ['James Clear'], status: 'reading', pages: 320, currentPage: 120, startedOn: '2026-11-01', isbn: '9780735211292', openLibrary: 'OL17930368W', year: 2018 },
    editedAt: '2026-11-25T09:30:00.000Z',
    ...extra,
  });

  it('is a kind of its own, added in the Mac app and never sent by the extension', () => {
    expect(SAVE_KINDS).toContain('book');
    expect(LEGACY_KINDS as readonly string[]).not.toContain('book');
    expect(appAcceptsKind({}, 'book')).toBe(false);
  });

  it('keeps its highlights in highlights.md, and finds them there when files.text is missing', () => {
    expect(textPath({ kind: 'book' })).toBe('highlights.md');
    expect(locateText({}, (p) => p === 'highlights.md')).toBe('highlights.md');
  });

  it('is a valid save with its details, and refuses details that are not', () => {
    expect(validateSave(book())).toEqual([]);
    const paths = (b: Record<string, unknown>) => validateSave(book({ book: b as Save['book'] })).map((e) => e.path);
    expect(paths({ status: 'abandoned' })).toEqual([]);
    expect(paths({ status: 'to read' })).toEqual(['book.status']);
    expect(paths({ status: '' })).toEqual(['book.status']);
    expect(paths({ pages: 0 })).toEqual(['book.pages']);
    expect(paths({ currentPage: -1 })).toEqual(['book.currentPage']);
    expect(paths({ percent: 101 })).toEqual(['book.percent']);
    expect(paths({ startedOn: '1 November' })).toEqual(['book.startedOn']);
    expect(paths({ finishedOn: '2026-11-01T10:00:00Z' })).toEqual(['book.finishedOn']);
    expect(paths({ isbn: '978-0735211292' })).toEqual(['book.isbn']);
    expect(paths({ openLibrary: '/works/OL1W' })).toEqual(['book.openLibrary']);
    expect(paths({ authors: ['', 'B'] })).toEqual(['book.authors']);
    expect(paths({ year: 2018.5 })).toEqual(['book.year']);
    expect(validateSave(book({ book: [] as unknown as Save['book'] })).map((e) => e.path)).toEqual(['book']);
  });

  type ParseCase = { name: string; markdown: string; highlights: unknown[] };
  type RenderCase = { name: string; title: string; authors: string[]; highlights: Parameters<typeof renderHighlights>[2]; markdown: string };
  const highlights = JSON.parse(readFileSync(new URL('../../../schema/fixtures/highlights-markdown.json', import.meta.url), 'utf8')) as { parse: ParseCase[]; render: RenderCase[] };

  it.each(highlights.parse.map((c) => [c.name, c] as const))('highlights.md parse: %s', (_name, c) => {
    expect(parseHighlights(c.markdown)).toEqual(c.highlights);
  });

  it.each(highlights.render.map((c) => [c.name, c] as const))('highlights.md render: %s', (_name, c) => {
    const markdown = renderHighlights(c.title, c.authors, c.highlights);
    expect(markdown).toBe(c.markdown);
    // What it writes reads back the same, with the page's dot made a space.
    expect(parseHighlights(markdown).map((h) => h.text)).toEqual(c.highlights.map((h) => h.text));
  });

  type CopyCase = { name: string; title: string; book: Save['book']; text: string; markdown: string };
  it.each(fixture<CopyCase>('book-copy-for-ai.json').map((c) => [c.name, c] as const))('Copy for AI: %s', (_name, c) => {
    expect(copyForAI(book({ title: c.title, book: c.book }), { text: c.text })).toBe(c.markdown);
  });
});
