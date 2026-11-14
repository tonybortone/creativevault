// Real Google Chrome with the test build of the extension and a real host,
// on a fresh temporary profile, for the runs on real websites. Nothing here
// touches the user's own Chrome profile, NativeMessagingHosts folder,
// library or licence: the host manifest goes into the temporary profile and
// the host runs with CREATIVEVAULT_LIBRARY and CREATIVEVAULT_SUPPORT_DIR in
// the run's own folder.
//
// Chrome 137 and later no longer load an unpacked extension from the command
// line, so Chrome starts with --enable-unsafe-extension-debugging and the
// extension is loaded over CDP (Extensions.loadUnpacked). activeTab cannot be
// granted from a script, so the copy gets <all_urls> (for captureVisibleTab)
// and tabs (to open the popup as a page for a given tab).

import { chromium } from '@playwright/test';
import { spawn } from 'node:child_process';
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { installHost, EXTENSION_ID } from '../mock-host/install.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
/** The test build (npm run build:test): open shadow root and the popup's ?tab= hook. */
export const DIST = join(HERE, '../../dist-test');
export const CHROME = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
export { EXTENSION_ID };

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/**
 * Starts Chrome and loads the extension. The library gets one space, as the
 * user would make it in the app.
 *   hostSetup(dir, { library, support }): writes the host manifest itself,
 *     for the runs that check what happens when the app is not reachable.
 *   otherCopy: loads a copy without the manifest key, so it gets another id,
 *     like an old copy loaded from another folder.
 * @param {{ out: string, host?: string, port?: number, space: { name: string, folder: string, colour?: string }, size?: [number, number], hostSetup?: (dir: string, paths: { library: string, support: string }) => void, otherCopy?: boolean }} options
 */
export async function startChrome({ out, host, port = 9341, space, size = [1440, 900], hostSetup, otherCopy = false }) {
  const library = join(out, 'library');
  const support = join(out, 'support');
  const profile = join(out, 'profile');
  for (const dir of [library, support, profile]) mkdirSync(dir, { recursive: true });

  const spaceDir = join(library, 'spaces', space.folder);
  mkdirSync(spaceDir, { recursive: true });
  writeFileSync(
    join(spaceDir, 'space.json'),
    `${JSON.stringify({ name: space.name, colour: space.colour ?? 'indigo', created: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z') }, null, 2)}\n`,
  );

  const extension = join(out, 'extension');
  cpSync(DIST, extension, { recursive: true });
  const manifest = JSON.parse(readFileSync(join(extension, 'manifest.json'), 'utf8'));
  manifest.permissions = [...manifest.permissions, 'tabs'];
  manifest.host_permissions = ['<all_urls>'];
  if (otherCopy) delete manifest.key;
  writeFileSync(join(extension, 'manifest.json'), JSON.stringify(manifest, null, 2));

  const hostsDir = join(profile, 'NativeMessagingHosts');
  if (hostSetup) hostSetup(hostsDir, { library, support });
  else
    installHost({
      dir: hostsDir,
      library,
      executable: host,
      env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support },
    });

  const chrome = spawn(
    CHROME,
    [
      `--user-data-dir=${profile}`,
      '--headless=new',
      `--remote-debugging-port=${port}`,
      '--enable-unsafe-extension-debugging',
      '--no-first-run',
      '--no-default-browser-check',
      `--window-size=${size[0]},${size[1]}`,
      '--force-device-scale-factor=2',
      'about:blank',
    ],
    { stdio: 'ignore' },
  );

  let browser;
  for (let i = 0; i < 60 && !browser; i++) {
    await sleep(250);
    browser = await chromium.connectOverCDP(`http://127.0.0.1:${port}`).catch(() => undefined);
  }
  if (!browser) {
    chrome.kill();
    throw new Error('Chrome did not start');
  }
  const cdp = await browser.newBrowserCDPSession();
  const { id } = await cdp.send('Extensions.loadUnpacked', { path: extension });
  if (!otherCopy && id !== EXTENSION_ID) throw new Error(`Unexpected extension id ${id}`);
  if (otherCopy && id === EXTENSION_ID) throw new Error('The copy without a key still got the usual id');
  const context = browser.contexts()[0];
  const isOurs = (w) => w.url().startsWith(`chrome-extension://${id}/`);
  const worker = context.serviceWorkers().find(isOurs) ?? (await context.waitForEvent('serviceworker', { predicate: isOurs, timeout: 15000 }));
  await worker.evaluate(() => chrome.storage.local.set({ firstRunDone: true }));
  const version = await worker.evaluate(() => chrome.runtime.getManifest().version);

  /** The tab id Chrome gave this page. */
  const tabIdOf = async (page) => {
    const tabId = await worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
    if (!tabId) throw new Error('No tab for the page');
    return tabId;
  };

  const openPopup = async (page) => {
    const tabId = await tabIdOf(page);
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 360, height: 640 });
    await popup.goto(`chrome-extension://${id}/popup/index.html?tab=${tabId}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    return popup;
  };

  /** Pick, or one of the popup's actions, as a click in the popup. */
  const runFromPopup = async (page, action) => {
    const popup = await openPopup(page);
    const closed = popup.waitForEvent('close', { timeout: 15000 });
    await popup.locator(action === 'pick' ? '[data-testid="pick"]' : `[data-action="${action}"]`).click();
    await closed;
    await page.bringToFront();
  };

  /** Chooses the space in Save to by typing its name. With one space there is no Save to: the pick saves at once. */
  const saveTo = async (page) => {
    const option = page.getByTestId('cv-space-picker').getByRole('option').first();
    const card = page.getByTestId('cv-progress');
    for (let i = 0; i < 60; i++) {
      if (await card.isVisible().catch(() => false)) return;
      if (await option.isVisible().catch(() => false)) {
        await page.keyboard.type(space.name.slice(0, 4));
        await page.keyboard.press('Enter');
        return;
      }
      await sleep(250);
    }
    throw new Error('Neither Save to nor the save card appeared');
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
        return { ok: state === 'saved', text };
      }
      await sleep(500);
    }
    return { ok: false, text: 'No answer in 90 s' };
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

  /** Browser zoom, as ⌘ + sets it (1 is 100 %). */
  const setZoom = async (page, factor) => {
    const tabId = await tabIdOf(page);
    await worker.evaluate(({ tabId, factor }) => chrome.tabs.setZoom(tabId, factor), { tabId, factor });
    await sleep(800);
  };

  const close = async () => {
    await browser.close().catch(() => undefined);
    chrome.kill();
    // The profile is large and only this run used it; the library stays.
    await sleep(1000);
    rmSync(profile, { recursive: true, force: true });
  };

  return { browser, context, worker, version, id, library, spaceDir, tabIdOf, openPopup, runFromPopup, saveTo, outcome, declineCookies, setZoom, close };
}
