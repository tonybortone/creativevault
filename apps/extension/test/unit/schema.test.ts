// The hand written validator in packages/core must agree with the real JSON
// Schema in schema/save.schema.json, and the TypeScript fields must match it.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';
import { SAVE_KINDS, createSave, validateSave, type Save } from '@creativevault/core';

const schema = JSON.parse(readFileSync(fileURLToPath(new URL('../../../../schema/save.schema.json', import.meta.url)), 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);
const ajvValidate = ajv.compile(schema);

const base = (): Save =>
  createSave({
    kind: 'section',
    title: 'Hero',
    url: 'https://example.com/page',
    pageTitle: 'Example',
    space: 'inspiration',
    now: new Date('2026-11-13T10:00:00Z'),
    files: { preview: 'preview.webp', screenshot: 'screenshot.png', html: 'code/index.html', css: 'code/styles.css' },
    box: { width: 800, height: 400 },
    colours: [{ name: 'Blue', hex: '#5E6AD2', role: 'accent', coverage: 0.2 }],
    fonts: [{ family: 'Inter', weights: [400, 600], usage: 'Body' }],
    motion: { duration: 240, easing: 'ease-out', delay: '0s', properties: ['transform'], trigger: 'hover' },
  });

type Mutation = [string, (s: Record<string, unknown>) => void];

const mutations: Mutation[] = [
  ['valid as built', () => {}],
  ['missing title', (s) => delete s.title],
  ['missing source', (s) => delete s.source],
  ['unknown top level field', (s) => (s.extra = 1)],
  ['wrong schema version', (s) => (s.schemaVersion = 2)],
  ['unknown kind', (s) => (s.kind = 'gif')],
  ['empty source domain', (s) => ((s.source as Record<string, unknown>).domain = '')],
  ['title too long', (s) => (s.title = 'x'.repeat(201))],
  ['title at the limit', (s) => (s.title = 'x'.repeat(200))],
  ['bad date', (s) => (s.createdAt = '13 November 2026')],
  ['date with offset', (s) => (s.createdAt = '2026-11-13T10:00:00+01:00')],
  ['starred not boolean', (s) => (s.starred = 'yes')],
  ['source url not a url', (s) => ((s.source as Record<string, unknown>).url = 'example dot com')],
  ['source without domain', (s) => delete (s.source as Record<string, unknown>).domain],
  ['hex too short', (s) => ((s.colours as Record<string, unknown>[])[0]!.hex = '#FFF')],
  ['coverage above 1', (s) => ((s.colours as Record<string, unknown>[])[0]!.coverage = 1.5)],
  ['font weight not whole', (s) => ((s.fonts as Record<string, unknown>[])[0]!.weights = [400.5])],
  ['font without family', (s) => delete (s.fonts as Record<string, unknown>[])[0]!.family],
  ['files fonts not a list', (s) => ((s.files as Record<string, unknown>).fonts = 'a.woff2')],
  ['motion duration as text', (s) => ((s.motion as Record<string, unknown>).duration = '240ms')],
  ['box as text', (s) => (s.box = '800x400')],
  ['note', (s) => (s.note = 'Nice gradient')],
  // The prompt, code and board kinds (save-kinds 1.3).
  ['a prompt save', (s) => Object.assign(s, { kind: 'prompt', files: { text: 'prompt.txt', results: ['results/1.png'], preview: 'results/1.png' }, prompt: { tool: 'midjourney', format: 'text', settings: [{ key: 'seed', value: '1234' }], variables: [{ name: 'subject', default: 'fox' }], skill: { name: 'x', description: 'y' }, nextResult: 2 } })],
  ['a code save', (s) => Object.assign(s, { kind: 'code', files: { text: 'code/snippet.ts' }, code: { language: 'typescript', languageFrom: 'file', fileName: 'useDebounce.ts', lines: 24, partial: false } })],
  ['a board save', (s) => Object.assign(s, { kind: 'board', files: { preview: 'preview.jpg' }, board: { items: [{ file: 'board/1.jpg', caption: 'Front view', sourceURL: 'https://www.artstation.com/a', from: '01JF2ZQ8R4S6T1V3W5X7Y9Z0A2', width: 1600, height: 2000 }], nextNumber: 2 } })],
  ['a board with nothing in it', (s) => Object.assign(s, { kind: 'board', board: {} })],
  ['a tool the table does not know', (s) => (s.prompt = { tool: 'ideogram' })],
  ['prompt format rtf', (s) => (s.prompt = { format: 'rtf' })],
  ['a setting without a key', (s) => (s.prompt = { settings: [{ value: '1' }] })],
  ['41 settings', (s) => (s.prompt = { settings: Array.from({ length: 41 }, (_, i) => ({ key: `k${i}`, value: 'v' })) })],
  ['a tool in upper case', (s) => (s.prompt = { tool: 'Midjourney' })],
  ['a language in upper case', (s) => (s.code = { language: 'TypeScript' })],
  ['lines below zero', (s) => (s.code = { lines: -1 })],
  ['13 results', (s) => ((s.files as Record<string, unknown>).results = Array.from({ length: 13 }, (_, i) => `results/${i + 1}.png`))],
  ['a board item without file', (s) => (s.board = { items: [{ caption: 'x' }] })],
  ['a caption of 501 characters', (s) => (s.board = { items: [{ file: 'board/1.jpg', caption: 'x'.repeat(501) }] })],
  ['61 board items', (s) => (s.board = { items: Array.from({ length: 61 }, (_, i) => ({ file: `board/${i + 1}.jpg` })) })],
  ['nextResult of 0', (s) => (s.prompt = { nextResult: 0 })],
  ['nextNumber of 0', (s) => (s.board = { nextNumber: 0 })],
  ['files.image as a number', (s) => ((s.files as Record<string, unknown>).image = 3)],
  ['files.text as a list', (s) => ((s.files as Record<string, unknown>).text = ['prompt.txt'])],
  // Notes, written in the Mac app.
  ['a note save', (s) => Object.assign(s, { kind: 'note', source: { url: 'file:note', domain: 'This Mac' }, files: { text: 'note.md' }, editedAt: '2026-11-16T09:30:00.000Z' })],
  ['editedAt that is not a date', (s) => (s.editedAt = 'yesterday')],
  // Books, added in the Mac app.
  ['a book save', (s) => Object.assign(s, { kind: 'book', source: { url: 'file:book', domain: 'This Mac' }, files: { text: 'highlights.md', preview: 'cover.jpg' }, editedAt: '2026-11-25T09:30:00.000Z', book: { authors: ['James Clear'], status: 'reading', pages: 320, currentPage: 120, percent: 37.5, startedOn: '2026-11-01', finishedOn: '2026-11-20', isbn: '073521129X', openLibrary: 'OL17930368W', year: 2018 } })],
  ['an empty book', (s) => (s.book = {})],
  ['a book status from a newer app', (s) => (s.book = { status: 'abandoned' })],
  ['a book status with a space', (s) => (s.book = { status: 'to read' })],
  ['a book status that is empty', (s) => (s.book = { status: '' })],
  ['a book of 0 pages', (s) => (s.book = { pages: 0 })],
  ['a current page below 0', (s) => (s.book = { currentPage: -1 })],
  ['a percent over 100', (s) => (s.book = { percent: 101 })],
  ['a started date that is not a date', (s) => (s.book = { startedOn: '1 November' })],
  ['a finished date with a time', (s) => (s.book = { finishedOn: '2026-11-01T10:00:00Z' })],
  ['an ISBN with a hyphen', (s) => (s.book = { isbn: '978-0735211292' })],
  ['an Open Library id that is a path', (s) => (s.book = { openLibrary: '/works/OL1W' })],
  ['an empty author', (s) => (s.book = { authors: [''] })],
  ['21 authors', (s) => (s.book = { authors: Array.from({ length: 21 }, (_, i) => `A${i}`) })],
  ['a year that is not whole', (s) => (s.book = { year: 2018.5 })],
  ['a book that is a list', (s) => (s.book = [])],
  ['a skill name of 101 characters', (s) => (s.prompt = { skill: { name: 'n'.repeat(101) } })],
];

describe('save.json validation', () => {
  it.each(mutations)('%s: core validator agrees with ajv', (_name, mutate) => {
    const save = structuredClone(base()) as unknown as Record<string, unknown>;
    mutate(save);
    const ours = validateSave(save).length === 0;
    const theirs = ajvValidate(save) === true;
    expect(ours).toBe(theirs);
  });

  it('refuses source URLs that are not http, https or file', () => {
    // Stricter than the schema's "uri" format, which also takes javascript:.
    for (const url of ['javascript:alert(1)', 'data:text/html,hi', 'chrome://settings']) {
      const save = structuredClone(base());
      save.source.url = url;
      expect(validateSave(save).map((e) => e.path), url).toContain('source.url');
    }
  });

  it('every kind in the schema is known to core and the other way round', () => {
    expect([...SAVE_KINDS].sort()).toEqual([...schema.properties.kind.enum].sort());
  });

  it('core knows the same top level fields as the schema', () => {
    const save = base() as unknown as Record<string, unknown>;
    save.note = 'n';
    for (const key of Object.keys(schema.properties)) {
      if (key in save) continue;
      // Every schema field is allowed by the core validator.
      expect(validateSave({ ...save, [key]: undefined }).filter((e) => e.message === 'is not allowed')).toEqual([]);
    }
    for (const key of Object.keys(save)) expect(Object.keys(schema.properties)).toContain(key);
  });
});
