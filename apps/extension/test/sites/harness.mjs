// Real Google Chrome with the test build of the extension and a real host,
// for the runs on real websites (accuracy.mjs, host-errors.mjs): the library
// gets one space, and the helpers below drive the popup, Save to and the save
// card. Chrome itself starts through launch.mjs, on a fresh temporary profile
// that holds the host manifest; the host runs with CREATIVEVAULT_LIBRARY and
// CREATIVEVAULT_SUPPORT_DIR in the run's own folder. Nothing here touches the
// user's own Chrome profile, NativeMessagingHosts folder, library or licence.

import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { launchChrome, sleep, CHROME, EXTENSION_ID, BUILDS } from './launch.mjs';

/** The test build (npm run build:test): open shadow root and the popup's ?tab= hook. */
export const DIST = BUILDS.test;
export { CHROME, EXTENSION_ID, sleep };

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
  for (const dir of [library, support]) mkdirSync(dir, { recursive: true });

  const spaceDir = join(library, 'spaces', space.folder);
  mkdirSync(spaceDir, { recursive: true });
  writeFileSync(
    join(spaceDir, 'space.json'),
    `${JSON.stringify({ name: space.name, colour: space.colour ?? 'indigo', created: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z') }, null, 2)}\n`,
  );

  const { browser, context, worker, version, id, close } = await launchChrome({ library, support, host, port, size, hostSetup, otherCopy });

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

  return { browser, context, worker, version, id, library, spaceDir, tabIdOf, openPopup, runFromPopup, saveTo, outcome, declineCookies, setZoom, close };
}
