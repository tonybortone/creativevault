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
