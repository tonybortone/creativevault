// The whole flow on real websites, in real Google Chrome, against the Swift
// host: pick, Save to, native messaging, the library folder. Not part of
// npm test: it needs the network, Google Chrome and a built host.
//
//   CV_REAL_HOST=<creativevault-host> SITES_OUT=<folder> npm run test:sites
//
// Chrome 137 and later no longer load an unpacked extension from the command
// line, so Chrome starts with --enable-unsafe-extension-debugging on a fresh
// temporary profile and the extension is loaded over CDP (Extensions.loadUnpacked).
// The host runs with CREATIVEVAULT_LIBRARY and CREATIVEVAULT_SUPPORT_DIR in
// SITES_OUT, so the real library and licence are never touched.
//
// activeTab, which a user grants with a click on the toolbar button or the
// shortcut, cannot be granted from a script, so the test extension gets
// <all_urls> (needed for captureVisibleTab), as in the end to end tests. That
// also lets the worker read pictures on other origins, which a user's
// extension can only do when the server allows cross origin reads. So for every
// image and link save the run also checks, from the page, what a user would get.

import { chromium } from '@playwright/test';
import { spawn } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';
import { installHost, EXTENSION_ID } from '../mock-host/install.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
// The test build (npm run build:test): it keeps the popup's ?tab= hook and an open shadow root.
const DIST = join(HERE, '../../dist-test');
const SCHEMA = JSON.parse(readFileSync(join(HERE, '../../../../schema/save.schema.json'), 'utf8'));
const CHROME = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.SITES_OUT;
const PORT = Number(process.env.CDP_PORT || 9341);
const SPACE = 'Real sites';

if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built creativevault-host and SITES_OUT to an empty folder.');
  process.exit(2);
}

/** Each site, and what to save there. Every kind is covered at least once. */
const SITES = [
  { name: 'linear', url: 'https://linear.app/', tasks: ['section', 'icon', 'colours'] },
  { name: 'stripe', url: 'https://stripe.com/', tasks: ['section', 'image', 'link'] },
  { name: 'vercel', url: 'https://vercel.com/', tasks: ['icon', 'page'] },
  { name: 'apple', url: 'https://www.apple.com/', tasks: ['image', 'section'] },
  { name: 'framer', url: 'https://www.framer.com/', tasks: ['section', 'image', 'fonts'] },
  { name: 'dribbble', url: 'https://dribbble.com/shots/popular', tasks: ['image', 'link'] },
  // A post, a video and another video host: the Link action saves them as post and video,
  // with the site's own picture as preview.
  { name: 'dribbble-shot', url: 'https://dribbble.com/shots/popular', follow: /\/shots\/\d+/, tasks: ['link'] },
  { name: 'youtube', url: 'https://www.youtube.com/watch?v=jNQXAC9IVRw', tasks: ['link'] },
  { name: 'vimeo', url: 'https://vimeo.com/76979871', tasks: ['link'] },
];

// SITES_ONLY=youtube,vimeo runs just those.
const ONLY = (process.env.SITES_ONLY ?? '').split(',').filter(Boolean);
const RUN = ONLY.length ? SITES.filter((s) => ONLY.includes(s.name)) : SITES;
// SITES_KINDS=image,fonts runs just those steps.
const KINDS = (process.env.SITES_KINDS ?? '').split(',').filter(Boolean);

const library = join(OUT, 'library');
const support = join(OUT, 'support');
const profile = join(OUT, 'profile');
const previews = join(OUT, 'previews');
for (const dir of [library, support, profile, previews]) mkdirSync(dir, { recursive: true });

// One space, as the user would make it in the app.
const spaceDir = join(library, 'spaces', 'real-sites');
mkdirSync(spaceDir, { recursive: true });
writeFileSync(join(spaceDir, 'space.json'), `${JSON.stringify({ name: SPACE, colour: 'indigo', created: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z') }, null, 2)}\n`);

// The shipped extension, plus tabs (to open the popup as a page) and each site's origin.
const extension = join(OUT, 'extension');
cpSync(DIST, extension, { recursive: true });
const manifest = JSON.parse(readFileSync(join(extension, 'manifest.json'), 'utf8'));
manifest.permissions = [...manifest.permissions, 'tabs'];
manifest.host_permissions = ['<all_urls>'];
writeFileSync(join(extension, 'manifest.json'), JSON.stringify(manifest, null, 2));

