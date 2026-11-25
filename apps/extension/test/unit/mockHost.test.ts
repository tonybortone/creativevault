// The mock native host stands in for the Mac app in the end to end tests,
// so it gets its own tests: framing, the library it writes, and the process.

import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { CODE_LANGUAGES, LEGACY_KINDS, SAVE_KINDS, createSave, saveFolderName as coreFolderName, slugify as coreSlugify, validateSave } from '@creativevault/core';
import { MessageReader, encodeMessage } from '../mock-host/framing.mjs';
import { HOST_KINDS, MockLibrary, SNIPPET_EXT, parseSpaces, saveFolderName, slugify } from '../mock-host/library.mjs';
import { installHost, isMockManifest, uninstallHost } from '../mock-host/install.mjs';

const PNG_1PX = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
// The mock is plain JavaScript; its replies are loosely typed on purpose.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
const call = (lib: MockLibrary, request: object): any => lib.handle(request);
const temp = () => mkdtempSync(join(process.env.CV_TEST_TMP ?? tmpdir(), 'cv-unit-'));

describe('framing', () => {
  it('round trips messages split across chunks', () => {
    const frames = Buffer.concat([encodeMessage({ type: 'ping' }), encodeMessage({ text: 'héllo ✨' })]);
    const reader = new MessageReader();
    const out = [...reader.push(frames.subarray(0, 3)), ...reader.push(frames.subarray(3, 20)), ...reader.push(frames.subarray(20))];
    expect(out).toEqual([{ value: { type: 'ping' } }, { value: { text: 'héllo ✨' } }]);
  });

  it('refuses a length over the limit before reading the body', () => {
    const reader = new MessageReader(10);
    const value = { long: 'x'.repeat(20) };
    expect(reader.push(encodeMessage(value))).toEqual([{ error: 'too_big', length: JSON.stringify(value).length }]);
    expect(reader.push(Buffer.from('more'))).toEqual([]);
  });
});

