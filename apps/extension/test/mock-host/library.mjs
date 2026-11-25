// A small stand in for the Mac app: writes saves into a library folder laid
// out as in docs/spec.md section 1. Used by the end to end tests and for
// trying the extension before the Mac app exists.
//
// It follows the Swift host (apps/mac/Sources/CreativeVaultCore/NativeMessaging)
// and docs/messaging.md, so the tests see what the real app would answer:
//
// - ping always answers, with freeSavesLeft until a licence is active.
// - A library folder that does not exist answers library_missing.
// - Saves are counted for ever, like licence.json; deleting one gives nothing back.
// - The same id in the same space answers ok with the existing folder,
//   counts nothing, and comes before the trial check.
// - The decoded files may be 50 MB in all.
// - Folder names: date, slug, then the whole id in upper case.
// - A save that breaks the schema, or a string with half an emoji, is bad_request.
// - The ping lists the kinds it writes (never board). A prompt or code save
//   writes its text to prompt.txt, prompt.md or code/snippet.<ext> and its
//   results to results/<n>.<ext>; board, or a prompt or code without text, is
//   bad_request. With legacy (CV_MOCK_LEGACY=1) it answers like a 1.0 app: no
//   kinds in the ping, and text and results are ignored.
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
/** Limits on decoded bytes, docs/messaging.md: 1 MB is 1 000 000 bytes. */
export const MAX_SAVE_BYTES = 50_000_000;
export const MAX_IMAGE_BYTES = 20_000_000;
export const MAX_FONT_BYTES = 5_000_000;
export const MAX_FONTS = 10;
/** The kinds this app writes from a save request: every kind but board, note and book. */
export const HOST_KINDS = ['section', 'image', 'icon', 'font', 'colours', 'link', 'page', 'motion', 'post', 'video', 'prompt', 'code'];
const PROMPT_TEXT_MAX = 1_000_000;
const CODE_TEXT_MAX = 2_000_000;
const MAX_RESULTS = 12;
/** code/snippet.<ext> by language id, the ext column of CODE_LANGUAGES in packages/core/src/code.ts (a unit test checks they agree). */
export const SNIPPET_EXT = {
  html: 'html', xml: 'xml', css: 'css', scss: 'scss', javascript: 'js', jsx: 'jsx', typescript: 'ts', tsx: 'tsx', json: 'json',
  swift: 'swift', python: 'py', ruby: 'rb', go: 'go', rust: 'rs', java: 'java', kotlin: 'kt', c: 'c', cpp: 'cpp', csharp: 'cs',
  php: 'php', shell: 'sh', sql: 'sql', yaml: 'yaml', markdown: 'md', graphql: 'graphql', glsl: 'glsl', vue: 'vue', svelte: 'svelte',
  dart: 'dart', text: 'txt',
};

const IMAGE_EXT = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/gif': 'gif', 'image/webp': 'webp', 'image/avif': 'avif', 'image/svg+xml': 'svg', 'image/x-icon': 'ico', 'image/vnd.microsoft.icon': 'ico' };
const FONT_TYPE = { woff2: 'font/woff2', woff: 'font/woff', ttf: 'font/ttf', otf: 'font/otf' };

/** A font name the contract allows: plain, at most 100 characters, a font extension. */
export function validFontName(name) {
  // eslint-disable-next-line no-control-regex
  return typeof name === 'string' && name.length > 0 && name.length <= 100 && !/[\\/:\u0000-\u001f\u007f]/.test(name) && !name.startsWith('.') && /\.(woff2|woff|ttf|otf)$/i.test(name);
}

/** The bytes must be what the type says, as the Swift host checks. */
function fontBytesMatch(bytes) {
  const tag = bytes.subarray(0, 4).toString('latin1');
  return tag === 'wOF2' || tag === 'wOFF' || tag === 'true' || tag === 'OTTO' || bytes.subarray(0, 4).equals(Buffer.from([0, 1, 0, 0]));
}