installHost({
  dir: join(profile, 'NativeMessagingHosts'),
  library,
  executable: HOST,
  env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support },
});

const chrome = spawn(
  CHROME,
  [
    `--user-data-dir=${profile}`,
    '--headless=new',
    `--remote-debugging-port=${PORT}`,
    '--enable-unsafe-extension-debugging',
    '--no-first-run',
    '--no-default-browser-check',
    '--window-size=1440,900',
    '--force-device-scale-factor=2',
    'about:blank',
  ],
  { stdio: 'ignore' },
);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const results = [];
let browser;

try {
  for (let i = 0; i < 60 && !browser; i++) {
    await sleep(250);
    browser = await chromium.connectOverCDP(`http://127.0.0.1:${PORT}`).catch(() => undefined);
  }
  if (!browser) throw new Error('Chrome did not start');
  const cdp = await browser.newBrowserCDPSession();
  const { id } = await cdp.send('Extensions.loadUnpacked', { path: extension });
  if (id !== EXTENSION_ID) throw new Error(`Unexpected extension id ${id}`);
  const context = browser.contexts()[0];
  const isOurs = (w) => w.url().startsWith(`chrome-extension://${EXTENSION_ID}/`);
  const worker = context.serviceWorkers().find(isOurs) ?? (await context.waitForEvent('serviceworker', { predicate: isOurs, timeout: 15000 }));
  await worker.evaluate(() => chrome.storage.local.set({ firstRunDone: true }));
  const version = await worker.evaluate(() => chrome.runtime.getManifest().version);
  console.log(`Chrome ${browser.version()}, extension ${version}, host ${HOST}`);

  const openPopup = async (page) => {
    const tabId = await worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
    if (!tabId) throw new Error('No tab for the page');
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 360, height: 640 });
    await popup.goto(`chrome-extension://${EXTENSION_ID}/popup/index.html?tab=${tabId}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    return popup;
  };

  const runFromPopup = async (page, action) => {
    const popup = await openPopup(page);
    const closed = popup.waitForEvent('close', { timeout: 15000 });
    await popup.locator(action === 'pick' ? '[data-testid="pick"]' : `[data-action="${action}"]`).click();
    await closed;
    await page.bringToFront();
  };

  // With one space there is no Save to: the pick saves at once.
  const saveTo = async (page) => {
    const option = page.getByTestId('cv-space-picker').getByRole('option').first();
    const card = page.getByTestId('cv-progress');
    for (let i = 0; i < 60; i++) {
      if (await card.isVisible().catch(() => false)) return;
      if (await option.isVisible().catch(() => false)) {
        await page.keyboard.type('Real');
        await page.keyboard.press('Enter');
        return;
      }
      await sleep(250);
    }
  };

  /** Waits up to 90 s for the save card to say saved or not saved, or for a notice. */
  const outcome = async (page) => {
    const card = page.getByTestId('cv-progress');
    const notice = page.getByTestId('cv-notice');
    for (let i = 0; i < 180; i++) {
      if (await notice.isVisible().catch(() => false)) return { ok: false, text: (await notice.innerText()).replace(/\s+/g, ' ').trim() };
      const state = await card.getAttribute('data-state', { timeout: 500 }).catch(() => null);
      if (state === 'saved' || state === 'error') {
        const text = (await card.innerText().catch(() => '')).replace(/\s+/g, ' ').trim();
        await sleep(1800);
        return { ok: state === 'saved', text };
      }
      await sleep(500);
    }
    return { ok: false, text: 'No answer in 90 s' };
  };

  /** Gives a step at most two minutes. */
  const capped = (promise, ms = 120000) =>
    Promise.race([promise, new Promise((resolve) => setTimeout(() => resolve({ ok: false, text: `Stopped after ${ms / 1000} s` }), ms))]);

  /** Finds a target for a kind, scrolls it into view and returns where to point and how many ↑ to press. */
  const target = (page, kind) =>
    page.evaluate((kind) => {
      const inView = (r) => r.width > 0 && r.height > 0 && r.top >= 0 && r.bottom <= innerHeight && r.left >= 0 && r.right <= innerWidth;
      const centre = (el) => {
        const r = el.getBoundingClientRect();
        return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
      };
      const hitInside = (el, p) => {
        const top = document.elementFromPoint(p.x, p.y);
        return top && (top === el || el.contains(top)) ? top : null;
      };
      const settle = (el) => el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' });
      if (kind === 'section') {
        window.scrollTo(0, 0);
        const heading = [...document.querySelectorAll('h1, h2')].find((h) => {
          const r = h.getBoundingClientRect();
          return r.width > 120 && r.height > 20 && inView(r);
        });
        if (!heading) return { error: 'No heading in the first screen' };
        let block = heading;
        while (block.parentElement && block.parentElement !== document.body) {
          const r = block.getBoundingClientRect();
          if (r.width >= Math.min(700, innerWidth * 0.5) && r.height >= 260) break;
          block = block.parentElement;
        }
        const p = centre(heading);
        const leaf = document.elementFromPoint(p.x, p.y);
        if (!leaf || !block.contains(leaf)) return { error: 'The heading is covered' };
        let ups = 0;
        for (let e = leaf; e && e !== block; e = e.parentElement) ups++;
        const r = block.getBoundingClientRect();
        return { ...p, ups, what: `${block.tagName.toLowerCase()} ${Math.round(r.width)} × ${Math.round(r.height)}` };
      }
      if (kind === 'image') {
        const imgs = [...document.querySelectorAll('img')]
          .filter((img) => {
            const r = img.getBoundingClientRect();
            return img.complete && img.naturalWidth > 0 && r.width >= 160 && r.height >= 100 && getComputedStyle(img).visibility !== 'hidden';
          })
          .sort((a, b) => b.getBoundingClientRect().width * b.getBoundingClientRect().height - a.getBoundingClientRect().width * a.getBoundingClientRect().height);
        for (const img of imgs.slice(0, 25)) {
          settle(img);
          const p = centre(img);
          // Under a transparent link is fine: the picker looks through it.
          if (document.elementsFromPoint(p.x, p.y).includes(img)) {
            const r = img.getBoundingClientRect();
            return { ...p, ups: 0, src: img.currentSrc, what: `img ${Math.round(r.width)} × ${Math.round(r.height)}, ${img.currentSrc.slice(0, 90)}` };
          }
        }
        return { error: 'No image the pointer can reach (all covered by links or overlays)' };
      }
      if (kind === 'icon') {
        const svgs = [...document.querySelectorAll('svg')].filter((svg) => {
          if (svg.parentElement?.closest('svg')) return false;
          const r = svg.getBoundingClientRect();
          return r.width >= 12 && r.width <= 96 && r.height >= 12 && r.height <= 96 && getComputedStyle(svg).visibility !== 'hidden';
        });
        for (const svg of svgs.slice(0, 40)) {
          settle(svg);
          const p = centre(svg);
          if (hitInside(svg, p)) {
            const r = svg.getBoundingClientRect();
            return { ...p, ups: 0, what: `svg ${Math.round(r.width)} × ${Math.round(r.height)}` };
          }
        }
        return { error: 'No SVG icon the pointer can reach' };
      }
      return { error: `Unknown kind ${kind}` };
    }, kind);

  /**
   * What a user's extension (activeTab only) would get for these pictures: the
   * file when it is on the page's origin or the server allows cross origin
   * reads, else the fallback.
   */
  const userGets = (page, urls) =>
    page.evaluate(async (urls) => {
      for (const url of urls) {
        if (!url) continue;
        if (new URL(url, location.href).origin === location.origin) return `the file (same origin): ${url.slice(0, 80)}`;
        try {
          const r = await fetch(url, { mode: 'cors', credentials: 'omit' });
          if (r.ok) return `the file (cross origin allowed): ${url.slice(0, 80)}`;
        } catch {
          // blocked by CORS: try the next one
        }
      }
      return urls.length ? 'the fallback: CORS blocks every picture' : 'the fallback: the page offers no picture';
    }, urls);

  /** The pictures a link save tries, as the extension picks them (YouTube thumbnail, og:image, twitter:image). */
  const linkPictures = (page) =>
    page.evaluate(() => {
      const out = [];
      const id = new URL(location.href).searchParams.get('v');
      if (/youtube\.com$/.test(location.hostname) && id) out.push(`https://i.ytimg.com/vi/${id}/maxresdefault.jpg`, `https://i.ytimg.com/vi/${id}/hqdefault.jpg`);
      for (const key of ['og:image', 'og:image:secure_url', 'twitter:image']) {
        for (const m of document.querySelectorAll(`meta[property="${key}"], meta[name="${key}"]`)) out.push(new URL(m.content, location.href).href);
      }
      return out;
    });

  const pick = async (page, kind) => {
    const t = await target(page, kind);
    if (t.error) return { ok: false, text: t.error };
    const user = kind === 'image' && t.src ? await userGets(page, [t.src]) : undefined;
    await runFromPopup(page, 'pick');
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
    if (kind === 'image') await page.keyboard.press('3');
    if (kind === 'icon') await page.keyboard.press('4');
    await page.mouse.move(t.x, t.y, { steps: 4 });
    await sleep(300);
    for (let i = 0; i < t.ups; i++) await page.keyboard.press('ArrowUp');
    await page.keyboard.press('Enter');
    await saveTo(page);
    return { ...(await outcome(page)), what: t.what, user };
  };

  const found = async (page, focus) => {
    await runFromPopup(page, focus);
    const panel = page.getByTestId('cv-found');
    await panel.waitFor({ timeout: 20000 });
    const save = page.getByTestId('cv-found-save');
    await save.waitFor();
    for (let i = 0; i < 40 && (await save.isDisabled()); i++) await sleep(250);
    const label = await save.innerText();
    await save.click();
    return { ...(await outcome(page)), what: label };
  };

  const step = (what) => process.env.SITES_DEBUG && console.log(`       ${new Date().toISOString().slice(11, 19)} ${what}`);

  const oneClick = async (page, action) => {
    step('pictures');
    const user = action === 'link' ? await capped(userGets(page, await linkPictures(page)), 20000) : undefined;
    step(`user gets ${typeof user === 'string' ? user.slice(0, 60) : JSON.stringify(user)}`);
    await runFromPopup(page, action);
    step('popup done');
    await saveTo(page);
    step('space chosen');
    const checked = action !== 'link' ? undefined : typeof user === 'string' ? user : 'unknown: the check did not finish';
    return { ...(await outcome(page)), user: checked };
  };

  /**
   * Declines optional cookies where a banner offers it, waiting a few seconds
   * for banners that appear late. Never accepts on the user's behalf.
   */
  const declineCookies = async (page) => {
    const button = page.getByRole('button', { name: /^(reject all|reject|decline|deny|only necessary|necessary only|use necessary cookies only)$/i }).first();
    for (let i = 0; i < 12; i++) {
      if (await button.isVisible().catch(() => false)) {
        await button.click({ timeout: 3000 }).catch(() => undefined);
        await sleep(1500);
        return;
      }
      await sleep(500);
    }
  };

  for (const site of RUN) {
    const page = await context.newPage();
    // Errors on the page, ours included, go into the report.
    const pageErrors = [];
    page.on('pageerror', (e) => pageErrors.push(e.message.slice(0, 200)));
    page.on('console', (m) => m.type() === 'error' && /creativevault|content\.js|TrustedHTML|Trusted Type|cv-/i.test(m.text()) && pageErrors.push(m.text().slice(0, 200)));
    try {
      await page.goto(site.url, { waitUntil: 'domcontentloaded', timeout: 45000 });
      await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
      await sleep(2500);
      await declineCookies(page);
      if (site.follow) {
        // Open the first link whose address matches, as a person would click it.
        const href = await page.evaluate((source) => [...document.querySelectorAll('a[href]')].map((a) => a.href).find((h) => new RegExp(source).test(h)) ?? null, site.follow.source);
        if (!href) throw new Error(`No link matching ${site.follow}`);
        await page.goto(href, { waitUntil: 'domcontentloaded', timeout: 45000 });
        await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
        await sleep(2500);
        await declineCookies(page);
      }
    } catch (e) {
      for (const kind of site.tasks) results.push({ site: site.name, kind, ok: false, text: `Page did not load: ${e.message.split('\n')[0]}` });
      await page.close();
      continue;
    }
    const title = await page.title();
    const savedCount = () => readdirSync(spaceDir).filter((f) => existsSync(join(spaceDir, f, 'save.json'))).length;
    for (const kind of site.tasks.filter((k) => !KINDS.length || KINDS.includes(k))) {
      const started = Date.now();
      const before = savedCount();
      let result;
      try {
        if (kind === 'section' || kind === 'image' || kind === 'icon') result = await capped(pick(page, kind));
        else if (kind === 'fonts' || kind === 'colours') result = await capped(found(page, kind));
        else result = await capped(oneClick(page, kind));
        // The card can leave before the runner sees it; the library is the truth.
        if (!result.ok && savedCount() > before) result = { ...result, ok: true, text: `Saved; the runner missed the card (${result.text})` };
        if (!result.ok) {
          // What was on screen, for the report.
          const shot = join(OUT, `fail-${site.name}-${kind}.png`);
          await page.screenshot({ path: shot }).catch(() => undefined);
          result.overlay = await page
            .evaluate(() => {
              const root = document.querySelector('[data-creativevault]')?.shadowRoot;
              if (!root) return 'no overlay on the page';
              const card = root.querySelector('[data-testid="cv-progress"], [data-testid="cv-notice"], [data-testid="cv-space-picker"]');
              return card ? `${card.getAttribute('data-testid')} ${card.getAttribute('data-state') ?? ''}: ${card.textContent?.replace(/\s+/g, ' ').slice(0, 160)}` : `overlay with ${root.querySelectorAll('*').length} elements`;
            })
            .catch((e) => `could not read: ${e.message.slice(0, 80)}`);
          result.failShot = shot;
          console.log(`       overlay: ${result.overlay}`);
          // Leave nothing open for the next step.
          await page.keyboard.press('Escape').catch(() => undefined);
          await page.keyboard.press('Escape').catch(() => undefined);
          await sleep(800);
        }
      } catch (e) {
        result = { ok: false, text: e.message.split('\n')[0] };
        result.failShot = join(OUT, `fail-${site.name}-${kind}.png`);
        await page.screenshot({ path: result.failShot }).catch(() => undefined);
        await page.keyboard.press('Escape').catch(() => undefined);
        await sleep(500);
      }
      results.push({ site: site.name, url: page.url(), title, kind, ms: Date.now() - started, ...result, ...(pageErrors.length ? { pageErrors: pageErrors.splice(0) } : {}) });
      if (!result.ok && results.at(-1).pageErrors) console.log(`       page errors: ${results.at(-1).pageErrors.join(' | ')}`);
      console.log(`${result.ok ? 'ok  ' : 'FAIL'} ${site.name.padEnd(13)} ${kind.padEnd(8)} ${result.what ?? ''} ${result.ok ? '' : result.text}${result.user ? `\n       a user gets ${result.user}` : ''}`);
    }
    await page.close();
  }

  // What landed in the library: schema, files, and a look at every preview.
  const ajv = new Ajv2020({ allErrors: true, strict: false });
  addFormats(ajv);
  const validate = ajv.compile(SCHEMA);
  const checker = await context.newPage();
  const saves = [];
  let n = 0;
  for (const folder of readdirSync(spaceDir).sort()) {
    const dir = join(spaceDir, folder);
    if (!existsSync(join(dir, 'save.json'))) continue;
    const save = JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8'));
    const valid = validate(save);
    const fontFiles = existsSync(join(dir, 'fonts')) ? readdirSync(join(dir, 'fonts')) : [];
    const imageFile = readdirSync(dir).find((f) => f.startsWith('image.')) ?? null;
    const entry = {
      folder,
      kind: save.kind,
      title: save.title,
      domain: save.source.domain,
      valid,
      errors: valid ? [] : validate.errors,
      files: readdirSync(dir),
      // The original image and the font files, with their sizes.
      image: imageFile ? { file: imageFile, bytes: readFileSync(join(dir, imageFile)).length, listed: save.files?.image === imageFile } : null,
      fonts: fontFiles.map((f) => ({ file: f, bytes: readFileSync(join(dir, 'fonts', f)).length })),
      fontsListed: (save.files?.fonts ?? []).length === fontFiles.length,
    };
    const previewPath = join(dir, 'preview.webp');
    if (existsSync(previewPath)) {
      const data = readFileSync(previewPath).toString('base64');
      const look = await checker.evaluate(async (data) => {
        const img = new Image();
        img.src = `data:image/webp;base64,${data}`;
        await img.decode();
        const canvas = document.createElement('canvas');
        canvas.width = img.width;
        canvas.height = img.height;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(img, 0, 0);
        const px = ctx.getImageData(0, 0, img.width, img.height).data;
        let sum = 0;
        let sq = 0;
        let count = 0;
        for (let i = 0; i < px.length; i += 4 * 97) {
          const l = 0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2];
          sum += l;
          sq += l * l;
          count++;
        }
        const mean = sum / count;
        // A small copy for a person to look at.
        const scale = Math.min(1, 900 / Math.max(img.width, img.height));
        const small = document.createElement('canvas');
        small.width = Math.round(img.width * scale);
        small.height = Math.round(img.height * scale);
        small.getContext('2d').drawImage(img, 0, 0, small.width, small.height);
        return { width: img.width, height: img.height, stddev: Math.sqrt(Math.max(0, sq / count - mean * mean)), png: small.toDataURL('image/png').split(',')[1] };
      }, data);
      const file = join(previews, `${String(++n).padStart(2, '0')}-${save.source.domain.replace(/[^a-z0-9.]/gi, '')}-${save.kind}.png`);
      writeFileSync(file, Buffer.from(look.png, 'base64'));
      Object.assign(entry, { preview: { width: look.width, height: look.height, blank: look.stddev < 2, stddev: Math.round(look.stddev * 10) / 10, look: file } });
      // Tight and centred: a part's preview has the shape of its box (plus an even shadow margin).
      if (save.box?.width && save.box?.height && ['section', 'motion', 'image'].includes(save.kind)) {
        entry.preview.shape = Math.round((look.width / look.height / (save.box.width / save.box.height)) * 100) / 100;
      }
    }
    const faviconPath = save.source.favicon ? join(dir, save.source.favicon) : null;
    if (faviconPath && existsSync(faviconPath)) {
      const data = readFileSync(faviconPath).toString('base64');
      const icon = await checker.evaluate(async (data) => {
        const img = new Image();
        img.src = `data:image/png;base64,${data}`;
        await img.decode();
        const canvas = document.createElement('canvas');
        canvas.width = img.width;
        canvas.height = img.height;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(img, 0, 0);
        const px = ctx.getImageData(0, 0, img.width, img.height).data;
        let painted = 0;
        for (let i = 3; i < px.length; i += 4) if (px[i] > 0) painted++;
        return { width: img.width, height: img.height, painted: Math.round((painted / (px.length / 4)) * 100) };
      }, data);
      const file = join(previews, `${String(n).padStart(2, '0')}-favicon-${save.source.domain.replace(/[^a-z0-9.]/gi, '')}.png`);
      writeFileSync(file, readFileSync(faviconPath));
      entry.favicon = { ...icon, file: save.source.favicon, look: file };
    } else entry.favicon = null;
    saves.push(entry);
  }
  await checker.close();

  const kinds = [...new Set(saves.map((s) => s.kind))].sort();
  const report = { chrome: browser.version(), host: HOST, library, results, saves, kinds };
  writeFileSync(join(OUT, 'report.json'), `${JSON.stringify(report, null, 2)}\n`);
  console.log(`\n${results.filter((r) => r.ok).length} of ${results.length} saves worked. Kinds in the library: ${kinds.join(', ')}.`);
  for (const s of saves) {
    const p = s.preview ? `${s.preview.width} × ${s.preview.height}${s.preview.blank ? ' BLANK' : ''}${s.preview.shape ? ` shape ${s.preview.shape}` : ''}` : 'no preview';
    const f = s.favicon ? `favicon ${s.favicon.width} × ${s.favicon.height}, ${s.favicon.painted}% painted` : 'NO FAVICON';
    console.log(`${s.valid ? 'valid  ' : 'INVALID'} ${s.kind.padEnd(8)} ${s.domain.padEnd(18)} ${p.padEnd(30)} ${f.padEnd(34)} ${s.title.slice(0, 40)}`);
  }
  for (const s of saves.filter((x) => x.image || x.fonts.length)) {
    if (s.image) console.log(`  image  ${s.domain.padEnd(18)} ${s.image.file} ${Math.round(s.image.bytes / 1000)} KB${s.image.listed ? '' : ' NOT LISTED in save.json'}`);
    if (s.fonts.length) console.log(`  fonts  ${s.domain.padEnd(18)} ${s.fonts.map((f) => `${f.file} ${Math.round(f.bytes / 1000)} KB`).join(', ')}${s.fontsListed ? '' : ' NOT LISTED in save.json'}`);
  }
} finally {
  await browser?.close().catch(() => undefined);
  chrome.kill();
  // The Chrome profile is large and only this run used it; the library and previews stay.
  await sleep(1000);
  rmSync(profile, { recursive: true, force: true });
}
