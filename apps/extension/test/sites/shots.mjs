// Screenshots of every state of the extension's UI on real pages, for design
// review: picking, Save to, the saved toast, Found on this page, an error and
// the popup. Not part of npm test: it needs the network, Google Chrome and a
// built host.
//
//   CV_REAL_HOST=<creativevault-host> SHOTS_OUT=<folder> SHOTS_LABEL=before npm run test:shots
//
// Same setup as run.mjs: real Chrome on a fresh temporary profile, the
// extension loaded over CDP, the host on a temporary library and support folder.

import { chromium } from '@playwright/test';
import { spawn } from 'node:child_process';
import { chmodSync, cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { installHost, EXTENSION_ID } from '../mock-host/install.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
// The test build (npm run build:test): it keeps the popup's ?tab= hook and an open shadow root.
const DIST = join(HERE, '../../dist-test');
const CHROME = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.SHOTS_OUT;
const LABEL = process.env.SHOTS_LABEL || 'shots';
const PORT = Number(process.env.CDP_PORT || 9343);

if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built creativevault-host and SHOTS_OUT to a folder.');
  process.exit(2);
}

/** A light page, a dark page and a busy one. */
const SITES = [
  { name: 'light-stripe', url: 'https://stripe.com/' },
  { name: 'dark-linear', url: 'https://linear.app/' },
  { name: 'busy-dribbble', url: 'https://dribbble.com/shots/popular' },
];

const run = join(OUT, `run-${LABEL}`);
const shots = join(OUT, LABEL);
const library = join(run, 'library');
const support = join(run, 'support');
const profile = join(run, 'profile');
for (const dir of [shots, library, support, profile]) mkdirSync(dir, { recursive: true });
const spaceDir = join(library, 'spaces', 'moodboard');
mkdirSync(spaceDir, { recursive: true });
writeFileSync(join(spaceDir, 'space.json'), `${JSON.stringify({ name: 'Moodboard', colour: 'pink', created: '2026-11-14T00:00:00Z' })}\n`);

const extension = join(run, 'extension');
cpSync(DIST, extension, { recursive: true });
const manifest = JSON.parse(readFileSync(join(extension, 'manifest.json'), 'utf8'));
// activeTab cannot be granted from a script; <all_urls> stands in for it (see run.mjs).
manifest.permissions = [...manifest.permissions, 'tabs'];
manifest.host_permissions = ['<all_urls>'];
writeFileSync(join(extension, 'manifest.json'), JSON.stringify(manifest, null, 2));
installHost({ dir: join(profile, 'NativeMessagingHosts'), library, executable: HOST, env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support } });

const chrome = spawn(
  CHROME,
  [`--user-data-dir=${profile}`, '--headless=new', `--remote-debugging-port=${PORT}`, '--enable-unsafe-extension-debugging', '--no-first-run', '--no-default-browser-check', '--window-size=1440,900', '--force-device-scale-factor=2', 'about:blank'],
  { stdio: 'ignore' },
);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let browser;

