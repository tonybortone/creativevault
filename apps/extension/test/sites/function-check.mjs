// Every function a person can use in the extension, one by one, in real
// Google Chrome against the real host: how picking starts, every kind of
// save, selections and code, tall parts, Save to, the receipt, the error
// states, and pages that are hard to capture. Each check writes a row to
// report.json and a screenshot. Not part of npm test: it needs the network,
// Google Chrome and a built debug host.
//
//   CV_REAL_HOST=<debug creativevault-host> CHECK_OUT=<folder> [CHECK_SHOTS=<folder>] [CHECK_ONLY=id,id] [CHECK_BUILD=release] npm run test:functions
//
// CHECK_BUILD=release runs the plain dist, as people get it: no tabs or
// <all_urls>, a closed shadow root, and the popup opened as the toolbar
// button opens it, which grants activeTab. The shortcut and the right click
// menu cannot be pressed by a script, so those rows run on the test build,
// through the handlers Chrome calls.
//
// Chrome starts through harness.mjs and launch.mjs: a fresh temporary profile,
// the test build loaded over CDP, the host on a library and support folder in
// CHECK_OUT. Nothing touches the user's Chrome profile, library or licence.
//
// Open on the receipt runs against the mock host only: the real host hands
// the link to macOS, which would start the CreativeVault app installed on
// this Mac. The mock records the link instead.

import { createServer } from 'node:http';
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { startChrome, sleep } from './harness.mjs';

const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.CHECK_OUT;
if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built debug creativevault-host and CHECK_OUT to a folder.');
  process.exit(2);
}
const SHOTS = process.env.CHECK_SHOTS || join(OUT, 'shots');
const ONLY = process.env.CHECK_ONLY ? new Set(process.env.CHECK_ONLY.split(',')) : null;
const BUILD = process.env.CHECK_BUILD === 'release' ? 'release' : 'test';
const RELEASE = BUILD === 'release';
/** A row that cannot run on this build, and why. */
class NotHere extends Error {}
mkdirSync(SHOTS, { recursive: true });
const FIXTURES = fileURLToPath(new URL('../fixtures/', import.meta.url));

// ---------------------------------------------------------------------------
// Fixture pages, on two origins (an iframe or a stylesheet from another site).

const TYPES = { '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png', '.js': 'text/javascript', '.woff2': 'font/woff2' };
async function serve(host, cross = '') {
  const server = createServer(async (req, res) => {
    const path = decodeURIComponent(new URL(req.url ?? '/', 'http://x').pathname);
    const file = normalize(join(FIXTURES, path === '/' ? 'landing.html' : path));
    if (!file.startsWith(FIXTURES)) return void res.writeHead(403).end();
    try {
      let body = await readFile(file);
      if (extname(file) === '.html') body = body.toString('utf8').replaceAll('CROSS_ORIGIN', cross);
      res.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream', 'cache-control': 'no-store' });
      res.end(body);
    } catch {
      res.writeHead(404).end('Not found');
    }
  });
  await new Promise((r) => server.listen(0, host, r));
  return { origin: `http://${host}:${server.address().port}`, close: () => new Promise((r) => server.close(() => r())) };
}
// Two ports are two origins: the second one stands in for another site.
const crossServer = await serve('127.0.0.1');
const server = await serve('127.0.0.1', crossServer.origin);
const FIX = (name) => `${server.origin}/${name}`;

// ---------------------------------------------------------------------------
// The library.

function allSaves(library) {
  const spaces = join(library, 'spaces');
  const out = [];
  if (!existsSync(spaces)) return out;
  for (const space of readdirSync(spaces)) {
    const dir = join(spaces, space);
    if (!existsSync(join(dir, 'space.json'))) continue;
    for (const folder of readdirSync(dir)) {
      const saveDir = join(dir, folder);
      if (folder.startsWith('.') || !existsSync(join(saveDir, 'save.json'))) continue;
      const files = readdirSync(saveDir, { recursive: true, withFileTypes: true })
        .filter((d) => d.isFile())
        .map((d) => join(d.parentPath, d.name).slice(saveDir.length + 1))
        .sort();
      out.push({ dir: saveDir, space, save: JSON.parse(readFileSync(join(saveDir, 'save.json'), 'utf8')), files });
    }
  }
  return out;
}

/** The saves written since `before` (a set of folders), waiting up to `ms` for at least `n`. */
async function newSaves(library, before, n = 1, ms = 20000) {
  for (let t = 0; t < ms; t += 250) {
    const added = allSaves(library).filter((s) => !before.has(s.dir));
    if (added.length >= n) return added;
    await sleep(250);
  }
  return allSaves(library).filter((s) => !before.has(s.dir));
}
const folders = (library) => new Set(allSaves(library).map((s) => s.dir));

function addSpace(library, name, folder, colour = 'pink') {
  const dir = join(library, 'spaces', folder);
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, 'space.json'), `${JSON.stringify({ name, colour, created: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z') }, null, 2)}\n`);
}

// ---------------------------------------------------------------------------
// Driving the extension.

/** Calls one of the test build's hooks in the service worker for the page's tab. */
async function hook(c, page, name, extra) {
  if (RELEASE) {
    if (name === 'counts' || name === 'otherClients') return null;
    throw new NotHere(`Chrome cannot press ${name === 'menu' ? 'its right click menu' : 'an extension shortcut'} for a script; the test build calls the same handler`);
  }
  return c.worker.evaluate(
    async ({ url, name, extra }) => {
      const tab = (await chrome.tabs.query({})).find((t) => t.url === url);
      const hooks = globalThis.__cvTest;
      if (name === 'shortcut') return hooks.handleCommand('start-picker', tab);
      if (name === 'menu') return hooks.handleMenuClick({ menuItemId: 'cv-save-selection', editable: false, pageUrl: url, frameId: extra?.frameId ?? 0, selectionText: extra?.text }, tab);
      if (name === 'counts') return hooks.fullCaptures();
      if (name === 'otherClients') return hooks.respectOtherClients(extra);
      return null;
    },
    { url: page.url(), name, extra },
  );
}

