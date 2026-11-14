// A small stand in for the Mac app: writes saves into a library folder laid
// out as in docs/spec.md section 1. Used by the end to end tests and for
// trying the extension before the Mac app exists.
//
// Folder rules mirror packages/core/src/folders.ts (a unit test checks they
// give the same names), because this file runs in plain Node without a build.

import { existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync, appendFileSync } from 'node:fs';
import { join } from 'node:path';

/**
 * Reads "Name:colour,Other name" (the CV_MOCK_SPACES format) into a list.
 * The mock never invents spaces: a library starts empty, like the real app
 * before its setup flow, unless a test or `host:install --space` names some.
 * @param {string | undefined} text
 * @returns {{ name: string, colour: string }[]}
 */
export function parseSpaces(text) {
  return String(text ?? '')
    .split(',')
    .map((part) => {
      const [name = '', colour = ''] = part.split(':').map((s) => s.trim());
      return { name, colour: colour || 'blue' };
    })
    .filter((space) => space.name !== '');
}

export const FREE_SAVES = 20;
const MAX_TEXT_FILE = 4 * 1024 * 1024;

export function slugify(text, max = 48) {
  const slug = text
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/&/g, ' and ')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  if (slug.length <= max) return slug;
  const cut = slug.slice(0, max);
  const lastHyphen = cut.lastIndexOf('-');
  return (lastHyphen > max / 2 ? cut.slice(0, lastHyphen) : cut).replace(/-+$/, '');
}

