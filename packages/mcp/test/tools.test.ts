import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Library, chosenLibrary } from '../src/library';
import { mainSite } from '../src/site';
import { getSave, getSpace, listSites, listSpaces, searchSaves, type Content } from '../src/tools';

// A 1 by 1 PNG.
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');

let root: string;

function put(path: string, body: string | Buffer) {
  const full = join(root, path);
  mkdirSync(dirname(full), { recursive: true });
  writeFileSync(full, body);
}

function save(space: string, folder: string, value: Record<string, unknown>) {
  put(`spaces/${space}/${folder}/save.json`, JSON.stringify({ schemaVersion: 1, space, ...value }));
}

const texts = (content: Content[]) => content.filter((c) => c.type === 'text').map((c) => (c as { text: string }).text).join('\n');
const images = (content: Content[]) => content.filter((c) => c.type === 'image');

beforeAll(() => {
  root = mkdtempSync(join(tmpdir(), 'cv-mcp-'));
  put('library.json', '{}');
  put('spaces/inspiration/space.json', JSON.stringify({ name: 'Inspiration' }));
  save('inspiration', '2026-11-13-linear-hero-01A', {
    id: '01A',
    kind: 'section',
    title: 'Linear hero',
    createdAt: '2026-11-13T10:00:00Z',
    source: { url: 'https://linear.app/', domain: 'linear.app' },
    colours: [{ hex: '#0A0A0A', role: 'background' }, { hex: '#FFFFFF' }],
    fonts: [{ family: 'Inter', weights: [400, 600], usage: 'body' }],
    box: { width: 1200, height: 640 },
    files: { preview: 'preview.webp', screenshot: 'screenshot.png', html: 'code/index.html', css: 'code/styles.css' },
  });
  put('spaces/inspiration/2026-11-13-linear-hero-01A/screenshot.png', PNG);
  put('spaces/inspiration/2026-11-13-linear-hero-01A/code/index.html', '<section class="hero">Plan</section>');
  put('spaces/inspiration/2026-11-13-linear-hero-01A/code/styles.css', `.hero { color: #fff; }\n${'/* long */\n'.repeat(3000)}`);
  save('inspiration', '2026-11-14-button-01B', {
    id: '01B',
    kind: 'motion',
    title: 'Button hover',
    createdAt: '2026-11-14T10:00:00Z',
    source: { url: 'https://designnotes.substack.com/p/x', domain: 'designnotes.substack.com' },
    colours: [{ hex: '#0a0a0a' }],
    motion: { duration: 320, easing: 'cubic-bezier(0.2, 0, 0, 1)', properties: ['transform'], trigger: 'hover' },
    // A path out of the save folder is never read.
    files: { preview: '../../../secret.png' },
  });
  put('secret.png', PNG);
  save('inspiration', '2026-11-15-prompt-01C', {
    id: '01C',
    kind: 'prompt',
    title: 'Neon fox',
    createdAt: '2026-11-15T10:00:00Z',
    source: { url: 'https://substack.com/', domain: 'substack.com' },
    prompt: { tool: 'Midjourney' },
    files: { text: 'prompt.txt', results: ['results/1.png'] },
  });
  put('spaces/inspiration/2026-11-15-prompt-01C/prompt.txt', 'a neon fox, studio light');
  put('spaces/inspiration/2026-11-15-prompt-01C/results/1.png', PNG);
  put('spaces/other/space.json', JSON.stringify({ name: 'Other things' }));
  put('spaces/other/broken/save.json', '{ not json');
});

afterAll(() => rmSync(root, { recursive: true, force: true }));

describe('library', () => {
  it('lists spaces with their names and counts', () => {
    const out = texts(listSpaces(new Library(root)));
    expect(out).toContain('Inspiration (folder inspiration): 3 saves');
    expect(out).toContain('Other things (folder other): 0 saves');
  });

  it('finds a space by name, folder or spacing', () => {
    const library = new Library(root);
    expect(library.findSpace('inspiration')).toBe('inspiration');
    expect(library.findSpace('Other Things')).toBe('other');
    expect(library.findSpace('nope')).toBeNull();
  });

  it('finds the folder picked in the app setup', () => {
    put('support/config.json', JSON.stringify({ libraryPath: '/Users/me/CreativeVault', theme: 'dark' }));
    expect(chosenLibrary(join(root, 'support'))).toBe('/Users/me/CreativeVault');
    put('support-empty/config.json', JSON.stringify({ setupComplete: false }));
    expect(chosenLibrary(join(root, 'support-empty'))).toBeNull();
    expect(chosenLibrary(join(root, 'no-app'))).toBeNull();
  });

  it('groups websites by main site', () => {
    expect(texts(listSites(new Library(root)))).toBe('- substack.com: 2 saves\n- linear.app: 1 save');
  });
});