describe('mock library', () => {
  it('names folders exactly like packages/core', () => {
    for (const title of ['Linear hero', 'Café & Co', '', 'x'.repeat(90), 'Ünïcödé — test', 'Brand, DesignCheer']) {
      const id = '01JD8ZQ4X8ABCDEFGHJKMNPQRS';
      const createdAt = new Date(2026, 10, 13);
      expect(saveFolderName({ title, id, createdAt })).toBe(coreFolderName({ title, id, createdAt }));
      expect(slugify(title)).toBe(coreSlugify(title));
    }
  });

  it('starts empty, like the real app before its setup flow', () => {
    const lib = new MockLibrary(temp());
    expect(call(lib, { type: 'ping' })).toEqual({ ok: true, version: '1', freeSavesLeft: 20, kinds: HOST_KINDS });
    expect(call(lib, { type: 'listSpaces' })).toEqual({ ok: true, spaces: [] });
    expect(parseSpaces('')).toEqual([]);
    expect(parseSpaces(' Web:pink , Type ')).toEqual([
      { name: 'Web', colour: 'pink' },
      { name: 'Type', colour: 'blue' },
    ]);
  });

  it('creates only the spaces it is given, writes saves and counts them', () => {
    const lib = new MockLibrary(temp(), { freeSaves: 2, spaces: parseSpaces('Inspiration,Brand moodboard:pink,Landing pages:green') });
    expect(call(lib, { type: 'ping' })).toEqual({ ok: true, version: '1', freeSavesLeft: 2, kinds: HOST_KINDS });
    const spaces = call(lib, { type: 'listSpaces' });
    expect(spaces.spaces.map((s: { folder: string }) => s.folder)).toEqual(['brand-moodboard', 'inspiration', 'landing-pages']);

    const save = createSave({ kind: 'section', title: 'Hero', url: 'https://example.com', space: 'inspiration', files: { screenshot: 'screenshot.png', html: 'code/index.html', css: 'code/styles.css' } });
    const reply = call(lib, { type: 'save', save, files: { screenshot: PNG_1PX, html: '<p>hi</p>' } });
    expect(reply).toMatchObject({ ok: true, id: save.id });
    const dir = join(lib.root, reply.path);
    expect(readdirSync(dir).sort()).toEqual(['code', 'save.json', 'screenshot.png']);
    const written = JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8'));
    // css was listed but not sent, so it is not in the files list.
    expect(written.files).toEqual({ screenshot: 'screenshot.png', html: 'code/index.html' });
    expect(readFileSync(join(dir, 'screenshot.png')).subarray(1, 4).toString()).toBe('PNG');

    // A retry with the same id answers with the same folder.
    expect(call(lib, { type: 'save', save, files: {} })).toEqual(reply);
    expect(call(lib, { type: 'ping' }).freeSavesLeft).toBe(1);
  });

  it('answers with the contract error codes', () => {
    const lib = new MockLibrary(temp(), { freeSaves: 1, spaces: [{ name: 'Inspiration' }] });
    const save = (space = 'inspiration') => createSave({ kind: 'link', title: 'L', url: 'https://example.com', space });
    expect(call(lib, { type: 'save', save: save('nope'), files: {} })).toMatchObject({ ok: false, error: { code: 'no_space' } });
    expect(call(lib, { type: 'save', save: save('../escape'), files: {} })).toMatchObject({ ok: false, error: { code: 'no_space' } });
    // 50 MB in all, as the Swift host; a 4 MB stylesheet is fine.
    const big = 'x'.repeat(26 * 1024 * 1024);
    expect(call(lib, { type: 'save', save: save(), files: { html: big, css: big } })).toMatchObject({ ok: false, error: { code: 'too_big' } });
    expect(call(lib, { type: 'save', save: save(), files: {} })).toMatchObject({ ok: true });
    expect(call(lib, { type: 'save', save: save(), files: {} })).toMatchObject({ ok: false, error: { code: 'trial_ended' } });
    mkdirSync(lib.mockDir, { recursive: true });
    writeFileSync(join(lib.mockDir, 'fail'), 'write_failed\n');
    expect(call(lib, { type: 'save', save: save(), files: {} })).toMatchObject({ ok: false, error: { code: 'write_failed' } });
    expect(call(lib, { type: 'nope' })).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    expect(call(lib, {})).toMatchObject({ ok: false, error: { code: 'bad_request', message: 'The message has no type.' } });
  });

  it('follows the Swift host: schema errors, half emoji, folder names', () => {
    const lib = new MockLibrary(temp(), { spaces: [{ name: 'Inspiration' }] });
    const base = createSave({ kind: 'link', title: 'Linear hero', url: 'https://linear.app', space: 'inspiration', now: new Date(2026, 10, 13, 9) });
    expect(call(lib, { type: 'save', save: { ...base, source: { ...base.source, domain: '' } }, files: {} })).toMatchObject({ error: { code: 'bad_request' } });
    expect(call(lib, { type: 'save', save: { ...base, title: 'x'.repeat(201) }, files: {} })).toMatchObject({ error: { code: 'bad_request' } });
    expect(call(lib, { type: 'save', save: { ...base, title: `${'😀'.repeat(3)}\ud83d` }, files: {} })).toMatchObject({
      error: { code: 'bad_request', message: 'The message is not a JSON object.' },
    });
    const reply = call(lib, { type: 'save', save: base, files: {} });
    expect(reply.path).toBe(`spaces/inspiration/2026-11-13-linear-hero-${base.id.toUpperCase()}`);
  });

  it('counts saves ever made, and a retry with the same id counts nothing', () => {
    const lib = new MockLibrary(temp(), { freeSaves: 2, spaces: parseSpaces('One,Two') });
    const first = createSave({ kind: 'link', title: 'A', url: 'https://a.com', space: 'one' });
    const reply = call(lib, { type: 'save', save: first, files: {} });
    expect(call(lib, { type: 'save', save: first, files: {} })).toEqual(reply);
    expect(call(lib, { type: 'ping' }).freeSavesLeft).toBe(1);
    // Deleting the save gives nothing back.
    rmSync(join(lib.root, reply.path), { recursive: true });
    expect(call(lib, { type: 'ping' }).freeSavesLeft).toBe(1);
    // The same id in another space is a new save (docs/messaging.md, open point).
    expect(call(lib, { type: 'save', save: { ...first, space: 'two' }, files: {} })).toMatchObject({ ok: true, path: expect.stringContaining('spaces/two/') });
    expect(call(lib, { type: 'ping' }).freeSavesLeft).toBe(0);
    // The retry check comes before the trial check.
    expect(call(lib, { type: 'save', save: { ...first, space: 'two' }, files: {} })).toMatchObject({ ok: true });
    expect(call(lib, { type: 'save', save: createSave({ kind: 'link', title: 'B', url: 'https://b.com', space: 'one' }), files: {} })).toMatchObject({
      error: { code: 'trial_ended' },
    });
  });

  it('answers library_missing until the library folder exists, and pings anyway', () => {
    const root = join(temp(), 'not-chosen-yet');
    const lib = new MockLibrary(root);
    const save = createSave({ kind: 'link', title: 'A', url: 'https://a.com', space: 'one' });
    expect(call(lib, { type: 'ping' })).toEqual({ ok: true, version: '1', freeSavesLeft: 20, kinds: HOST_KINDS });
    expect(call(lib, { type: 'listSpaces' })).toMatchObject({ ok: false, error: { code: 'library_missing' } });
    expect(call(lib, { type: 'save', save, files: {} })).toMatchObject({ ok: false, error: { code: 'library_missing' } });
    lib.log({ note: 'never creates the library' });
    expect(existsSync(root)).toBe(false);
  });

  it('writes the favicon and names it in source.favicon, like the Swift host', () => {
    const lib = new MockLibrary(temp(), { spaces: [{ name: 'One' }] });
    const save = createSave({ kind: 'link', title: 'A', url: 'https://a.com', space: 'one' });
    const reply = call(lib, { type: 'save', save, files: { favicon: PNG_1PX } });
    const dir = join(lib.root, reply.path);
    expect(readdirSync(dir).sort()).toEqual(['favicon.png', 'save.json']);
    expect(JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8')).source.favicon).toBe('favicon.png');
  });

  it('writes the original image and the font files, like the Swift host', () => {
    const lib = new MockLibrary(temp(), { spaces: [{ name: 'One' }] });
    const font = (name: string, type = 'font/woff2') => ({ name, data: `data:${type};base64,${Buffer.from('wOF2 font bytes').toString('base64')}` });
    const image = createSave({ kind: 'image', title: 'Poster', url: 'https://a.com', space: 'one' });
    const reply = call(lib, { type: 'save', save: image, files: { image: PNG_1PX, preview: PNG_1PX } });
    const dir = join(lib.root, reply.path);
    expect(readdirSync(dir).sort()).toEqual(['image.png', 'preview.webp', 'save.json']);
    expect(JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8')).files.image).toBe('image.png');

    const fonts = createSave({ kind: 'font', title: 'Fonts', url: 'https://a.com', space: 'one' });
    const saved = call(lib, { type: 'save', save: fonts, files: { fonts: [font('Inter-Bold.woff2'), font('Inter-Regular.woff2')] } });
    expect(readdirSync(join(lib.root, saved.path, 'fonts')).sort()).toEqual(['Inter-Bold.woff2', 'Inter-Regular.woff2']);
    expect(JSON.parse(readFileSync(join(lib.root, saved.path, 'save.json'), 'utf8')).files.fonts).toEqual(['fonts/Inter-Bold.woff2', 'fonts/Inter-Regular.woff2']);

    const again = (files: object) => call(lib, { type: 'save', save: createSave({ kind: 'font', title: 'F', url: 'https://a.com', space: 'one' }), files });
    expect(again({ fonts: [font('../evil.woff2')] })).toMatchObject({ error: { code: 'bad_request' } });
    expect(again({ fonts: [font('A.woff2', 'font/ttf')] })).toMatchObject({ error: { code: 'bad_request' } });
    expect(again({ fonts: [font('A.woff2'), font('a.woff2')] })).toMatchObject({ error: { code: 'bad_request' } });
    expect(again({ fonts: Array.from({ length: 11 }, (_, i) => font(`F${i}.woff2`)) })).toMatchObject({ error: { code: 'too_big' } });
    expect(again({ image: 'data:text/html,hi' })).toMatchObject({ error: { code: 'bad_request' } });
    expect(again({ fonts: [font('A:b.woff2')] })).toMatchObject({ error: { code: 'bad_request' } });
    // Bytes must match the type, as the Swift host checks.
    expect(again({ fonts: [{ name: 'A.woff2', data: `data:font/woff2;base64,${Buffer.from('<html>').toString('base64')}` }] })).toMatchObject({ error: { code: 'bad_request' } });
    expect(again({ image: `data:image/png;base64,${Buffer.from('GIF89a').toString('base64')}` })).toMatchObject({ error: { code: 'bad_request' } });
  });

  it('makes a space like the app: trimmed, next colour, never twice ignoring case', () => {
    const root = temp();
    const lib = new MockLibrary(root, { spaces: [{ name: 'Inspiration', colour: 'blue' }] });
    lib.ensure();
    const made = call(lib, { type: 'createSpace', name: '  Moodboard ' });
    expect(made).toEqual({ ok: true, created: true, space: { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 0 } });
    expect(JSON.parse(readFileSync(join(root, 'spaces', 'moodboard', 'space.json'), 'utf8'))).toMatchObject({ name: 'Moodboard', colour: 'pink' });
    // The same name in other letters gives back the space that is there.
    expect(call(lib, { type: 'createSpace', name: 'moodBOARD' })).toEqual({ ok: true, created: false, space: { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 0 } });
    for (const name of ['', '   ', 'x'.repeat(101), 'a\u0007b', 42]) expect(call(lib, { type: 'createSpace', name }).error.code).toBe('bad_request');
    rmSync(root, { recursive: true, force: true });
    expect(call(new MockLibrary(join(temp(), 'missing')), { type: 'createSpace', name: 'Moodboard' }).error.code).toBe('library_missing');
  });

  it('opens only CreativeVault links, and records the ping with its shortcut', () => {
    const root = temp();
    const lib = new MockLibrary(root);
    for (const url of ['creativevault://open', 'creativevault://settings', 'creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS']) expect(call(lib, { type: 'open', url })).toEqual({ ok: true });
    for (const url of ['https://example.com', 'creativevault://save/x', 'file:///etc/passwd', 'creativevault://open/../x']) expect(call(lib, { type: 'open', url }).error.code).toBe('bad_request');
    const opened = readFileSync(join(root, '.mock', 'opened.jsonl'), 'utf8').trim().split('\n').map((l) => JSON.parse(l).url);
    expect(opened).toEqual(['creativevault://open', 'creativevault://settings', 'creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS']);
    const status = () => JSON.parse(readFileSync(join(root, '.mock', 'extension.json'), 'utf8'));
    call(lib, { type: 'ping', shortcut: '⌃⇧C' });
    expect(status()).toMatchObject({ shortcut: '⌃⇧C' });
    // A ping that does not say keeps it; one over 32 characters is ignored; "" clears it.
    call(lib, { type: 'ping' });
    expect(status()).toMatchObject({ shortcut: '⌃⇧C' });
    call(lib, { type: 'ping', shortcut: 'x'.repeat(33) });
    expect(status()).toMatchObject({ shortcut: '⌃⇧C' });
    call(lib, { type: 'ping', shortcut: '⌥⇧P' });
    expect(status()).toMatchObject({ shortcut: '⌥⇧P' });
    call(lib, { type: 'ping', shortcut: '' });
    expect(status().shortcut).toBeUndefined();
    expect(status().lastSeen).toMatch(/^\d{4}-/);
    rmSync(root, { recursive: true, force: true });
  });

  it('leaves out freeSavesLeft once licensed', () => {
    expect(call(new MockLibrary(temp(), { licensed: true }), { type: 'ping' })).toEqual({ ok: true, version: '1', kinds: HOST_KINDS });
  });
});

describe('mock host process', () => {
  it('installs, answers one request per run like Chrome expects, and uninstalls', async () => {
    const base = temp();
    const dir = join(base, 'NativeMessagingHosts');
    const { manifest, launcher } = installHost({ dir, library: join(base, 'library'), env: { CV_MOCK_SPACES: 'One,Two:pink,Three:green' } });
    const json = JSON.parse(readFileSync(manifest, 'utf8'));
    expect(json).toMatchObject({ name: 'com.designcheer.creativevault', type: 'stdio', path: launcher, allowed_origins: ['chrome-extension://mlpepodlbdlfobmbcnfmamochhhnohgg/'] });

    const ask = (message: object) =>
      new Promise<unknown[]>((resolve, reject) => {
        const child = spawn(launcher, ['chrome-extension://mlpepodlbdlfobmbcnfmamochhhnohgg/']);
        const reader = new MessageReader();
        const replies: unknown[] = [];
        child.stdout.on('data', (c: Buffer) => replies.push(...reader.push(c).map((m: { value?: unknown }) => m.value)));
        child.on('error', reject);
        child.on('exit', () => resolve(replies));
        child.stdin.end(encodeMessage(message));
      });

    expect(await ask({ type: 'ping' })).toEqual([{ ok: true, version: '1', freeSavesLeft: 20, kinds: HOST_KINDS }]);
    const [spaces] = (await ask({ type: 'listSpaces' })) as { spaces: unknown[] }[];
    expect(spaces!.spaces).toHaveLength(3);
    expect(existsSync(join(base, 'library', '.mock', 'log.jsonl'))).toBe(true);

    // Never replaces a host that is not the mock.
    writeFileSync(manifest, JSON.stringify({ name: 'com.designcheer.creativevault', description: 'The real app', path: '/Applications/x' }));
    expect(isMockManifest(dir)).toBe(false);
    expect(() => installHost({ dir, library: join(base, 'library') })).toThrow(/different/);
    expect(() => uninstallHost(dir)).toThrow(/not the mock/);
    installHost({ dir, library: join(base, 'library'), force: true });
    uninstallHost(dir);
    expect(existsSync(manifest)).toBe(false);
  });

  it('with fixed, keeps its library even when the environment names another', async () => {
    const base = temp();
    const library = join(base, 'library');
    const decoy = join(base, 'decoy');
    const { launcher } = installHost({ dir: join(base, 'NativeMessagingHosts'), library, fixed: true, env: { CREATIVEVAULT_LIBRARY: library } });
    expect(readFileSync(launcher, 'utf8')).toContain(`export CV_MOCK_LIBRARY='${library}'`);

    const replies = await new Promise<unknown[]>((resolve, reject) => {
      const child = spawn(launcher, ['chrome-extension://mlpepodlbdlfobmbcnfmamochhhnohgg/'], { env: { ...process.env, CV_MOCK_LIBRARY: decoy, CREATIVEVAULT_LIBRARY: decoy } });
      const reader = new MessageReader();
      const out: unknown[] = [];
      child.stdout.on('data', (c: Buffer) => out.push(...reader.push(c).map((m: { value?: unknown }) => m.value)));
      child.on('error', reject);
      child.on('exit', () => resolve(out));
      child.stdin.end(encodeMessage({ type: 'listSpaces' }));
    });
    expect(replies).toHaveLength(1);
    expect(existsSync(join(library, '.mock', 'log.jsonl'))).toBe(true);
    expect(existsSync(decoy)).toBe(false);
  });
});

describe('mock host save kinds', () => {
  const library = (options: object = {}) => {
    const lib = new MockLibrary(temp(), { spaces: parseSpaces('Inspiration'), ...options });
    call(lib, { type: 'listSpaces' });
    return lib;
  };
  const prompt = (extra: object = {}) =>
    createSave({ kind: 'prompt', title: 'Neon fox', url: 'https://www.midjourney.com/jobs/1', space: 'inspiration', prompt: { tool: 'midjourney', format: 'text' }, ...extra });
  const saved = (lib: MockLibrary, reply: { path: string }) => JSON.parse(readFileSync(join((lib as unknown as { root: string }).root, reply.path, 'save.json'), 'utf8'));

  it('lists every kind but board, note and book in its ping, like the Swift host, and nothing as a 1.0 app', () => {
    expect(HOST_KINDS).toEqual(SAVE_KINDS.filter((k) => k !== 'board' && k !== 'note' && k !== 'book'));
    expect(call(library({ legacy: true }), { type: 'ping' })).not.toHaveProperty('kinds');
    expect(LEGACY_KINDS.every((k) => HOST_KINDS.includes(k))).toBe(true);
  });

  it('writes a prompt’s text and results, sets nextResult and shows the first result', () => {
    const lib = library();
    const reply = call(lib, { type: 'save', save: prompt(), files: { text: 'a neon fox\r\nrim light', results: [PNG_1PX, PNG_1PX] } });
    expect(reply).toMatchObject({ ok: true });
    const dir = join((lib as unknown as { root: string }).root, reply.path);
    expect(readFileSync(join(dir, 'prompt.txt'), 'utf8')).toBe('a neon fox\nrim light');
    const save = saved(lib, reply);
    expect(save.files).toEqual({ text: 'prompt.txt', results: ['results/1.png', 'results/2.png'], preview: 'results/1.png' });
    expect(save.prompt).toEqual({ tool: 'midjourney', format: 'text', nextResult: 3 });
    expect(validateSave(save)).toEqual([]);
  });

  it('writes Markdown prompts to prompt.md and code to code/snippet.<ext>', () => {
    const lib = library();
    const md = call(lib, { type: 'save', save: prompt({ title: 'Skill', prompt: { format: 'markdown' } }), files: { text: '# Skill' } });
    expect(saved(lib, md).files).toEqual({ text: 'prompt.md' });
    const code = createSave({ kind: 'code', title: 'useDebounce', url: 'https://github.com/a/b', space: 'inspiration', code: { language: 'typescript', lines: 1 } });
    const reply = call(lib, { type: 'save', save: code, files: { text: 'export const x = 1;' } });
    expect(saved(lib, reply).files).toEqual({ text: 'code/snippet.ts' });
  });

  it('names snippets with the extensions of the core language table', () => {
    expect(SNIPPET_EXT).toEqual(Object.fromEntries(CODE_LANGUAGES.map((l) => [l.id, l.ext])));
  });

  it('refuses a board, and a prompt or code save without its text', () => {
    const lib = library();
    const board = createSave({ kind: 'board', title: 'Mira', url: 'file:board', space: 'inspiration', board: {} });
    expect(call(lib, { type: 'save', save: board, files: {} })).toMatchObject({ ok: false, error: { code: 'bad_request', message: 'Boards are made in the CreativeVault app.' } });
    // Notes are written in the app, never sent by the extension.
    const note = createSave({ kind: 'note', title: 'Ideas', url: 'file:note', space: 'inspiration' });
    expect(call(lib, { type: 'save', save: note, files: { text: '# Ideas' } })).toMatchObject({ ok: false, error: { code: 'bad_request', message: 'Notes are written in the CreativeVault app.' } });
    // Books are added in the app, never sent by the extension.
    const book = createSave({ kind: 'book', title: 'Dune', url: 'file:book', space: 'inspiration' });
    expect(call(lib, { type: 'save', save: book, files: { text: '# Dune' } })).toMatchObject({ ok: false, error: { code: 'bad_request', message: 'Books are added in the CreativeVault app.' } });
    expect(call(lib, { type: 'save', save: prompt(), files: {} })).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    expect(call(lib, { type: 'save', save: prompt(), files: { text: 'x', results: ['data:text/html;base64,PGI+'] } })).toMatchObject({ ok: false, error: { code: 'bad_request' } });
  });

  it('as a 1.0 app, writes a prompt without its text, as an older app would', () => {
    const lib = library({ legacy: true });
    const reply = call(lib, { type: 'save', save: prompt(), files: { text: 'a neon fox' } });
    expect(reply).toMatchObject({ ok: true });
    expect(saved(lib, reply)).not.toHaveProperty('files');
  });
});

describe('mock host video', () => {
  it('writes a Motion recording as motion.<ext> and names it in motion.video, like the Swift host', () => {
    const root = mkdtempSync(join(tmpdir(), 'cv-mock-video-'));
    try {
      const lib = new MockLibrary(root, { spaces: parseSpaces('Inspiration:blue') });
      const save = { ...createSave({ kind: 'motion', title: 'Hero', url: 'https://example.com/', space: 'inspiration', now: new Date(0) }), motion: { duration: 240 } };
      // The first bytes of an MP4 file: a box size, then ftyp.
      const mp4 = Buffer.from([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6f, 0x6d, 0, 0, 2, 0]);
      const reply = lib.handle({ type: 'save', save: { ...save, files: { video: 'motion.mp4' } }, files: { video: `data:video/mp4;base64,${mp4.toString('base64')}` } });
      expect(reply).toMatchObject({ ok: true });
      const dir = join(root, 'spaces', 'inspiration', readdirSync(join(root, 'spaces', 'inspiration')).find((f) => !f.endsWith('.json'))!);
      expect(readFileSync(join(dir, 'motion.mp4'))).toEqual(mp4);
      const written = JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8'));
      expect(written.files.video).toBe('motion.mp4');
      expect(written.motion).toEqual({ duration: 240, video: 'motion.mp4' });
      // Not a video: refused.
      expect(lib.handle({ type: 'save', save: { ...save, id: '01ARZ3NDEKTSV4RRFFQ69G5FAW' }, files: { video: 'data:image/png;base64,AAAA' } })).toMatchObject({ ok: false, error: { code: 'bad_request' } });
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
});