try {
  for (let i = 0; i < 60 && !browser; i++) {
    await sleep(250);
    browser = await chromium.connectOverCDP(`http://127.0.0.1:${PORT}`).catch(() => undefined);
  }
  const cdp = await browser.newBrowserCDPSession();
  await cdp.send('Extensions.loadUnpacked', { path: extension });
  const context = browser.contexts()[0];
  const isOurs = (w) => w.url().startsWith(`chrome-extension://${EXTENSION_ID}/`);
  const worker = context.serviceWorkers().find(isOurs) ?? (await context.waitForEvent('serviceworker', { predicate: isOurs, timeout: 15000 }));
  await worker.evaluate(() => chrome.storage.local.set({ firstRunDone: true }));

  const popupFor = async (page) => {
    const tabId = await worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 380, height: 600 });
    await popup.goto(`chrome-extension://${EXTENSION_ID}/popup/index.html?tab=${tabId}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    return popup;
  };
  const fromPopup = async (page, selector) => {
    const popup = await popupFor(page);
    const closed = popup.waitForEvent('close', { timeout: 15000 });
    await popup.locator(selector).click();
    await closed;
    await page.bringToFront();
  };
  const shot = async (page, site, state) => {
    await page.screenshot({ path: join(shots, `${site}-${state}.png`), scale: 'css' });
    console.log(`  ${site}-${state}.png`);
  };
  const declineCookies = async (page) => {
    const button = page.getByRole('button', { name: /^(reject all|reject|decline|deny|only necessary|necessary only)$/i }).first();
    for (let i = 0; i < 10; i++) {
      if (await button.isVisible().catch(() => false)) return void (await button.click({ timeout: 3000 }).catch(() => undefined));
      await sleep(400);
    }
  };
  /** A heading near the top, to point at. */
  const headingPoint = (page) =>
    page.evaluate(() => {
      window.scrollTo(0, 0);
      const h = [...document.querySelectorAll('h1, h2')].find((e) => {
        const r = e.getBoundingClientRect();
        return r.width > 120 && r.top > 40 && r.bottom < innerHeight - 160;
      });
      if (!h) return null;
      const r = h.getBoundingClientRect();
      return { x: r.left + Math.min(r.width / 2, 200), y: r.top + r.height / 2 };
    });

  for (const site of SITES) {
    console.log(site.name);
    const page = await context.newPage();
    await page.goto(site.url, { waitUntil: 'domcontentloaded', timeout: 45000 });
    await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
    await sleep(2000);
    await declineCookies(page);
    await sleep(800);

    const popup = await popupFor(page);
    await popup.screenshot({ path: join(shots, `${site.name}-popup.png`), scale: 'css' });
    console.log(`  ${site.name}-popup.png`);
    await popup.close();

    // Picking: outline, label, hint and the capture bar.
    const p = await headingPoint(page);
    await fromPopup(page, '[data-testid="pick"]');
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
    if (p) await page.mouse.move(p.x, p.y, { steps: 3 });
    await page.keyboard.press('ArrowUp');
    await sleep(700);
    await shot(page, site.name, '1-picking');

    // Save to.
    await page.keyboard.press('Enter');
    await page.getByTestId('cv-space-picker').getByRole('option').first().waitFor({ timeout: 15000 });
    await sleep(500);
    await shot(page, site.name, '2-save-to');

    // Saved: the moment after the save lands.
    await page.keyboard.press('Enter');
    const state = await page
      .waitForFunction(
        () => document.querySelector('[data-creativevault]')?.shadowRoot?.querySelector('[data-testid="cv-progress"][data-state="saved"], [data-testid="cv-progress"][data-state="error"]')?.getAttribute('data-state'),
        undefined,
        { timeout: 90000 },
      )
      .then((h) => h.jsonValue())
      .catch(() => 'no answer in 90 s');
    await sleep(350);
    await shot(page, site.name, `3-${state === 'saved' ? 'saved' : 'save-failed'}`);
    if (state !== 'saved') console.log(`  the save ended as: ${state}`);
    await sleep(3500);

    // Found on this page.
    await fromPopup(page, '[data-action="colours"]');
    await page.getByTestId('cv-found').waitFor({ timeout: 20000 });
    await sleep(900);
    await shot(page, site.name, '4-found');
    await page.keyboard.press('Escape');
    await sleep(600);

    // An error: the space folder cannot be written.
    chmodSync(spaceDir, 0o555);
    await fromPopup(page, '[data-action="link"]');
    await page.getByTestId('cv-space-picker').getByRole('option').first().waitFor({ timeout: 15000 });
    await page.keyboard.press('Enter');
    await page.waitForFunction(
      () => document.querySelector('[data-creativevault]')?.shadowRoot?.querySelector('[data-testid="cv-progress"][data-state="error"]'),
      undefined,
      { timeout: 60000 },
    );
    await sleep(400);
    await shot(page, site.name, '5-error');
    chmodSync(spaceDir, 0o755);
    await page.keyboard.press('Escape');
    await page.close();
  }
} finally {
  chmodSync(spaceDir, 0o755);
  await browser?.close().catch(() => undefined);
  chrome.kill();
  await sleep(1000);
  rmSync(profile, { recursive: true, force: true });
}