async function goto(page, url) {
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
  await sleep(1200);
}

async function startPicking(c, page) {
  await c.runFromPopup(page, 'pick');
  await c.ui(page).wait('[data-testid="cv-bar"]');
  await sleep(300);
}

/** A kind in the capture bar, as a click. */
async function barItem(c, page, item) {
  await c.ui(page).click(`[data-testid="cv-bar"] [data-item="${item}"]`);
  await sleep(250);
}

/** Moves the pointer onto the element, presses ↑ `ups` times, then `key`. */
async function pick(page, selector, { ups = 0, key = 'Enter', at = 'centre', frame = null } = {}) {
  const el = (frame ? page.frameLocator(frame) : page).locator(selector).first();
  await el.scrollIntoViewIfNeeded({ timeout: 5000 }).catch(() => undefined);
  const box = await el.boundingBox();
  if (!box) throw new Error(`${selector} is not on the page`);
  const y = at === 'top' ? box.y + Math.min(20, box.height / 2) : box.y + Math.min(box.height / 2, 200);
  await page.mouse.move(box.x + Math.min(box.width / 2, 300), y, { steps: 4 });
  await sleep(350);
  for (let i = 0; i < ups; i++) {
    await page.keyboard.press('ArrowUp');
    await sleep(120);
  }
  const label = await uiOf(page).text('[data-testid="cv-label"]').catch(() => '');
  await page.keyboard.press(key);
  return label;
}

/** The extension's UI on this page (set per session). */
let uiOf = () => {
  throw new Error('No Chrome yet');
};

/** Chooses a space in the open Save to by typing, like a keyboard user. */
async function chooseSpace(page, name) {
  await uiOf(page).wait('[data-testid="cv-space-picker"] [role="option"]');
  await page.keyboard.type(name.slice(0, 4));
  await sleep(250);
  await page.keyboard.press('Enter');
}

const selectAll = (page, selector) =>
  page.evaluate((sel) => {
    const range = document.createRange();
    range.selectNodeContents(document.querySelector(sel));
    getSelection().removeAllRanges();
    getSelection().addRange(range);
  }, selector);

const text = (s) => (s ?? '').replace(/\s+/g, ' ').trim();

/** Waits for the save card to settle, and gives its words. */
async function saved(c, page) {
  const r = await c.outcome(page);
  if (!r.ok) throw new Error(`Not saved: ${r.text}`);
  return r.text;
}

async function quiet(page) {
  // Out of picking and any card, so the next check starts clean.
  for (let i = 0; i < 3; i++) {
    await page.keyboard.press('Escape').catch(() => undefined);
    await sleep(150);
  }
}

// ---------------------------------------------------------------------------
// Checks.

const results = [];
/** Runs before each check: the run makes more than 20 saves, so the free saves count starts again. */
let beforeEach = () => {};
const freshSaves = (support) => () => {
  for (const name of ['licence-test.json', 'licence.json']) rmSync(join(support, name), { force: true });
};
async function check(id, area, what, run, shotOf) {
  if (ONLY && !ONLY.has(id)) return;
  beforeEach();
  const started = Date.now();
  let row;
  try {
    const detail = await Promise.race([run(), new Promise((_, no) => setTimeout(() => no(new Error('Timed out after 150 s')), 150000))]);
    row = { id, area, what, status: 'works', detail: detail ?? '' };
  } catch (e) {
    row = e instanceof NotHere ? { id, area, what, status: 'test build only', detail: e.message } : { id, area, what, status: 'broken', detail: text(e.message).slice(0, 400) };
  }
  row.build = BUILD;
  row.ms = Date.now() - started;
  const page = shotOf?.();
  if (page) {
    await page.screenshot({ path: join(SHOTS, `${id}.jpg`), type: 'jpeg', quality: 80, scale: 'css', timeout: 10000 }).catch(() => undefined);
    row.shot = `${id}.jpg`;
  }
  results.push(row);
  console.log(`${row.status === 'works' ? 'ok  ' : row.status === 'broken' ? 'FAIL' : 'n/a '} ${id}: ${row.detail}`);
}

function writeReport() {
  writeFileSync(join(OUT, 'report.json'), `${JSON.stringify({ at: new Date().toISOString(), host: HOST, build: BUILD, results }, null, 2)}\n`);
}