describe('get_space', () => {
  it('starts with what the space shares, then each save with its picture', () => {
    const out = getSpace(new Library(root), { space: 'Inspiration' });
    const all = texts(out);
    expect(all).toContain('# Space: Inspiration');
    expect(all).toContain('#0A0A0A (2)');
    expect(all).toContain('Inter (1)');
    expect(all).toContain('Easings: cubic-bezier(0.2, 0, 0, 1) (1)');
    expect(all).toContain('That is every save in the space.');
    // Newest first.
    expect(all.indexOf('Neon fox')).toBeLessThan(all.indexOf('Linear hero'));
    expect(all).toContain('<section class="hero">Plan</section>');
    expect(all).toContain('Motion: 320 ms, easing cubic-bezier(0.2, 0, 0, 1), animates transform, on hover');
    expect(all).toContain('Colour roles: #0A0A0A background');
    expect(all).toContain('Size: 1200 × 640 px');
    expect(all).toContain('a neon fox, studio light');
    // The hero has a screenshot (its preview is missing), the prompt a result, the motion save none.
    expect(images(out)).toHaveLength(2);
  });

  it('cuts long code and names the full file', () => {
    const all = texts(getSpace(new Library(root), { space: 'inspiration' }));
    expect(all).toMatch(/Cut to 12000 characters\. Full file: .*code\/styles\.css/);
  });

  it('pages through a space', () => {
    const library = new Library(root);
    const first = texts(getSpace(library, { space: 'inspiration', limit: 2 }));
    expect(first).toContain('Saves 1 to 2 of 3');
    expect(first).toContain('offset 2');
    const second = texts(getSpace(library, { space: 'inspiration', offset: 2, limit: 2 }));
    expect(second).not.toContain('# Space:');
    expect(second).toContain('Saves 3 to 3 of 3');
    expect(second).toContain('Linear hero');
  });

  it('leaves out code and pictures when asked', () => {
    const out = getSpace(new Library(root), { space: 'inspiration', code: false, pictures: false });
    expect(images(out)).toHaveLength(0);
    expect(texts(out)).not.toContain('<section');
  });

  it('says when a space is not there', () => {
    expect(texts(getSpace(new Library(root), { space: 'nope' }))).toContain('No space called "nope"');
  });
});

describe('get_save and search_saves', () => {
  it('gives one save in full', () => {
    const out = getSave(new Library(root), '01A');
    expect(texts(out)).toContain('Source: https://linear.app/');
    expect(texts(out)).not.toContain('Cut to');
    expect(images(out)[0]).toMatchObject({ mimeType: 'image/png' });
  });

  it('never reads a file outside the save folder', () => {
    expect(images(getSave(new Library(root), '01B'))).toHaveLength(0);
  });

  it('searches words and filters', () => {
    const library = new Library(root);
    expect(texts(searchSaves(library, { query: 'hero' }))).toContain('id 01A');
    expect(texts(searchSaves(library, { query: '', site: 'substack.com' }))).toMatch(/2 saves match/);
    expect(texts(searchSaves(library, { query: '', kind: 'motion' }))).toContain('Button hover');
    expect(texts(searchSaves(library, { query: 'inter' }))).toContain('Linear hero');
    expect(texts(searchSaves(library, { query: 'nothing here' }))).toBe('No saves match.');
  });
});

describe('mainSite', () => {
  it('follows the app', () => {
    expect(mainSite('designnotes.substack.com')).toBe('substack.com');
    expect(mainSite('m.youtube.com')).toBe('youtube.com');
    expect(mainSite('news.bbc.co.uk')).toBe('bbc.co.uk');
    expect(mainSite('twitter.com')).toBe('x.com');
    expect(mainSite('localhost')).toBe('localhost');
    expect(mainSite('127.0.0.1')).toBe('127.0.0.1');
    expect(mainSite('This Mac')).toBe('This Mac');
  });
});
