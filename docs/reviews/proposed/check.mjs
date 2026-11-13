// Checks the proposed schemas against valid and invalid samples.
// Run from a folder with ajv@8 and ajv-formats@3 installed:
//   node check.mjs <path to docs/reviews/proposed>
// Lines marked (fail) are expected to fail.
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';
import { readFileSync } from 'node:fs';
const dir = process.argv[2];
const load = (f) => JSON.parse(readFileSync(`${dir}/${f}`, 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);
for (const f of ['save.schema.json','save.strict.schema.json','space.schema.json','library.schema.json','native-messages.schema.json']) ajv.addSchema(load(f));
const base = 'https://creativevault.app/schema/';
const v = (id, data) => { const fn = ajv.getSchema(base + id); const ok = fn(data); return ok ? 'pass' : 'fail ' + JSON.stringify(fn.errors.map(e => e.instancePath + ' ' + e.message).slice(0,3)); };
const save = { schemaVersion: 1, id: '01JD8X3Q9ZKF2M7N4P5R6S7T8V', kind: 'section', title: 'Linear hero', source: { origin: 'extension', url: 'https://linear.app/', domain: 'linear.app', pageTitle: 'Linear' }, createdAt: '2026-11-13T10:00:00.000Z', updatedAt: '2026-11-13T10:00:00.000Z', capture: { box: { x: 0, y: 64, width: 1440, height: 720 }, devicePixelRatio: 2, warnings: ['cross_origin_css'] }, colours: [{ hex: '#5E6AD2' }, { hex: '#0A0A0A80', value: 'rgba(10,10,10,.5)' }], fonts: [{ family: 'Inter', weights: [400, 600], weightRange: [100, 900] }] };
const stored = { ...save, files: { screenshot: 'screenshot.png', html: 'code/index.html', css: 'code/styles.css', fonts: ['fonts/inter-600.woff2'] } };
console.log('valid save (lenient)       ', v('save.schema.json', stored));
console.log('valid save (strict)        ', v('save.strict.schema.json', stored));
console.log('unknown field lenient      ', v('save.schema.json', { ...stored, futureField: 1 }));
console.log('unknown field strict (fail)', v('save.strict.schema.json', { ...stored, colors: [] }));
console.log('traversal path (fail)      ', v('save.schema.json', { ...stored, files: { html: '../../x.html' } }));
console.log('absolute path (fail)       ', v('save.schema.json', { ...stored, files: { html: '/etc/x' } }));
console.log('hidden segment (fail)      ', v('save.schema.json', { ...stored, files: { html: 'code/.x' } }));
console.log('bad ulid (fail)            ', v('save.schema.json', { ...stored, id: '01jd8' }));
console.log('non utc date (fail)        ', v('save.schema.json', { ...stored, createdAt: '2026-11-13T10:00:00+01:00' }));
console.log('title newline (fail)       ', v('save.schema.json', { ...stored, title: 'a\nb' }));
console.log('no source (1.1 file) pass  ', v('save.schema.json', { schemaVersion: 1, id: save.id, kind: 'file', title: 'x.png', createdAt: save.createdAt, updatedAt: save.updatedAt, source: { origin: 'import' } }));
const nm = (d) => v('native-messages.schema.json', d);
console.log('ping req                   ', nm({ type: 'ping', protocol: 1, extension: { version: '1.0.0', browser: 'chrome' } }));
console.log('save req                   ', nm({ type: 'save', protocol: 1, rid: 'a1', space: 'inspiration', save, files: [{ role: 'screenshot', mime: 'image/png', encoding: 'base64', data: 'iVBORw0KGgo=' }, { role: 'html', mime: 'text/html', encoding: 'utf8', data: '<section></section>' }] }));
console.log('save req with files (fail) ', nm({ type: 'save', protocol: 1, space: 'inspiration', save: stored, files: [] }));
console.log('save req space ../ (fail)  ', nm({ type: 'save', protocol: 1, space: '../x', save, files: [] }));
console.log('ping res                   ', nm({ ok: true, type: 'ping', protocol: 1, minProtocol: 1, app: { version: '1.0.0' }, schemaVersion: 1, library: { ready: true }, licence: { state: 'trial', used: 12, limit: 20 } }));
console.log('save res                   ', nm({ ok: true, type: 'save', protocol: 1, id: save.id, path: 'spaces/inspiration/2026-11-13-linear-hero-01jd8x3q9zkf2m7n4p5r6s7t8v', duplicate: false }));
console.log('error res                  ', nm({ ok: false, protocol: 1, error: { code: 'space_not_found', message: 'That space no longer exists.', retryable: false } }));
console.log('old error code (fail)      ', nm({ ok: false, error: { code: 'no_space', message: 'x', retryable: false } }));
const space = { schemaVersion: 1, id: save.id, name: 'Inspiration', colour: 'blue', createdAt: save.createdAt };
console.log('space                      ', v('space.schema.json', space));
console.log('library                    ', v('library.schema.json', { layoutVersion: 1, id: save.id, createdAt: save.createdAt }));
console.log('spaces res                 ', nm({ ok: true, type: 'listSpaces', protocol: 1, spaces: [{ id: save.id, name: 'Inspiration', folder: 'inspiration', colour: 'blue', count: 3 }] }));
console.log('open res                   ', nm({ ok: true, type: 'open', protocol: 1 }));
console.log('javascript url (fail)      ', v('save.schema.json', { ...stored, source: { url: 'javascript:alert(1)' } }));
console.log('custom scheme url (fail)   ', v('save.schema.json', { ...stored, source: { url: 'zoommtg://join' } }));
console.log('userinfo url (fail)        ', v('save.schema.json', { ...stored, source: { url: 'https://a:b@x.com/' } }));
console.log('bidi title (fail)          ', v('save.schema.json', { ...stored, title: 'abc‮def' }));
console.log('unicode title pass         ', v('save.schema.json', { ...stored, title: 'リニア ヒーロー' }));