// Session A: the real host, two spaces.
{
  const out = join(OUT, 'two-spaces');
  rmSync(out, { recursive: true, force: true });
  const c = await startChrome({ out, host: HOST, build: BUILD, space: { name: 'Inspiration', folder: 'inspiration', colour: 'blue' } });
  uiOf = c.ui;
  addSpace(c.library, 'Moodboard', 'moodboard');
  beforeEach = freshSaves(join(out, 'support'));
  const page = await c.context.newPage();
  const lib = c.library;
  try {
    // How picking starts ------------------------------------------------------
    await check('start-shortcut', 'Start', 'Start picking with the shortcut (⌃⇧C)', async () => {
      await goto(page, FIX('landing.html'));
      await hook(c, page, 'shortcut');
      await c.ui(page).wait('[data-testid="cv-bar"]');
      return 'The capture bar shows; nothing selected, so the shortcut starts picking';
    }, () => page);
    await quiet(page);

    await check('start-popup-done', 'Start', 'Start picking from the toolbar popup, then Done', async () => {
      await goto(page, FIX('landing.html'));
      await startPicking(c, page);
      await c.ui(page).click('[data-testid="cv-bar"] [data-item="done"]');
      await c.ui(page).wait('[data-testid="cv-bar"]', { gone: true, ms: 5000 });
      // The overlay fades out, then goes.
      for (let i = 0; i < 20 && (await page.locator('[data-creativevault]').count()); i++) await sleep(150);
      if (await page.locator('[data-creativevault]').count()) throw new Error('Our overlay stayed on the page 3 s after Done');
      return 'Pick starts the capture bar; Done removes everything we drew';
    }, () => page);

    await check('start-menu-esc', 'Start', 'Right click menu: Save selection to CreativeVault, then Esc', async () => {
      await goto(page, FIX('prompt-card.html'));
      await selectAll(page, '#prompt');
      await hook(c, page, 'menu');
      await c.ui(page).wait('[data-testid="cv-picker-head"]');
      const chip = await c.ui(page).text('[data-testid="cv-picker-head"] .cv-kind-chip');
      await page.keyboard.press('Escape');
      await c.ui(page).wait('[data-testid="cv-space-picker"]', { gone: true, ms: 5000 });
      return `Save to opens with ${chip}; Esc closes it and saves nothing`;
    }, () => page);
    await quiet(page);

    // Saves on real pages -------------------------------------------------------
    await check('section-real', 'Save', 'Section, on stripe.com, with Save to listing both spaces and picking carrying on', async () => {
      await goto(page, 'https://stripe.com/');
      await c.declineCookies(page);
      const before = folders(lib);
      await startPicking(c, page);
      const label = await pick(page, 'h1', { ups: 2 });
      await c.ui(page).wait('[data-testid="cv-space-picker"] [role="option"]');
      const names = await c.ui(page).texts('[data-testid="cv-space-picker"] [role="option"]');
      if (!names.some((n) => n.includes('Inspiration')) || !names.some((n) => n.includes('Moodboard'))) throw new Error(`Save to lists ${names.join(', ')}`);
      await chooseSpace(page, 'Inspiration');
      const words = await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (!s || s.save.kind !== 'section') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      const has = ['save.json', 'preview.webp', 'screenshot.png', 'code/index.html'].filter((f) => !s.files.includes(f));
      if (has.length) throw new Error(`Missing ${has.join(', ')}`);
      // Picking carries on for the next save.
      await c.ui(page).wait('[data-testid="cv-bar"]', { ms: 8000 });
      return `${label} saved as section "${s.save.title}" to Inspiration (${s.files.length} files); Save to listed ${names.length} spaces; the bar came back. Card: ${words.slice(0, 90)}`;
    }, () => page);

    await check('duplicate', 'Errors', 'The same part saved twice', async () => {
      const before = folders(lib);
      await pick(page, 'h1', { ups: 2 });
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const added = await newSaves(lib, before);
      const same = allSaves(lib).filter((s) => s.save.title === added[0]?.save.title);
      if (same.length < 2) throw new Error(`Only ${same.length} save with that title`);
      return `Saved again, as its own save (${same.length} with the title "${added[0].save.title}"). The Mac app is what flags it as a duplicate`;
    }, () => page);

    await check('receipt-copy', 'Receipt', 'The receipt and Copy for AI', async () => {
      const u = c.ui(page);
      if (!(await u.visible('[data-testid="cv-copy-ai"]').catch(() => false))) {
        await pick(page, 'h1', { ups: 2 });
        await chooseSpace(page, 'Moodboard');
        await saved(c, page);
      }
      const sub = await u.text('[data-testid="cv-progress"] .cv-sub').catch(() => '');
      await c.context.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: 'https://stripe.com' }).catch(() => undefined);
      await u.click('[data-testid="cv-copy-ai"]');
      await sleep(400);
      const after = await u.text('[data-testid="cv-copy-ai"]');
      const clip = await page.evaluate(() => navigator.clipboard.readText()).catch(() => null);
      if (after !== 'Copied') throw new Error(`The button says ${after}`);
      return `Receipt: "${sub}". Copy for AI says Copied${clip ? `; the clipboard holds ${clip.length} characters starting "${text(clip).slice(0, 60)}"` : ''}`;
    }, () => page);

    await check('new-space', 'Save to', 'New space… from Save to', async () => {
      const before = folders(lib);
      await pick(page, 'h1', { ups: 1 });
      await c.ui(page).wait('[data-testid="cv-space-picker"] [role="option"]');
      await page.keyboard.type('Checked pages');
      for (let i = 0; i < 25 && !(await c.ui(page).texts('[data-testid="cv-space-picker"] [role="option"]')).some((t) => /New space/i.test(t)); i++) await sleep(200);
      await page.keyboard.press('Enter');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (!existsSync(join(lib, 'spaces', 'checked-pages', 'space.json'))) throw new Error('No checked-pages space folder');
      if (s?.space !== 'checked-pages') throw new Error(`Saved into ${s?.space}`);
      return 'Typing a new name offers New space; Enter makes the space and saves into it';
    }, () => page);
    await quiet(page);

    await check('fonts-colours', 'Save', 'Fonts and Colours, from the popup, on linear.app', async () => {
      await goto(page, 'https://linear.app/');
      await c.declineCookies(page);
      const before = folders(lib);
      await c.runFromPopup(page, 'found');
      await c.ui(page).wait('[data-testid="cv-found-save"]', { ms: 20000 });
      for (let i = 0; i < 60 && (await c.ui(page).prop('[data-testid="cv-found-save"]', 'disabled')); i++) await sleep(250);
      await c.ui(page).click('[data-testid="cv-found-save"]');
      const added = await newSaves(lib, before, 2, 30000);
      const kinds = added.map((s) => s.save.kind);
      if (!kinds.includes('font') || !kinds.includes('colours')) throw new Error(`Saved ${kinds.join(', ') || 'nothing'}`);
      const fonts = added.filter((s) => s.save.kind === 'font').map((s) => s.save.title);
      const colours = added.find((s) => s.save.kind === 'colours');
      return `${fonts.length} font saves (${fonts.slice(0, 3).join(', ')}) and a colours save with ${colours.save.colours?.length ?? '?'} colours`;
    }, () => page);
    await quiet(page);

    await check('link', 'Save', 'Link, from the popup, on stripe.com', async () => {
      await goto(page, 'https://stripe.com/');
      const before = folders(lib);
      await c.runFromPopup(page, 'link');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'link') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as link "${s.save.title}" with ${s.files.filter((f) => f !== 'save.json').join(', ')}`;
    }, () => page);
    await quiet(page);

    await check('video-link', 'Save', 'A video link, from the popup, on youtube.com', async () => {
      await goto(page, 'https://www.youtube.com/watch?v=jNQXAC9IVRw');
      await c.declineCookies(page);
      const before = folders(lib);
      await c.runFromPopup(page, 'link');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'video') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as video "${s.save.title}"`;
    }, () => page);
    await quiet(page);

    await check('post-link', 'Save', 'A post link, from the popup, on a dribbble.com shot', async () => {
      await goto(page, 'https://dribbble.com/shots/popular');
      await c.declineCookies(page);
      const href = await page.evaluate(() => [...document.querySelectorAll('a[href]')].map((a) => a.href).find((h) => /\/shots\/\d+/.test(h)));
      if (!href) throw new Error('No shot link on the popular page');
      await goto(page, href);
      const before = folders(lib);
      await c.runFromPopup(page, 'link');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'post') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as post "${s.save.title}"`;
    }, () => page);
    await quiet(page);

    await check('strict-csp', 'Pages', 'A site with a strict Content Security Policy (github.com)', async () => {
      await goto(page, 'https://github.com/');
      const csp = await page.evaluate(async () => (await fetch(location.href, { method: 'HEAD' })).headers.get('content-security-policy') ?? '');
      const before = folders(lib);
      await startPicking(c, page);
      const label = await pick(page, 'h1', { ups: 1 });
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'section') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `${label} saved as section with ${s.files.length} files; the page's policy: ${csp ? csp.slice(0, 60) : 'none read'}…`;
    }, () => page);
    await quiet(page);

    await check('blocked-site', 'Pages', 'A site Chrome keeps extensions out of (Chrome Web Store)', async () => {
      await goto(page, 'https://chromewebstore.google.com/');
      // A new profile meets Google's cookie choice first, on consent.google.com: decline, then the store.
      if (!page.url().startsWith('https://chromewebstore.google.com/')) {
        await c.declineCookies(page);
        await page.waitForURL(/^https:\/\/chromewebstore\.google\.com\//, { timeout: 20000 });
        await sleep(1000);
      }
      const popup = await c.popup(page);
      for (let i = 0; i < 40 && !(await popup.visible('[data-testid="cannot-capture"]')); i++) await sleep(250);
      const words = text(await popup.text('[data-testid="cannot-capture"]'));
      if (!words) throw new Error('The popup shows no cannot capture message');
      await popup.screenshot(join(SHOTS, 'blocked-site-popup.jpg')).catch(() => undefined);
      const pickDisabled = await popup.disabled('[data-testid="pick"]').catch(() => null);
      await popup.close();
      return `The popup says "${words}"${pickDisabled ? '; Pick is off' : ''}`;
    }, () => page);

    // Fixture pages: kinds and flows that need a known page ------------------------
    await check('image', 'Save', 'Image, in Image mode', async () => {
      await goto(page, FIX('landing.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'image');
      await pick(page, '#poster');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'image') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as image with ${s.files.filter((f) => f !== 'save.json').join(', ')}`;
    }, () => page);

    await check('icon', 'Save', 'Icon, in Image mode', async () => {
      const before = folders(lib);
      await pick(page, '#icon-bolt');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'icon') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as icon with ${s.files.filter((f) => f !== 'save.json').join(', ')}`;
    }, () => page);
    await quiet(page);

    await check('image-in-frame', 'Save', 'Image and icon inside a frame the page wrote (a Try it page)', async () => {
      await goto(page, FIX('tryit.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'image');
      await pick(page, '#pic', { frame: '#result' });
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      await pick(page, '#icon', { frame: '#result' });
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const added = await newSaves(lib, before, 2);
      const kinds = added.map((s) => s.save.kind).sort();
      if (kinds.join() !== 'icon,image') throw new Error(`Saved ${kinds.join(', ') || 'nothing'}`);
      return 'The picture saved as an image with its original file, and the icon as an icon, both from inside the frame';
    }, () => page);
    await quiet(page);

    await check('image-w3schools-tryit', 'Save', 'Image mode on a w3schools.com Try it page (the founder’s case)', async () => {
      await goto(page, 'https://www.w3schools.com/html/tryit.asp?filename=tryhtml_images_w3schools');
      const consent = page.frameLocator('#fast-cmp-iframe').getByRole('button', { name: /decline|reject/i }).first();
      if (await consent.isVisible({ timeout: 5000 }).catch(() => false)) {
        await consent.click();
        await sleep(1200);
      }
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'image');
      const label = await pick(page, 'img', { frame: '#iframeResult' });
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'image' && s?.save.kind !== 'icon') throw new Error(`Outline "${label}", saved ${s?.save.kind ?? 'nothing'}`);
      return `${label}: the example picture in the result frame saved as ${s.save.kind}`;
    }, () => page);
    await quiet(page);

    /** Draws an area with the mouse, from one window point to another, holding at the end for `hold` ms. */
    const drawArea = async (from, to, hold = 0) => {
      await page.mouse.move(from.x, from.y);
      await page.mouse.down();
      await page.mouse.move(to.x, to.y, { steps: 6 });
      if (hold) await sleep(hold);
      if (to.back) await page.mouse.move(to.x, to.back, { steps: 3 });
      await page.mouse.up();
      await sleep(250);
    };
    const pngSize = (file) => {
      const b = readFileSync(file);
      return { width: b.readUInt32BE(16), height: b.readUInt32BE(20) };
    };

    await check('area', 'Area', 'Area: drag a rectangle, Return saves exactly that area as a section', async () => {
      await goto(page, FIX('landing.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'area');
      await drawArea({ x: 100, y: 150 }, { x: 620, y: 300 });
      const label = await c.ui(page).text('[data-testid="cv-area-label"]');
      if (!label.includes('Area · 520 × 150')) throw new Error(`The label says "${label}"`);
      await page.keyboard.press('Enter');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'section') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      const png = pngSize(join(s.dir, 'screenshot.png'));
      const dpr = await page.evaluate(() => devicePixelRatio);
      if (s.save.box.width !== 520 || s.save.box.height !== 150 || Math.abs(png.width - 520 * dpr) > 2 || Math.abs(png.height - 150 * dpr) > 2) throw new Error(`Box ${JSON.stringify(s.save.box)}, screenshot ${png.width} × ${png.height}`);
      return `"${label}"; saved as section "${s.save.title}", box 520 × 150, screenshot.png ${png.width} × ${png.height} (exactly the area)`;
    }, () => page);
    await quiet(page);

    await check('area-tall', 'Area', 'Area taller than the window: dragging at the bottom edge scrolls the page', async () => {
      await goto(page, FIX('tall-band.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'area');
      const height = await page.evaluate(() => innerHeight);
      await drawArea({ x: 60, y: 40 }, { x: 700, y: height - 4, back: height - 200 }, 2500);
      await page.keyboard.press('Enter');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (!s || s.save.box.height <= height) throw new Error(`Box ${JSON.stringify(s?.save.box)} in a window ${height} px tall`);
      const png = pngSize(join(s.dir, 'screenshot.png'));
      return `Saved ${s.save.box.width} × ${s.save.box.height} in a window ${height} px tall; screenshot.png ${png.width} × ${png.height}`;
    }, () => page);
    await quiet(page);

    await check('area-real', 'Area', 'Area on a real page (stripe.com)', async () => {
      await goto(page, 'https://stripe.com/');
      await c.declineCookies(page);
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'area');
      await drawArea({ x: 120, y: 160 }, { x: 900, y: 520 });
      await page.keyboard.press('Enter');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'section') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved "${s.save.title}", ${s.save.box.width} × ${s.save.box.height}, ${s.save.colours?.length ?? 0} colours and ${s.save.fonts?.length ?? 0} fonts from inside the area`;
    }, () => page);
    await quiet(page);

    /** Colour of points of a picture or a video frame, decoded in the page. */
    const sample = (data, kind, points) =>
      page.evaluate(
        async ({ data, kind, points }) => {
          let source;
          if (kind === 'video') {
            source = document.createElement('video');
            source.muted = true;
            source.src = data;
            await new Promise((r, no) => {
              source.onloadeddata = r;
              source.onerror = () => no(new Error('The video does not play'));
            });
            source.currentTime = Math.min(1, source.duration / 2 || 1);
            await new Promise((r) => (source.onseeked = r));
          } else {
            source = new Image();
            source.src = data;
            await source.decode();
          }
          const w = source.videoWidth || source.naturalWidth;
          const h = source.videoHeight || source.naturalHeight;
          const canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = h;
          const ctx = canvas.getContext('2d');
          ctx.drawImage(source, 0, 0);
          return { w, h, px: points.map(([x, y]) => [...ctx.getImageData(Math.round(x * w), Math.round(y * h), 1, 1).data.slice(0, 3)]) };
        },
        { data, kind, points },
      );
    const red = ([r, g, b]) => r > 170 && g < 80 && b < 80;
    const blue = ([r, g, b]) => b > 170 && r < 80 && g < 80;

    await check('record', 'Motion', 'Record an area for 3 seconds: the video is only that area', async () => {
      if (!RELEASE) throw new NotHere('Recording needs the toolbar button to have been used on the page, which the release run does');
      await goto(page, FIX('record-area.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'motion');
      const box = await page.locator('#box').boundingBox();
      await page.mouse.move(box.x, box.y);
      await page.mouse.down();
      await page.mouse.move(box.x + box.width, box.y + box.height, { steps: 8 });
      await page.mouse.up();
      await c.ui(page).wait('[data-testid="cv-motion-bar"] [data-item="record"]');
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="record"]');
      await c.ui(page).wait('[data-testid="cv-motion-bar"] [data-item="stop"]');
      const label = await c.ui(page).text('[data-testid="cv-area-label"]');
      await sleep(3000);
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="stop"]');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      const videoFile = s?.files.find((f) => /^motion\.(mp4|webm)$/.test(f));
      if (s?.save.kind !== 'motion' || !videoFile || s.save.motion?.video !== videoFile) throw new Error(`Saved ${s?.save.kind ?? 'nothing'}: ${s?.files.join(', ')}; motion ${JSON.stringify(s?.save.motion)}`);
      const bytes = readFileSync(join(s.dir, videoFile));
      const type = videoFile.endsWith('mp4') ? 'video/mp4' : 'video/webm';
      // One frame of the video and the save's own picture of the same rectangle: red left, blue right.
      const points = [
        [0.2, 0.15],
        [0.8, 0.15],
        [0.2, 0.85],
        [0.8, 0.85],
      ];
      const frame = await sample(`data:${type};base64,${bytes.toString('base64')}`, 'video', points);
      const shot = await sample(`data:image/png;base64,${readFileSync(join(s.dir, 'screenshot.png')).toString('base64')}`, 'image', points);
      const ok = (px) => red(px[0]) && blue(px[1]) && red(px[2]) && blue(px[3]);
      if (!ok(frame.px) || !ok(shot.px)) throw new Error(`Frame ${JSON.stringify(frame.px)}, screenshot ${JSON.stringify(shot.px)}`);
      if (Math.abs(frame.w / frame.h - 400 / 300) > 0.02) throw new Error(`The video is ${frame.w} × ${frame.h}, not the area's shape`);
      return `"${label}"; saved ${videoFile} (${Math.round(bytes.length / 1024)} KB, ${frame.w} × ${frame.h}); one frame and screenshot.png of the same rectangle match, red left and blue right`;
    }, () => page);
    await quiet(page);

    await check('record-cancel', 'Motion', 'Cancel a recording: nothing is kept', async () => {
      if (!RELEASE) throw new NotHere('Recording needs the toolbar button to have been used on the page, which the release run does');
      await goto(page, FIX('record-area.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'motion');
      const box = await page.locator('#box').boundingBox();
      await page.mouse.move(box.x + 10, box.y + 10);
      await page.mouse.down();
      await page.mouse.move(box.x + 200, box.y + 200, { steps: 6 });
      await page.mouse.up();
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="record"]');
      await c.ui(page).wait('[data-testid="cv-motion-bar"] [data-item="stop"]');
      await sleep(1000);
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="cancel"]');
      await sleep(1500);
      const added = await newSaves(lib, before, 1, 2000);
      if (added.length) throw new Error(`Saved ${added.length}`);
      return 'Cancel stopped the recording and kept nothing';
    }, () => page);
    await quiet(page);

    await check('record-same-page', 'Motion', 'Record while the page changes its address (pushState, then a #hash): Stop and save keeps the video', async () => {
      if (!RELEASE) throw new NotHere('Recording needs the toolbar button to have been used on the page, which the release run does');
      await goto(page, FIX('record-area.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'motion');
      const box = await page.locator('#box').boundingBox();
      await page.mouse.move(box.x, box.y);
      await page.mouse.down();
      await page.mouse.move(box.x + box.width, box.y + box.height, { steps: 8 });
      await page.mouse.up();
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="record"]');
      await c.ui(page).wait('[data-testid="cv-motion-bar"] [data-item="stop"]');
      // A site opening a shot or the next video without loading a new page.
      await sleep(1000);
      await page.evaluate(() => history.pushState({}, '', '/record-area.html?shot=1'));
      await sleep(1000);
      await page.evaluate(() => (location.hash = 'more'));
      await sleep(1000);
      if (!(await c.ui(page).visible('[data-testid="cv-motion-bar"] [data-item="stop"]'))) throw new Error(`The recording ended: ${await c.ui(page).text('[data-testid="cv-notice"]').catch(() => '')}`);
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="stop"]');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      const videoFile = s?.files.find((f) => /^motion\.(mp4|webm)$/.test(f));
      if (s?.save.kind !== 'motion' || !videoFile) throw new Error(`Saved ${s?.save.kind ?? 'nothing'}: ${s?.files.join(', ')}`);
      return `Recorded through pushState and a #hash change; saved ${videoFile} (${Math.round(readFileSync(join(s.dir, videoFile)).length / 1024)} KB)`;
    }, () => page);
    await quiet(page);

    await check('record-reload', 'Motion', 'Reload the page while it records: nothing is kept, and the page says so at once', async () => {
      if (!RELEASE) throw new NotHere('Recording needs the toolbar button to have been used on the page, which the release run does');
      await goto(page, FIX('record-area.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'motion');
      const box = await page.locator('#box').boundingBox();
      await page.mouse.move(box.x, box.y);
      await page.mouse.down();
      await page.mouse.move(box.x + box.width, box.y + box.height, { steps: 8 });
      await page.mouse.up();
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="record"]');
      await c.ui(page).wait('[data-testid="cv-motion-bar"] [data-item="stop"]');
      await sleep(1500);
      const reloaded = Date.now();
      await page.reload({ waitUntil: 'load' });
      await c.ui(page).wait('[data-testid="cv-notice"]', { ms: 8000 });
      const said = await c.ui(page).text('[data-testid="cv-notice"]');
      const ms = Date.now() - reloaded;
      if (!/reloaded, so nothing was kept/.test(said)) throw new Error(`The page said: ${said}`);
      const added = await newSaves(lib, before, 1, 2000);
      if (added.length) throw new Error(`Saved ${added.length}`);
      return `Nothing kept; ${Math.round(ms / 100) / 10} s after the reload the page said "${said}"`;
    }, () => page);
    await quiet(page);

    await check('motion', 'Save', 'Animation, in Motion mode', async () => {
      await goto(page, FIX('landing.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await barItem(c, page, 'motion');
      await pick(page, '#cta');
      // Return chooses the part; Save timing keeps its timing alone.
      await c.ui(page).wait('[data-testid="cv-motion-bar"]');
      await c.ui(page).click('[data-testid="cv-motion-bar"] [data-item="save-timing"]');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'motion') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as motion "${s.save.title}"${s.save.motion ? `, ${Object.keys(s.save.motion).join(', ')}` : ''}`;
    }, () => page);
    await quiet(page);

    await check('page', 'Save', 'Whole page, from the popup', async () => {
      await goto(page, FIX('landing.html'));
      const before = folders(lib);
      await c.runFromPopup(page, 'page');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'page') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      return `Saved as page, ${s.save.box?.width ?? '?'} × ${s.save.box?.height ?? '?'}`;
    }, () => page);
    await quiet(page);

    await check('prompt-results', 'Text', 'A selection as Prompt, with the picture next to it as a result', async () => {
      await goto(page, FIX('prompt-card.html'));
      await selectAll(page, '#prompt');
      const before = folders(lib);
      await hook(c, page, 'shortcut');
      await c.ui(page).wait('[data-testid="cv-picker-head"]');
      const chip = await c.ui(page).text('[data-testid="cv-picker-head"] .cv-kind-chip');
      const box = await c.ui(page).prop('[data-testid="cv-results"]', 'checked');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'prompt') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      if (!s.files.includes('prompt.txt') || !s.files.some((f) => f.startsWith('results/'))) throw new Error(`Files ${s.files.join(', ')}`);
      return `${chip}, results box ${box ? 'on' : 'off'}; saved prompt.txt and ${s.files.filter((f) => f.startsWith('results/')).join(', ')}`;
    }, () => page);
    await quiet(page);

    await check('code-selection', 'Text', 'A selection in a code block as Code', async () => {
      await goto(page, FIX('docs-code.html'));
      await selectAll(page, '#code code');
      const before = folders(lib);
      await hook(c, page, 'shortcut');
      await c.ui(page).wait('[data-testid="cv-picker-head"]');
      const chip = await c.ui(page).text('[data-testid="cv-picker-head"] .cv-kind-chip');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'code' || !s.files.includes('code/snippet.ts')) throw new Error(`Saved ${s?.save.kind ?? 'nothing'}: ${s?.files.join(', ')}`);
      return `${chip}; saved code/snippet.ts, ${s.save.code?.language}, ${s.save.code?.lines} lines`;
    }, () => page);
    await quiet(page);

    await check('code-block', 'Text', 'A code block picked in Section mode, saved as Code', async () => {
      await goto(page, FIX('docs-code.html'));
      const before = folders(lib);
      await startPicking(c, page);
      const label = await pick(page, '#code');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'code') throw new Error(`Outline said "${label}", saved ${s?.save.kind ?? 'nothing'}`);
      return `The outline said "${label}"; saved code/snippet.ts`;
    }, () => page);
    await quiet(page);

    for (const [id, zoom] of [['tall-100', 1], ['tall-125', 1.25]]) {
      await check(id, 'Tall parts', `A part taller than the window, in one render, at ${Math.round(zoom * 100)} % zoom`, async () => {
        await goto(page, FIX('scroll-moves.html'));
        await c.setZoom(page, zoom);
        const before = folders(lib);
        const counts = await hook(c, page, 'counts');
        let label;
        try {
          await startPicking(c, page);
          label = await pick(page, '#moving', { at: 'top' });
          await chooseSpace(page, 'Inspiration');
          await saved(c, page);
        } finally {
          // Chrome keeps a zoom for the whole site.
          await c.setZoom(page, 1);
        }
        const after = await hook(c, page, 'counts');
        const [s] = await newSaves(lib, before);
        if (counts && after.captured !== counts.captured + 1) throw new Error(`Not one render: ${JSON.stringify(after)} (was ${JSON.stringify(counts)})`);
        if (s?.save.box?.height !== 2400) throw new Error(`Box ${JSON.stringify(s?.save.box)}`);
        // On the release build a script is itself a debugging client on the page, so Chrome's rule makes it stitch here.
        return `${label}: ${counts ? 'one render through the debugger' : 'saved whole (stitched: the script driving Chrome counts as DevTools)'}, box ${s.save.box.width} × ${s.save.box.height}`;
      }, () => page);
      await quiet(page);
    }

    await check('tall-stitch', 'Tall parts', 'The stitch, when another debugging client (as DevTools) is on the tab', async () => {
      await goto(page, FIX('scroll-moves.html'));
      const before = folders(lib);
      const counts = await hook(c, page, 'counts');
      // The harness itself is a debugging client: honouring that makes this tab stitch, as DevTools would.
      await hook(c, page, 'otherClients', true);
      try {
        await startPicking(c, page);
        await pick(page, '#moving', { at: 'top' });
        await chooseSpace(page, 'Inspiration');
        await saved(c, page);
      } finally {
        await hook(c, page, 'otherClients', false);
      }
      const after = await hook(c, page, 'counts');
      const [s] = await newSaves(lib, before);
      if (counts && (after.refused !== counts.refused + 1 || after.captured !== counts.captured)) throw new Error(`Not stitched: ${JSON.stringify(after)}`);
      return `Stitched without a word; box ${s?.save.box?.width} × ${s?.save.box?.height}`;
    }, () => page);
    await quiet(page);

    await check('closed-shadow', 'Pages', 'A part inside a closed shadow root', async () => {
      await goto(page, FIX('closed-shadow.html'));
      const before = folders(lib);
      await startPicking(c, page);
      const label = await pick(page, '#card');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [s] = await newSaves(lib, before);
      if (s?.save.kind !== 'section') throw new Error(`Saved ${s?.save.kind ?? 'nothing'}`);
      const html = existsSync(join(s.dir, 'code/index.html')) ? readFileSync(join(s.dir, 'code/index.html'), 'utf8') : '';
      return `${label} saved as section; preview ${s.files.includes('preview.webp') ? 'yes' : 'no'}; its code ${/Start trial/.test(html) ? 'holds the card' : 'is the host element only (the page keeps the root closed)'}`;
    }, () => page);
    await quiet(page);

    await check('iframe', 'Pages', 'A page with iframes: pick the frame, and save a selection inside another site’s frame', async () => {
      await goto(page, FIX('frames.html'));
      const before = folders(lib);
      await startPicking(c, page);
      const label = await pick(page, '#cross');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [frame] = await newSaves(lib, before);
      if (frame?.save.kind !== 'section') throw new Error(`Frame saved as ${frame?.save.kind ?? 'nothing'}`);
      await quiet(page);
      if (RELEASE) return `${label}: the frame saved as a section (a selection inside it runs on the test build: Chrome's menu cannot be pressed)`;
      // A selection in the cross origin frame reaches the extension as Chrome's selectionText.
      const before2 = folders(lib);
      const words = 'a lighthouse on a cliff at dusk, soft rim light, film grain, wide shot';
      await hook(c, page, 'menu', { frameId: 7, text: words });
      await c.ui(page).wait('[data-testid="cv-picker-head"]');
      await chooseSpace(page, 'Inspiration');
      await saved(c, page);
      const [sel] = await newSaves(lib, before2);
      const kept = sel ? readFileSync(join(sel.dir, 'prompt.txt'), 'utf8') : '';
      if (kept !== words) throw new Error(`The frame's selection saved as "${kept}"`);
      return `${label}: the frame saved as a section; a selection in the other site's frame saved as a prompt`;
    }, () => page);
    await quiet(page);
  } finally {
    writeReport();
    await c.close();
  }
}

// Session B: the real host, one space: a pick saves at once, Shift asks where; then the free saves run out.
{
  const out = join(OUT, 'one-space');
  rmSync(out, { recursive: true, force: true });
  const c = await startChrome({ out, host: HOST, build: BUILD, space: { name: 'Inspiration', folder: 'inspiration', colour: 'blue' } });
  uiOf = c.ui;
  beforeEach = () => {};
  const page = await c.context.newPage();
  const lib = c.library;
  try {
    await check('shift-click', 'Save to', 'One space: a pick saves at once; Shift opens Save to', async () => {
      await goto(page, FIX('landing.html'));
      const before = folders(lib);
      await startPicking(c, page);
      await pick(page, '#hero h1');
      await saved(c, page);
      if ((await newSaves(lib, before)).length !== 1) throw new Error('The pick did not save at once');
      await sleep(600);
      await pick(page, '#features', { key: 'Shift+Enter' });
      await c.ui(page).wait('[data-testid="cv-space-picker"] [role="option"]');
      const names = await c.ui(page).texts('[data-testid="cv-space-picker"] [role="option"]');
      await page.keyboard.press('Escape');
      return `The pick saved at once to Inspiration; Shift opened Save to with ${names.join(', ')}`;
    }, () => page);
    await quiet(page);

    await check('trial-ended', 'Errors', 'The 20 free saves used', async () => {
      for (const name of ['licence-test.json', 'licence.json']) writeFileSync(join(out, 'support', name), `${JSON.stringify({ savesMade: 20 })}\n`);
      await goto(page, FIX('landing.html'));
      const popup = await c.popup(page);
      const status = text(await popup.text('[data-testid="status"]').catch(() => ''));
      const note = text(await popup.text('[data-testid="host-warning"]').catch(() => ''));
      const start = await popup.visible('[data-testid="pick"]').catch(() => false);
      await popup.screenshot(join(SHOTS, 'trial-ended-popup.jpg')).catch(() => undefined);
      await popup.close();
      if (!/free saves/i.test(note) || start) throw new Error(`Popup: "${status}" "${note}"${start ? ', with Start capturing' : ''}`);
      return `Popup: "${status}"; in place of Start capturing: "${note}"`;
    }, () => page);
  } finally {
    writeReport();
    await c.close();
  }
}

// Session C: the mock host, for Open on the receipt.
{
  const out = join(OUT, 'mock-open');
  rmSync(out, { recursive: true, force: true });
  const c = await startChrome({ out, build: BUILD, space: { name: 'Inspiration', folder: 'inspiration', colour: 'blue' } });
  uiOf = c.ui;
  const page = await c.context.newPage();
  try {
    await check('receipt-open', 'Receipt', 'Open on the receipt (mock host: the real one would start the installed app)', async () => {
      await goto(page, FIX('landing.html'));
      await startPicking(c, page);
      await pick(page, '#hero h1');
      await saved(c, page);
      const [s] = allSaves(c.library);
      await c.ui(page).click('[data-testid="cv-open"]');
      const log = join(c.library, '.mock', 'opened.jsonl');
      for (let i = 0; i < 40 && !existsSync(log); i++) await sleep(250);
      const opened = existsSync(log) ? readFileSync(log, 'utf8').trim().split('\n').map((l) => JSON.parse(l).url) : [];
      if (!opened.includes(`creativevault://save/${s.save.id}`)) throw new Error(`Opened ${opened.join(', ') || 'nothing'}`);
      return `The app was asked to open creativevault://save/${s.save.id}`;
    }, () => page);
  } finally {
    writeReport();
    await c.close();
  }
}

await server.close();
await crossServer.close();
writeReport();
const broken = results.filter((r) => r.status !== 'works');
console.log(`\n${results.length - broken.length} of ${results.length} work. Report: ${join(OUT, 'report.json')}`);
process.exit(broken.length ? 1 : 0);
