// Screenshots of every state of the extension's UI on real pages, for design
// review: picking, Save to, the saved toast, Found on this page, an error and
// the popup, in light and dark. Not part of npm test: it needs the network,
// Google Chrome and a built host. Screenshots are JPEG; the run's temporary
// library, support folder and profile are deleted at the end.
//
//   CV_REAL_HOST=<creativevault-host> SHOTS_OUT=<folder> SHOTS_LABEL=before npm run test:shots
//
// Same setup as run.mjs, through launch.mjs: real Chrome on a fresh temporary
// profile with the test build loaded over CDP, and the host on a library and
// support folder in a new temporary folder. Only SHOTS_OUT/<label> stays.

import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { launchChrome, sleep, EXTENSION_ID } from './launch.mjs';

const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.SHOTS_OUT;
const LABEL = process.env.SHOTS_LABEL || 'shots';

if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built creativevault-host and SHOTS_OUT to a folder.');
  process.exit(2);
}

/** One real site in light and in dark (prefers-color-scheme, which our UI follows too). SHOTS_SITES=url overrides it. */
const URL_ = process.env.SHOTS_SITES || 'https://stripe.com/';
const SITES = [
  { name: 'light', url: URL_, scheme: 'light' },
  { name: 'dark', url: URL_, scheme: 'dark' },
];

const run = mkdtempSync(join(tmpdir(), 'cv-shots-'));
const shots = join(OUT, LABEL);
const library = join(run, 'library');
const support = join(run, 'support');
for (const dir of [shots, library, support]) mkdirSync(dir, { recursive: true });
// Two spaces, so Save to shows; with one, a pick saves at once.
const spaceDir = join(library, 'spaces', 'moodboard');
for (const [folder, name, colour] of [['moodboard', 'Moodboard', 'pink'], ['inspiration', 'Inspiration', 'blue']]) {
  mkdirSync(join(library, 'spaces', folder), { recursive: true });
  writeFileSync(join(library, 'spaces', folder, 'space.json'), `${JSON.stringify({ name, colour, created: '2026-11-14T00:00:00Z' })}\n`);
}

let chrome;

try {
  // The test build: tabs opens the popup as a page for a tab, <all_urls> stands in for activeTab (see run.mjs).
  chrome = await launchChrome({ library, support, host: HOST });
  const { context, worker } = chrome;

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
    await page.screenshot({ path: join(shots, `${site}-${state}.jpg`), scale: 'css', type: 'jpeg', quality: 82 });
    console.log(`  ${site}-${state}.jpg`);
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
    await page.emulateMedia({ colorScheme: site.scheme });
    await page.goto(site.url, { waitUntil: 'domcontentloaded', timeout: 45000 });
    await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
    await sleep(2000);
    await declineCookies(page);
    await sleep(800);

    const popup = await popupFor(page);
    await popup.emulateMedia({ colorScheme: site.scheme });
    await sleep(300);
    await popup.screenshot({ path: join(shots, `${site.name}-0-popup.jpg`), scale: 'css', type: 'jpeg', quality: 82 });
    console.log(`  ${site.name}-0-popup.jpg`);
    await popup.close();

    // Picking: outline, label, hint and the capture bar.
    const p = await headingPoint(page);
    await fromPopup(page, '[data-testid="pick"]');
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
    if (p) await page.mouse.move(p.x, p.y, { steps: 3 });
    await page.keyboard.press('ArrowUp');
    await sleep(700);
    await shot(page, site.name, '1-picking');

    // Save to, at the bar, and the New space row for a name no space has.
    await page.keyboard.press('Enter');
    await page.getByTestId('cv-space-picker').getByRole('option').first().waitFor({ timeout: 15000 });
    await sleep(500);
    await shot(page, site.name, '2-save-to');
    await page.keyboard.type('Type');
    await sleep(300);
    await shot(page, site.name, '2b-new-space');
    for (let i = 0; i < 4; i++) await page.keyboard.press('Backspace');
    await page.keyboard.type('Mood');

    // Saved: the picture lands in the receipt.
    await page.keyboard.press('Enter');
    const state = await page
      .waitForFunction(
        () => document.querySelector('[data-creativevault]')?.shadowRoot?.querySelector('[data-testid="cv-progress"][data-state="saved"], [data-testid="cv-progress"][data-state="error"]')?.getAttribute('data-state'),
        undefined,
        { timeout: 90000 },
      )
      .then((h) => h.jsonValue())
      .catch(() => 'no answer in 90 s');
    await sleep(150);
    await shot(page, site.name, `3-${state === 'saved' ? 'landing' : 'save-failed'}`);
    await sleep(700);
    if (state === 'saved') await shot(page, site.name, '3b-receipt');
    if (state !== 'saved') console.log(`  the save ended as: ${state}`);
    // Picking carries on after a save; Done ends it.
    await page.keyboard.press('Escape');
    await sleep(800);

    // Found on this page.
    await fromPopup(page, '[data-testid="pick"]');
    await page.getByTestId('cv-bar').locator('[data-item="found"]').click();
    await page.getByTestId('cv-found').waitFor({ timeout: 20000 });
    await sleep(900);
    await shot(page, site.name, '4-found');
    await page.keyboard.press('Escape');
    await sleep(600);

    // An error: the space folder cannot be written.
    chmodSync(spaceDir, 0o555);
    await fromPopup(page, '[data-testid="pick"]');
    await page.getByTestId('cv-bar').locator('[data-item="link"]').click();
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

  // Right after installing, on Chrome's extensions page.
  const ext = await context.newPage();
  await ext.goto('chrome://extensions');
  const ready = await popupFor(ext);
  await ready.emulateMedia({ colorScheme: 'light' });
  await ready.screenshot({ path: join(shots, 'light-6-ready-on-extensions-page.jpg'), scale: 'css', type: 'jpeg', quality: 82 });
  await ready.emulateMedia({ colorScheme: 'dark' });
  await ready.screenshot({ path: join(shots, 'dark-6-ready-on-extensions-page.jpg'), scale: 'css', type: 'jpeg', quality: 82 });
  console.log('  6-ready-on-extensions-page.jpg');
} finally {
  chmodSync(spaceDir, 0o755);
  // Only the screenshots stay: the temporary profile, library and support folder go.
  await chrome?.close();
  rmSync(run, { recursive: true, force: true });
}