export function localDate(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function saveFolderName({ title, id, createdAt }) {
  return `${localDate(createdAt)}-${slugify(title) || 'save'}-${id.slice(-10).toLowerCase()}`;
}

const error = (code, message) => ({ ok: false, error: { code, message } });

function readJson(path) {
  try {
    return JSON.parse(readFileSync(path, 'utf8'));
  } catch {
    return null;
  }
}

/** Decodes a data: URL to bytes, or returns null. */
export function decodeDataUrl(value, mimePrefix) {
  if (typeof value !== 'string') return null;
  const m = value.match(/^data:([^;,]+)(;base64)?,(.*)$/s);
  if (!m || !m[1].startsWith(mimePrefix)) return null;
  return m[2] ? Buffer.from(m[3], 'base64') : Buffer.from(decodeURIComponent(m[3]), 'utf8');
}

export class MockLibrary {
  /**
   * @param {string} root library folder
   * @param {{ freeSaves?: number, now?: () => Date, spaces?: { name: string, colour?: string }[] }} [options]
   *   spaces: created when the library folder is new. Empty by default.
   */
  constructor(root, options = {}) {
    this.root = root;
    this.freeSaves = options.freeSaves ?? FREE_SAVES;
    this.seedSpaces = options.spaces ?? [];
    this.now = options.now ?? (() => new Date());
    this.mockDir = join(root, '.mock');
  }

  get spacesDir() {
    return join(this.root, 'spaces');
  }

  /** Creates the library folder the first time, with only the spaces it was given. */
  ensure() {
    if (existsSync(this.spacesDir)) return;
    mkdirSync(this.spacesDir, { recursive: true });
    writeFileSync(join(this.root, 'library.json'), `${JSON.stringify({ version: 1, createdBy: 'creativevault-mock-host' }, null, 2)}\n`);
    for (const space of this.seedSpaces) this.createSpace(space.name, space.colour);
  }

  createSpace(name, colour = 'blue') {
    const folder = slugify(name) || 'space';
    const dir = join(this.spacesDir, folder);
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'space.json'), `${JSON.stringify({ name, colour, created: this.now().toISOString() }, null, 2)}\n`);
    return folder;
  }

  /** A failure the tests switch on by writing an error code to .mock/fail. */
  forcedError() {
    const code = process.env.CV_MOCK_FAIL || (existsSync(join(this.mockDir, 'fail')) ? readFileSync(join(this.mockDir, 'fail'), 'utf8').trim() : '');
    return code || null;
  }

  log(entry) {
    mkdirSync(this.mockDir, { recursive: true });
    appendFileSync(join(this.mockDir, 'log.jsonl'), `${JSON.stringify({ at: this.now().toISOString(), ...entry })}\n`);
  }

  saveFolders(space) {
    const dir = join(this.spacesDir, space);
    if (!existsSync(dir)) return [];
    return readdirSync(dir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && !d.name.startsWith('.') && existsSync(join(dir, d.name, 'save.json')))
      .map((d) => d.name);
  }

  listSpaces() {
    this.ensure();
    return readdirSync(this.spacesDir, { withFileTypes: true })
      .filter((d) => d.isDirectory() && !d.name.startsWith('.'))
      .map((d) => {
        const meta = readJson(join(this.spacesDir, d.name, 'space.json')) ?? {};
        return { name: meta.name ?? d.name, folder: d.name, colour: meta.colour ?? 'blue', count: this.saveFolders(d.name).length };
      })
      .sort((a, b) => a.name.localeCompare(b.name));
  }

  totalSaves() {
    return this.listSpaces().reduce((sum, s) => sum + s.count, 0);
  }

  findSave(id) {
    for (const space of this.listSpaces()) {
      for (const folder of this.saveFolders(space.folder)) {
        const save = readJson(join(this.spacesDir, space.folder, folder, 'save.json'));
        if (save?.id === id) return `spaces/${space.folder}/${folder}`;
      }
    }
    return null;
  }

  /** Handles one request from the extension and returns the reply object. */
  handle(request) {
    if (!request || typeof request !== 'object') return error('bad_request', 'The request is not an object.');
    const forced = this.forcedError();
    switch (request.type) {
      case 'ping': {
        if (forced === 'disconnected') return null;
        this.ensure();
        return { ok: true, version: '1', freeSavesLeft: Math.max(0, this.freeSaves - this.totalSaves()) };
      }
      case 'listSpaces':
        if (forced === 'disconnected') return null;
        return { ok: true, spaces: this.listSpaces() };
      case 'save':
        if (forced && forced !== 'disconnected') return error(forced, `Forced by the mock host: ${forced}.`);
        if (forced === 'disconnected') return null;
        return this.write(request);
      default:
        return error('bad_request', `Unknown request type ${String(request.type)}.`);
    }
  }

  write(request) {
    this.ensure();
    const { save, files = {} } = request;
    if (!save || typeof save !== 'object' || typeof save.id !== 'string' || typeof save.title !== 'string' || typeof save.space !== 'string') {
      return error('write_failed', 'The save is missing its id, title or space.');
    }
    if (!/^[a-z0-9][a-z0-9-]*$/.test(save.space) || !existsSync(join(this.spacesDir, save.space, 'space.json'))) {
      return error('no_space', `There is no space called ${save.space}.`);
    }
    // A retry of a save that already arrived answers with the same folder.
    const existing = this.findSave(save.id);
    if (existing) return { ok: true, id: save.id, path: existing };
    if (this.totalSaves() >= this.freeSaves) return error('trial_ended', 'The free saves are used.');
    for (const key of ['html', 'css']) {
      if (typeof files[key] === 'string' && Buffer.byteLength(files[key]) > MAX_TEXT_FILE) return error('too_big', `The ${key} file is larger than 4 MB.`);
    }

    const created = new Date(save.createdAt);
    const folder = saveFolderName({ title: save.title, id: save.id, createdAt: Number.isNaN(created.getTime()) ? this.now() : created });
    const spaceDir = join(this.spacesDir, save.space);
    const tmp = join(spaceDir, `.tmp-${save.id}`);
    try {
      rmSync(tmp, { recursive: true, force: true });
      mkdirSync(tmp, { recursive: true });
      const written = {};
      const screenshot = decodeDataUrl(files.screenshot, 'image/png');
      if (screenshot) {
        writeFileSync(join(tmp, 'screenshot.png'), screenshot);
        written.screenshot = 'screenshot.png';
      }
      const preview = decodeDataUrl(files.preview, 'image/');
      if (preview) {
        writeFileSync(join(tmp, 'preview.webp'), preview);
        written.preview = 'preview.webp';
      }
      if (typeof files.html === 'string' && files.html) {
        mkdirSync(join(tmp, 'code'), { recursive: true });
        writeFileSync(join(tmp, 'code', 'index.html'), files.html);
        written.html = 'code/index.html';
      }
      if (typeof files.css === 'string' && files.css) {
        mkdirSync(join(tmp, 'code'), { recursive: true });
        writeFileSync(join(tmp, 'code', 'styles.css'), files.css);
        written.css = 'code/styles.css';
      }
      // save.json lists only the files that were really written.
      const out = { ...save };
      if (Object.keys(written).length) out.files = { ...written, ...(save.files?.fonts ? { fonts: save.files.fonts } : {}) };
      else delete out.files;
      writeFileSync(join(tmp, 'save.json'), `${JSON.stringify(out, null, 2)}\n`);
      renameSync(tmp, join(spaceDir, folder));
    } catch (e) {
      rmSync(tmp, { recursive: true, force: true });
      return error('write_failed', e instanceof Error ? e.message : String(e));
    }
    return { ok: true, id: save.id, path: `spaces/${save.space}/${folder}` };
  }
}