function imageBytesMatch(type, b) {
  const head = b.subarray(0, 12);
  if (type === 'image/png') return head[0] === 0x89 && head.subarray(1, 4).toString() === 'PNG';
  if (type === 'image/jpeg') return head[0] === 0xff && head[1] === 0xd8;
  if (type === 'image/gif') return head.subarray(0, 3).toString() === 'GIF';
  if (type === 'image/webp') return head.subarray(0, 4).toString() === 'RIFF' && head.subarray(8, 12).toString() === 'WEBP';
  if (type === 'image/avif') return /ftyp(avif|avis)/.test(b.subarray(0, 64).toString('latin1'));
  if (type === 'image/svg+xml') return /^\s*(<\?xml|<!--|<!doctype|<svg)/i.test(b.subarray(0, 512).toString('utf8'));
  return head[0] === 0 && head[1] === 0 && head[2] === 1 && head[3] === 0;
}
const TITLE_MAX = 200;

/** Same as FolderNames.slug in Swift and slugify in packages/core. */
export function slugify(text, max = 48) {
  const folded = String(text).normalize('NFKD').replace(/[̀-ͯ]/g, '').toLowerCase();
  let slug = '';
  let separated = true;
  for (const ch of folded) {
    if (/^[a-z0-9]$/.test(ch)) {
      slug += ch;
      separated = false;
    } else if (!separated) {
      slug += '-';
      separated = true;
    }
  }
  slug = slug.replace(/-+$/, '');
  return slug.length > max ? slug.slice(0, max).replace(/-+$/, '') : slug;
}

export function localDate(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function saveFolderName({ title, id, createdAt }) {
  return `${localDate(createdAt)}-${slugify(title) || 'save'}-${slugify(id, 32).toUpperCase()}`;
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

/** Foundation's JSON reader refuses lone surrogates; Node's does not. */
export function hasLoneSurrogate(value) {
  if (typeof value === 'string') return /[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(value);
  if (Array.isArray(value)) return value.some(hasLoneSurrogate);
  if (value && typeof value === 'object') return Object.entries(value).some(([k, v]) => hasLoneSurrogate(k) || hasLoneSurrogate(v));
  return false;
}

/** Save.validate() in Swift: the schema rules the host checks. Returns an error reply or null. */
function validate(save) {
  if (!save || typeof save !== 'object' || Array.isArray(save)) return error('bad_request', 'The message has no save object.');
  if (save.schemaVersion !== 1) return error('bad_request', 'The save does not match save.schema.json: schemaVersion.');
  if (typeof save.id !== 'string' || !save.id.trim()) return error('bad_request', 'The save does not match save.schema.json: id.');
  if (typeof save.title !== 'string' || [...save.title].length > TITLE_MAX) return error('bad_request', 'The title is longer than 200 characters.');
  if (typeof save.source?.url !== 'string' || !save.source.url) return error('bad_request', 'The save has no source url.');
  if (typeof save.source?.domain !== 'string' || !save.source.domain) return error('bad_request', 'The save has no source domain.');
  if (typeof save.space !== 'string' || !save.space) return error('no_space', 'Pick a space to save to.');
  for (const c of save.colours ?? []) {
    if (!/^#[0-9A-Fa-f]{6}$/.test(c?.hex ?? '')) return error('bad_request', `${c?.hex} is not a six digit hex colour.`);
  }
  return null;
}

/** Same as FolderNames.isSafeComponent in Swift. */
const safeComponent = (name) => typeof name === 'string' && name.length > 0 && name.length <= 255 && !name.startsWith('.') && !/[/:\0]/.test(name);

export class MockLibrary {
  /**
   * @param {string} root library folder
   * @param {{ freeSaves?: number, licensed?: boolean, supportDir?: string, now?: () => Date, spaces?: { name: string, colour?: string }[] }} [options]
   *   spaces: created when the library folder is new. Empty by default.
   *   supportDir: where the save counter lives, like Application Support. Defaults to <root>/.mock.
   */
  constructor(root, options = {}) {
    /** Answers like a 1.0 app: no kinds in the ping, text and results ignored. */
    this.legacy = options.legacy === true;
    this.root = root;
    this.freeSaves = options.freeSaves ?? FREE_SAVES;
    this.licensed = options.licensed ?? false;
    this.seedSpaces = options.spaces ?? [];
    this.now = options.now ?? (() => new Date());
    this.mockDir = options.supportDir ?? join(root, '.mock');
  }

  get spacesDir() {
    return join(this.root, 'spaces');
  }

  /** The library folder exists: the app's setup chose it. */
  exists() {
    return existsSync(this.root);
  }

  /** Like LibraryStore.prepare(): fills an existing library folder, with only the spaces it was given. */
  ensure() {
    if (!this.exists() || existsSync(this.spacesDir)) return;
    mkdirSync(this.spacesDir, { recursive: true });
    writeFileSync(join(this.root, 'library.json'), `${JSON.stringify({ version: 1, createdBy: 'creativevault-mock-host' }, null, 2)}\n`);
    for (const space of this.seedSpaces) this.createSpace(space.name, space.colour);
  }

  createSpace(name, colour = 'blue') {
    const base = slugify(name) || 'space';
    let folder = base;
    for (let n = 2; existsSync(join(this.spacesDir, folder)); n++) folder = `${base}-${n}`;
    const dir = join(this.spacesDir, folder);
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'space.json'), `${JSON.stringify({ name, colour, created: this.now().toISOString() }, null, 2)}\n`);
    return folder;
  }

  /** The colour a new space gets, as the app picks it (SpaceColour.next). */
  nextColour() {
    const order = ['blue', 'pink', 'green', 'orange', 'purple', 'teal', 'yellow', 'indigo', 'red'];
    const used = this.listSpaces().map((s) => s.colour);
    return order.find((c) => !used.includes(c)) ?? order[used.length % order.length];
  }

  /** Like LibraryStore.createSpace: trimmed name, never twice ignoring case. */
  createSpaceRequest(request) {
    const name = typeof request.name === 'string' ? request.name.trim() : '';
    if (!name || [...name].length > 100 || /[\u0000-\u001f\u007f]/.test(name)) {
      return error('bad_request', 'A space name is 1 to 100 characters, with no control characters.');
    }
    if (!this.exists()) return error('library_missing', 'No library yet. Open CreativeVault to choose where it lives.');
    this.ensure();
    const same = this.listSpaces().find((s) => s.name.toLowerCase() === name.toLowerCase());
    if (same) return { ok: true, created: false, space: same };
    const colour = this.nextColour();
    const folder = this.createSpace(name, colour);
    return { ok: true, created: true, space: { name, folder, colour, count: 0 } };
  }

  /** Records a link the app was asked to open; the tests read opened.jsonl. */
  openRequest(request) {
    const url = request.url;
    const ok = url === 'creativevault://open' || url === 'creativevault://settings' || /^creativevault:\/\/save\/[0-9A-HJKMNP-TV-Z]{26}$/.test(String(url));
    if (!ok) return error('bad_request', 'Not a CreativeVault link.');
    mkdirSync(this.mockDir, { recursive: true });
    appendFileSync(join(this.mockDir, 'opened.jsonl'), `${JSON.stringify({ at: this.now().toISOString(), url })}\n`);
    return { ok: true };
  }

  /**
   * Like the app's extension.json: when the extension last said hello, and
   * its shortcut. A ping without a shortcut keeps the stored one, "" clears
   * it, and one over 32 characters is ignored, as the Swift host does.
   */
  recordPing(request) {
    if (!existsSync(this.mockDir) && !this.exists()) return;
    mkdirSync(this.mockDir, { recursive: true });
    const file = join(this.mockDir, 'extension.json');
    let shortcut = readJson(file)?.shortcut;
    if (typeof request.shortcut === 'string') {
      if (request.shortcut === '') shortcut = undefined;
      else if ([...request.shortcut].length <= 32) shortcut = request.shortcut;
    }
    const status = { lastSeen: this.now().toISOString(), ...(typeof shortcut === 'string' ? { shortcut } : {}) };
    writeFileSync(file, `${JSON.stringify(status)}\n`);
  }

  /** A failure the tests switch on by writing an error code to .mock/fail. */
  forcedError() {
    const file = join(this.mockDir, 'fail');
    const code = process.env.CV_MOCK_FAIL || (existsSync(file) ? readFileSync(file, 'utf8').trim() : '');
    return code || null;
  }

  log(entry) {
    // Never create the library folder just to log: a missing library must stay missing.
    if (!existsSync(this.mockDir) && !this.exists()) return;
    mkdirSync(this.mockDir, { recursive: true });
    appendFileSync(join(this.mockDir, 'log.jsonl'), `${JSON.stringify({ at: this.now().toISOString(), ...entry })}\n`);
  }

  /** Saves ever made on this Mac, as licence.json savesMade. */
  savesMade() {
    const n = readJson(join(this.mockDir, 'licence.json'))?.savesMade;
    return Number.isInteger(n) && n > 0 ? n : 0;
  }

  recordSave() {
    mkdirSync(this.mockDir, { recursive: true });
    writeFileSync(join(this.mockDir, 'licence.json'), `${JSON.stringify({ savesMade: this.savesMade() + 1 })}\n`);
  }

  freeSavesLeft() {
    return Math.max(0, this.freeSaves - this.savesMade());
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

  /** The save with this id in this space. Folder names end in the id. */
  existingSave(id, space) {
    const suffix = `-${slugify(id, 32).toUpperCase()}`;
    for (const folder of this.saveFolders(space)) {
      if (!folder.endsWith(suffix)) continue;
      if (readJson(join(this.spacesDir, space, folder, 'save.json'))?.id === id) return `spaces/${space}/${folder}`;
    }
    return null;
  }

  /** Handles one request from the extension and returns the reply object. */
  handle(request) {
    if (!request || typeof request !== 'object' || Array.isArray(request) || hasLoneSurrogate(request)) {
      return error('bad_request', 'The message is not a JSON object.');
    }
    const forced = this.forcedError();
    switch (request.type) {
      case 'ping': {
        if (forced === 'disconnected') return null;
        this.recordPing(request);
        // Answers even before a library is chosen.
        const reply = this.licensed ? { ok: true, version: '1' } : { ok: true, version: '1', freeSavesLeft: this.freeSavesLeft() };
        return this.legacy ? reply : { ...reply, kinds: HOST_KINDS };
      }
      case 'listSpaces':
        if (forced === 'disconnected') return null;
        if (!this.exists()) return error('library_missing', 'No library yet. Open CreativeVault to choose where it lives.');
        return { ok: true, spaces: this.listSpaces() };
      case 'createSpace':
        if (forced === 'disconnected') return null;
        return this.createSpaceRequest(request);
      case 'open':
        if (forced === 'disconnected') return null;
        return this.openRequest(request);
      case 'save':
        if (forced && forced !== 'disconnected') return error(forced, `Forced by the mock host: ${forced}.`);
        if (forced === 'disconnected') return null;
        return this.write(request);
      case undefined:
        return error('bad_request', 'The message has no type.');
      default:
        return error('bad_request', `Unknown message type ${String(request.type)}.`);
    }
  }

  write(request) {
    const { save, files = {} } = request;
    const invalid = validate(save);
    if (invalid) return invalid;
    if (save.kind === 'board') return error('bad_request', 'Boards are made in the CreativeVault app.');
    if (save.kind === 'note') return error('bad_request', 'Notes are written in the CreativeVault app.');
    if (save.kind === 'book') return error('bad_request', 'Books are added in the CreativeVault app.');
    const textKind = !this.legacy && (save.kind === 'prompt' || save.kind === 'code');
    // CR LF and CR become LF, as the Swift host writes text.
    const text = textKind && typeof files.text === 'string' ? files.text.replace(/\r\n?/g, '\n') : '';
    if (textKind && !text) return error('bad_request', 'A prompt or code save needs its text.');
    if (text && Buffer.byteLength(text) > (save.kind === 'prompt' ? PROMPT_TEXT_MAX : CODE_TEXT_MAX)) {
      return error('too_big', save.kind === 'prompt' ? 'The prompt is over 1 MB.' : 'The code is over 2 MB.');
    }
    // A prompt's results: image data URLs, in order, 12 of 20 MB at most.
    const results = [];
    if (textKind && save.kind === 'prompt' && files.results !== undefined) {
      if (!Array.isArray(files.results)) return error('bad_request', 'files.results is not a list.');
      if (files.results.length > MAX_RESULTS) return error('too_big', 'More than 12 results.');
      for (const r of files.results) {
        const type = typeof r === 'string' ? r.slice(5).split(/[;,]/)[0] : null;
        if (!IMAGE_EXT[type]) return error('bad_request', 'A result is not a data URL of a web image type.');
        const bytes = decodeDataUrl(r, 'image/');
        if (!bytes || bytes.length > MAX_IMAGE_BYTES) return error('too_big', 'A result is over 20 MB.');
        if (!imageBytesMatch(type, bytes)) return error('bad_request', 'A result does not match its type.');
        results.push({ ext: IMAGE_EXT[type], bytes });
      }
    }
    if (!this.exists()) return error('library_missing', 'No library yet. Open CreativeVault to choose where it lives.');
    this.ensure();
    if (!safeComponent(save.space) || !existsSync(join(this.spacesDir, save.space))) {
      return error('no_space', `The space ${save.space} is not in the library.`);
    }
    // The id is an idempotency key: a retry whose reply was lost gets the same folder.
    const existing = this.existingSave(save.id, save.space);
    if (existing) return { ok: true, id: save.id, path: existing };
    if (!this.licensed && this.freeSavesLeft() <= 0) {
      return error('trial_ended', `You've used your ${this.freeSaves} free saves. Unlock CreativeVault to keep saving.`);
    }

    const screenshot = decodeDataUrl(files.screenshot, 'image/png');
    const preview = decodeDataUrl(files.preview, 'image/');
    const favicon = decodeDataUrl(files.favicon, 'image/');
    // The original image, as the page served it.
    const imageType = typeof files.image === 'string' ? files.image.slice(5).split(/[;,]/)[0] : null;
    if (files.image !== undefined && !IMAGE_EXT[imageType]) return error('bad_request', 'The image is not a data URL of a web image type.');
    const image = files.image ? decodeDataUrl(files.image, 'image/') : null;
    // A Motion recording, like the Swift host: WebM, MP4 or QuickTime, 50 MB at most, written as motion.<ext>.
    const VIDEO_EXT = { 'video/webm': 'webm', 'video/mp4': 'mp4', 'video/quicktime': 'mov' };
    const videoType = typeof files.video === 'string' ? files.video.slice(5).split(/[;,]/)[0] : null;
    if (files.video !== undefined && !VIDEO_EXT[videoType]) return error('bad_request', 'The video is not a data URL of WebM, MP4 or QuickTime.');
    const video = files.video ? decodeDataUrl(files.video, 'video/') : null;
    if (video && video.length > 50_000_000) return error('too_big', 'The video is over 50 MB.');
    if (image && image.length > MAX_IMAGE_BYTES) return error('too_big', 'The image is over 20 MB.');
    if (image && !imageBytesMatch(imageType, image)) return error('bad_request', 'The image bytes do not match their type.');
    // Font files: plain names, a matching type, 10 of 5 MB at most.
    const fonts = [];
    if (files.fonts !== undefined) {
      if (!Array.isArray(files.fonts)) return error('bad_request', 'files.fonts is not a list.');
      if (files.fonts.length > MAX_FONTS) return error('too_big', 'More than 10 fonts.');
      const names = new Set();
      for (const f of files.fonts) {
        if (!validFontName(f?.name) || names.has(f.name.toLowerCase())) return error('bad_request', `The font name ${String(f?.name)} is not allowed.`);
        names.add(f.name.toLowerCase());
        const type = FONT_TYPE[f.name.split('.').pop().toLowerCase()];
        if (typeof f.data !== 'string' || !f.data.startsWith(`data:${type};`)) return error('bad_request', `The font ${f.name} is not a ${type} data URL.`);
        const bytes = decodeDataUrl(f.data, 'font/');
        if (!bytes || bytes.length > MAX_FONT_BYTES) return error('too_big', `The font ${f.name} is over 5 MB.`);
        if (!fontBytesMatch(bytes)) return error('bad_request', `The font ${f.name} is not a font file.`);
        fonts.push({ name: f.name, bytes });
      }
    }
    const faviconExt = { 'image/png': 'png', 'image/svg+xml': 'svg', 'image/x-icon': 'ico', 'image/jpeg': 'jpg', 'image/webp': 'webp' }[String(files.favicon).slice(5).split(/[;,]/)[0]] ?? 'png';
    const html = typeof files.html === 'string' ? files.html : '';
    const css = typeof files.css === 'string' ? files.css : '';
    const bytes =
      (screenshot?.length ?? 0) +
      (preview?.length ?? 0) +
      (favicon?.length ?? 0) +
      (image?.length ?? 0) +
      (video?.length ?? 0) +
      fonts.reduce((sum, f) => sum + f.bytes.length, 0) +
      results.reduce((sum, r) => sum + r.bytes.length, 0) +
      Buffer.byteLength(html) +
      Buffer.byteLength(css) +
      Buffer.byteLength(text);
    if (bytes > MAX_SAVE_BYTES) {
      return error('too_big', `This save is ${Math.round(bytes / 1_000_000)} MB. The limit is ${MAX_SAVE_BYTES / 1_000_000} MB.`);
    }

    const created = new Date(save.createdAt);
    const folder = saveFolderName({ title: save.title, id: save.id, createdAt: Number.isNaN(created.getTime()) ? this.now() : created });
    const spaceDir = join(this.spacesDir, save.space);
    const tmp = join(spaceDir, `.tmp-${save.id}`);
    try {
      rmSync(tmp, { recursive: true, force: true });
      mkdirSync(tmp, { recursive: true });
      const written = {};
      if (screenshot) {
        writeFileSync(join(tmp, 'screenshot.png'), screenshot);
        written.screenshot = 'screenshot.png';
      }
      if (preview) {
        writeFileSync(join(tmp, 'preview.webp'), preview);
        written.preview = 'preview.webp';
      }
      if (html) {
        mkdirSync(join(tmp, 'code'), { recursive: true });
        writeFileSync(join(tmp, 'code', 'index.html'), html);
        written.html = 'code/index.html';
      }
      if (css) {
        mkdirSync(join(tmp, 'code'), { recursive: true });
        writeFileSync(join(tmp, 'code', 'styles.css'), css);
        written.css = 'code/styles.css';
      }
      if (video) {
        const name = `motion.${VIDEO_EXT[videoType]}`;
        writeFileSync(join(tmp, name), video);
        written.video = name;
      }
      if (image) {
        const name = `image.${IMAGE_EXT[imageType]}`;
        writeFileSync(join(tmp, name), image);
        written.image = name;
      }
      if (fonts.length) {
        mkdirSync(join(tmp, 'fonts'), { recursive: true });
        for (const f of fonts) writeFileSync(join(tmp, 'fonts', f.name), f.bytes);
        written.fonts = fonts.map((f) => `fonts/${f.name}`);
      }
      // save.json lists only the files that were really written.
      const out = { ...save };
      if (text) {
        const name = save.kind === 'prompt' ? (save.prompt?.format === 'markdown' ? 'prompt.md' : 'prompt.txt') : `code/snippet.${SNIPPET_EXT[save.code?.language] ?? 'txt'}`;
        if (name.startsWith('code/')) mkdirSync(join(tmp, 'code'), { recursive: true });
        writeFileSync(join(tmp, name), text);
        written.text = name;
      }
      if (results.length) {
        mkdirSync(join(tmp, 'results'), { recursive: true });
        written.results = results.map((r, i) => {
          writeFileSync(join(tmp, 'results', `${i + 1}.${r.ext}`), r.bytes);
          return `results/${i + 1}.${r.ext}`;
        });
        // The card shows the first result, without a copy.
        written.preview ??= written.results[0];
        out.prompt = { ...save.prompt, nextResult: results.length + 1 };
      }
      // Like the Swift host: favicon.<ext> next to save.json, its name in source.favicon.
      if (favicon) {
        writeFileSync(join(tmp, `favicon.${faviconExt}`), favicon);
        out.source = { ...save.source, favicon: `favicon.${faviconExt}` };
      }
      // motion.video names the recording, as the Swift host sets it.
      if (written.video && out.motion) out.motion = { ...out.motion, video: written.video };
      if (Object.keys(written).length) out.files = written;
      else delete out.files;
      writeFileSync(join(tmp, 'save.json'), `${JSON.stringify(out, null, 2)}\n`);
      renameSync(tmp, join(spaceDir, folder));
    } catch (e) {
      rmSync(tmp, { recursive: true, force: true });
      return error('write_failed', e instanceof Error ? e.message : String(e));
    }
    if (!this.licensed) this.recordSave();
    return { ok: true, id: save.id, path: `spaces/${save.space}/${folder}` };
  }
}
