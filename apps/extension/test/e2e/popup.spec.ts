// The mini popup (extension-popup-area-recording 1): one status line, Start
// capturing or one line with at most one action, and the library link.

import { existsSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { test, expect, readLibrary, realHost } from './fixtures';
import { lowContrast } from './contrast';
import { CONSENT_VERSION } from '../../src/shared/storage';
import { PRIVACY_URL } from '../../src/popup/view';

test.describe('popup', () => {
  test('fits Chrome\'s popup without scrolling', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    const size = await popup.evaluate(() => ({ h: document.documentElement.scrollHeight, w: document.documentElement.scrollWidth, body: document.body.getBoundingClientRect().width }));
    expect(size.h).toBeLessThanOrEqual(600);
    expect(size.w).toBeLessThanOrEqual(320);
    expect(size.body).toBe(320);
  });

  test('is ready when the app answers: Start capturing with the shortcut, and nothing else to read', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('site')).toHaveText('127.0.0.1');
    await expect(popup.getByTestId('status')).toHaveText('Ready to capture');
    // Saving has no limit: no count, no trial, no price.
    await expect(popup.locator('body')).not.toContainText(/free saves?|unlock|licen[cs]e|\bbuy\b|purchase|€/i);
    await expect(popup.getByTestId('pick')).toBeFocused();
    await expect(popup.getByTestId('pick')).toContainText('Start capturing');
    await expect(popup.getByRole('button', { name: 'How it works' })).toBeVisible();
    await expect(popup.getByRole('button', { name: 'CreativeVault settings' })).toBeVisible();
    await expect(popup.getByRole('button', { name: 'Open library' })).toBeVisible();
    // The kinds of capture live in the bar now.
    await expect(popup.getByText('More ways to save')).toHaveCount(0);
    await expect(popup.locator('[data-action]')).toHaveCount(0);
    await expect(popup.getByTestId('host-warning')).toHaveCount(0);
    // Every action is reachable with the keyboard.
    await popup.keyboard.press('Tab');
    await expect(popup.locator(':focus')).toHaveCount(1);
  });

  test('says how to save when the app is not shown as answering', async ({ page, server, openPopup, failSaves }) => {
    test.skip(realHost, 'Only the mock can be told to go away without replying.');
    failSaves('disconnected');
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('App not answering');
    await expect(popup.getByTestId('host-warning')).toContainText('CreativeVault didn’t answer');
    // The app is there, so the one action opens it, in place of Start capturing.
    await expect(popup.getByTestId('host-warning').getByRole('button', { name: 'Open CreativeVault' })).toBeVisible();
    await expect(popup.getByTestId('pick')).toHaveCount(0);
  });

  test('shows a calm Can’t capture state on pages Chrome keeps to itself', async ({ context, openPopup }) => {
    const blank = await context.newPage();
    await blank.goto('about:blank');
    const popup = await openPopup(blank);
    await expect(popup.getByTestId('status')).toHaveText('Can’t capture here');
    await expect(popup.getByTestId('site')).toHaveText('No website in this tab');
    const note = popup.getByTestId('cannot-capture');
    await expect(note).toContainText('This tab shows no website');
    // Nothing went wrong: a status, not an alert.
    await expect(note).toHaveAttribute('role', 'status');
    await expect(popup.getByTestId('pick')).toHaveCount(0);
    await expect(popup.getByRole('button', { name: 'How it works' })).toHaveCount(0);
    await expect(popup.getByRole('button', { name: 'Open library' })).toBeVisible();
  });
});

test('says hello to the app as soon as it is installed, before any click', async ({ context, library }) => {
  test.skip(realHost, 'The fixtures check the Swift host wrote extension.json after every test.');
  expect(context.pages().length).toBeGreaterThan(0);
  // No popup opened and nothing picked: the install alone pinged the app.
  const status = join(library, '.mock', 'extension.json');
  await expect.poll(() => existsSync(status)).toBe(true);
  expect(JSON.parse(readFileSync(status, 'utf8')).lastSeen).toMatch(/^\d{4}-/);
});

test.describe('popup without the app', () => {
  test.use({ withHost: false });

  test('says the app is not found, with nothing to click that could not work', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('App not found');
    // No link that could not open anything.
    await expect(popup.getByRole('button', { name: /Open library|Open CreativeVault/ })).toHaveCount(0);
    // Not installed and installed but never opened look the same to Chrome: opening the app comes first.
    await expect(popup.getByTestId('host-warning')).toContainText('Open the CreativeVault app once');
    await expect(popup.getByTestId('pick')).toHaveCount(0);
  });

  test('explains the missing app as picking starts, before anything is picked', async ({ page, server, shortcut }) => {
    await page.goto(`${server.origin}/landing.html`);
    // The popup shows the problem instead of Start capturing; the shortcut still starts picking.
    await shortcut(page);
    await expect(page.getByTestId('cv-notice')).toContainText('Open the CreativeVault app once');
    // Picking stopped: no outline, and the page takes clicks again.
    await expect(page.getByTestId('cv-bar')).toHaveCount(0);
  });
});

test.describe('first run', () => {
  test.use({ firstRunDone: false });

  test.describe('right after installing', () => {
    test.use({ consent: false });

    test('asks for consent, then Agree starts picking at once, with one line that says what to do', async ({ page, server, openPopup, worker }) => {
      await page.goto(`${server.origin}/landing.html`);
      const popup = await openPopup(page);
      await expect(popup.getByTestId('consent')).toBeVisible();
      await popup.getByTestId('consent-agree').click();
      if (!popup.isClosed()) await popup.waitForEvent('close');
      await page.bringToFront();
      await expect(page.getByTestId('cv-bar')).toBeVisible();
      await expect(page.getByText('Hover anything, click to save it')).toBeVisible();
      await expect(page.getByTestId('cv-how')).toHaveCount(0);
      expect(await worker.evaluate(() => chrome.storage.local.get(['firstRunDone', 'consent']))).toEqual({ firstRunDone: true, consent: CONSENT_VERSION });
    });
  });

  test('says CreativeVault is ready on Chrome’s extensions page', async ({ context, openPopup }) => {
    const ext = await context.newPage();
    await ext.goto('chrome://extensions');
    const popup = await openPopup(ext);
    await expect(popup.getByTestId('site')).toHaveText('CreativeVault is ready');
    await expect(popup.getByTestId('status')).toHaveText('Installed');
    await expect(popup.getByTestId('cannot-capture')).toContainText('Open any website, then');
  });
});

test.describe('before setup chose a library', () => {
  test('says to finish setup in the app, not that a space is gone', async ({ page, server, shortcut, library, openPopup }) => {
    rmSync(library, { recursive: true, force: true });
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    // ping answers before a library is chosen; the popup asks for the spaces too, so it already says so.
    await expect(popup.getByTestId('status')).toHaveText('Setup not finished');
    await expect(popup.getByTestId('host-warning')).toContainText('Finish setup in the CreativeVault app');
    await expect(popup.getByTestId('pick')).toHaveCount(0);
    await popup.close();
    // The notice comes as picking starts with the shortcut, before anything is picked.
    await shortcut(page);
    const notice = page.getByTestId('cv-notice');
    await expect(notice).toContainText('Finish setup in the CreativeVault app');
    await expect(notice).not.toContainText('space is gone');
    expect(existsSync(library)).toBe(false);
  });
});

test.describe('first use with an empty library', () => {
  // Like the real app before its setup flow: no spaces, no saves.
  test.use({ spaces: '' });

  test('shows only what the app reports, and makes the first space from Save to', async ({ page, server, openPopup, startPicker, library }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('site')).toHaveText('127.0.0.1');
    await expect(popup.getByTestId('status')).toHaveText('Ready to capture');
    await popup.close();

    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    // No spaces yet: one row asks for a name, and the name becomes the space.
    await expect(picker.getByRole('option')).toHaveText(['New space…']);
    expect(readLibrary(library)).toEqual([]);
    await page.keyboard.type('Moodboard');
    await expect(picker.getByRole('option')).toHaveText(['New space “Moodboard”']);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.dir).toContain(join('spaces', 'moodboard'));
    expect(JSON.parse(readFileSync(join(library, 'spaces', 'moodboard', 'space.json'), 'utf8'))).toMatchObject({ name: 'Moodboard' });
  });
});

test.describe('consent', () => {
  test.use({ consent: false });

  const stored = (worker: import('@playwright/test').Worker) => worker.evaluate(() => chrome.storage.local.get('consent'));
  const tabOf = (worker: import('@playwright/test').Worker, url: string) =>
    worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, url);
  /**
   * True when the content script is in the page: it answers cv:ping, also when it has drawn
   * nothing yet (it runs in its own world, which the page cannot see). Or when it drew anything.
   */
  const injected = async (page: import('@playwright/test').Page, worker: import('@playwright/test').Worker) =>
    (await page.evaluate(() => Boolean(document.querySelector('[data-creativevault]')))) ||
    (await worker.evaluate((id) => chrome.tabs.sendMessage(id!, { type: 'cv:ping' }).then((r: { ok?: boolean } | undefined) => r?.ok === true, () => false), await tabOf(worker, page.url())));

  test('comes first: what is read and kept, where it goes, the privacy policy, Not now and Agree', async ({ page, server, openPopup, worker }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    const screen = popup.getByTestId('consent');
    await expect(screen.getByRole('heading', { name: 'What CreativeVault reads and keeps' })).toBeVisible();
    await expect(screen).toContainText('It reads a page only after you start capturing on it.');
    await expect(screen).toContainText('Nothing you save is sent to DesignCheer or anyone else.');
    await expect(popup.getByTestId('privacy-policy')).toHaveAttribute('href', PRIVACY_URL);
    await expect(popup.getByRole('group', { name: /Do you agree/ }).getByRole('button')).toHaveText(['Not now', 'Agree']);
    // Nothing about the page or the app before Agree: no status, no Start capturing, no library link.
    await expect(popup.getByTestId('status')).toHaveCount(0);
    await expect(popup.getByTestId('pick')).toHaveCount(0);
    await expect(popup.getByTestId('open-library')).toHaveCount(0);
    // Nothing is focused, so a stray Return agrees to nothing; every button is reachable with Tab.
    expect(await popup.evaluate(() => document.activeElement === document.body)).toBe(true);
    await popup.keyboard.press('Enter');
    // Agree's handler disables the button at once, so a Return that reached it would show here.
    expect(await popup.getByTestId('consent-agree').isEnabled()).toBe(true);
    await expect(screen).toBeVisible();
    // It fits Chrome's popup without scrolling, and every text is readable.
    const size = await popup.evaluate(() => ({ h: document.documentElement.scrollHeight, w: document.documentElement.scrollWidth }));
    expect(size.h).toBeLessThanOrEqual(600);
    expect(size.w).toBeLessThanOrEqual(320);
    expect(await lowContrast(popup, true)).toEqual([]);
    expect(await injected(page, worker)).toBe(false);
    // By now an Agree from that Return would have landed.
    expect(await stored(worker)).toEqual({ consent: null });
  });

  test('Not now reads nothing, and the screen comes back next time', async ({ page, server, openPopup, worker }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await popup.getByTestId('consent-decline').click();
    if (!popup.isClosed()) await popup.waitForEvent('close');
    expect(await stored(worker)).toEqual({ consent: null });
    expect(await injected(page, worker)).toBe(false);
    const again = await openPopup(page);
    await expect(again.getByTestId('consent')).toBeVisible();
  });

  test('before Agree the background injects nothing, whoever asks', async ({ page, server, openPopup, worker }) => {
    await page.goto(`${server.origin}/landing.html`);
    const tabId = await tabOf(worker, page.url());
    const popup = await openPopup(page);
    const pick = () => popup.evaluate((id) => chrome.runtime.sendMessage({ type: 'popup:run', tabId: id, action: 'pick', mode: 'section' }), tabId);
    expect(await pick()).toEqual({ ok: false, error: 'needs-consent' });
    expect(await injected(page, worker)).toBe(false);
    // After Agree the same request injects, which shows the check above can see an injection.
    expect(await popup.evaluate(() => chrome.runtime.sendMessage({ type: 'consent:agree' }))).toEqual({ ok: true, ran: false });
    expect(await pick()).toEqual({ ok: true });
    expect(await injected(page, worker)).toBe(true);
  });

  type Hooks = { handleCommand(c: string, t: chrome.tabs.Tab): Promise<void>; handleMenuClick(i: chrome.contextMenus.OnClickData, t: chrome.tabs.Tab): Promise<void> };
  const tabFor = (worker: import('@playwright/test').Worker, page: import('@playwright/test').Page) =>
    worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)!, page.url());
  const shortcutOn = (worker: import('@playwright/test').Worker, tab: chrome.tabs.Tab) =>
    worker.evaluate((t) => (globalThis as unknown as { __cvTest: Hooks }).__cvTest.handleCommand('start-picker', t), tab);
  const menuOn = (worker: import('@playwright/test').Worker, tab: chrome.tabs.Tab, frameId = 0) =>
    worker.evaluate(
      ([t, f]) => (globalThis as unknown as { __cvTest: Hooks }).__cvTest.handleMenuClick({ menuItemId: 'cv-save-selection', frameId: f, selectionText: 'text', editable: false, pageUrl: t.url! }, t),
      [tab, frameId] as const,
    );
  const pending = (worker: import('@playwright/test').Worker) => worker.evaluate(() => chrome.storage.session.get('pendingAction'));
  /** Chrome opens the real popup, which Playwright cannot drive: openPopup gives the same page, for the tab. */
  const quietOpenPopup = (worker: import('@playwright/test').Worker) =>
    worker.evaluate(() => Object.defineProperty(chrome.action, 'openPopup', { value: () => Promise.resolve(), configurable: true }));

  test('after the menu asked, Agree in the popup it opened goes on with it: Save to opens for the selected text; Not now forgets it', async ({ page, server, worker, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    await page.evaluate(() => {
      const range = document.createRange();
      range.selectNodeContents(document.querySelector('#hero h1')!);
      getSelection()!.removeAllRanges();
      getSelection()!.addRange(range);
    });
    const tab = await tabFor(worker, page);
    await quietOpenPopup(worker);

    // Not now forgets what the menu asked for, and keeps no page text.
    await menuOn(worker, tab);
    expect(JSON.stringify(await worker.evaluate(() => chrome.storage.session.get(null)))).not.toContain('text');
    const first = await openPopup(page);
    await first.getByTestId('consent-decline').click();
    if (!first.isClosed()) await first.waitForEvent('close');
    expect(await pending(worker)).toEqual({});

    await menuOn(worker, tab);
    const popup = await openPopup(page);
    // The page with the selection is in front again, as it is under Chrome's popup.
    await page.bringToFront();
    await Promise.all([popup.waitForEvent('close'), popup.getByTestId('consent-agree').click()]);
    await expect(page.getByTestId('cv-space-picker')).toBeVisible();
    expect(await pending(worker)).toEqual({});
  });

  test('only the popup the shortcut or the menu opened goes on with it, in the window of its tab; a selection in a frame is chosen again', async ({ context, page, server, worker, openPopup, extensionId }) => {
    await page.goto(`${server.origin}/landing.html`);
    const tab = await tabFor(worker, page);
    await quietOpenPopup(worker);
    const reset = () => worker.evaluate(() => chrome.storage.local.set({ consent: null }));

    // The popup the shortcut opened closes with no answer (a click outside): a later popup on the same tab runs nothing.
    await shortcutOn(worker, tab);
    await (await openPopup(page)).close();
    const later = await openPopup(page);
    await page.bringToFront();
    await later.getByTestId('consent-agree').click();
    await expect(later.getByTestId('consent')).toHaveCount(0);
    expect(await injected(page, worker)).toBe(false);
    expect(await pending(worker)).toEqual({});

    // Agree in a popup of another window runs nothing, though the first tab is still in front of its own window.
    await reset();
    await shortcutOn(worker, tab);
    const screenUrl = `chrome-extension://${extensionId}/popup/index.html`;
    const [elsewhere, otherWindow] = await Promise.all([
      context.waitForEvent('page', { predicate: (p) => p.url() === screenUrl }),
      worker.evaluate(
        async ([site, screen]) => {
          const win = await chrome.windows.create({ url: site, focused: false });
          await chrome.tabs.create({ windowId: win!.id!, url: screen, active: false });
          return win!.id!;
        },
        [`${server.origin}/cards.html`, screenUrl] as const,
      ),
    ]);
    await elsewhere.locator('#app:not([aria-busy])').waitFor();
    const first = await tabFor(worker, page);
    expect(first.active).toBe(true);
    expect(first.windowId).not.toBe(otherWindow);
    await elsewhere.getByTestId('consent-agree').click();
    await expect(elsewhere.getByTestId('consent')).toHaveCount(0);
    expect(await injected(page, worker)).toBe(false);
    expect(await pending(worker)).toEqual({});
    await worker.evaluate((id) => chrome.windows.remove(id), otherWindow);

    // A selection in a frame: the page cannot read it, so after Agree the popup says to choose it again, and nothing runs.
    await reset();
    await menuOn(worker, tab, 2);
    const framed = await openPopup(page);
    await page.bringToFront();
    await framed.getByTestId('consent-agree').click();
    await expect(framed.getByTestId('consent-done')).toContainText('Right click the text you selected and choose Save selection to CreativeVault again.');
    await expect(framed.getByRole('button', { name: 'Close' })).toBeFocused();
    expect(await injected(page, worker)).toBe(false);
    expect(await pending(worker)).toEqual({});
    await Promise.all([framed.waitForEvent('close'), framed.getByRole('button', { name: 'Close' }).click()]);
  });

  test('the shortcut and the menu read nothing and open the consent screen: the popup, or a tab when Chrome will not', async ({ context, page, server, worker, extensionId }) => {
    await page.goto(`${server.origin}/landing.html`);
    await page.bringToFront();
    const tab = await tabFor(worker, page);
    const shortcut = () => shortcutOn(worker, tab);
    const menu = () => menuOn(worker, tab);
    const popups = () => worker.evaluate(async () => (await chrome.runtime.getContexts({ contextTypes: ['POPUP' as chrome.runtime.ContextType] })).map((c) => c.documentUrl));

    // Chrome opens the real popup, which Playwright cannot drive (the screen it shows is tested above); it closes it through CDP.
    const cdp = await context.browser()!.newBrowserCDPSession();
    const closePopup = async () => {
      const { targetInfos } = await cdp.send('Target.getTargets');
      for (const t of targetInfos.filter((t) => t.url === `chrome-extension://${extensionId}/popup/index.html`)) await cdp.send('Target.closeTarget', { targetId: t.targetId });
    };
    for (const run of [shortcut, menu]) {
      await run();
      await expect.poll(popups).toEqual([`chrome-extension://${extensionId}/popup/index.html`]);
      expect(await injected(page, worker)).toBe(false);
      await closePopup();
      await expect.poll(popups).toEqual([]);
    }

    // A Chrome that will not open the popup (before 127, or no focused window): the same screen in a tab.
    await worker.evaluate(() => Object.defineProperty(chrome.action, 'openPopup', { value: () => Promise.reject(new Error('Could not find an active browser window.')), configurable: true }));
    for (const run of [shortcut, menu]) {
      const [screen] = await Promise.all([context.waitForEvent('page', { predicate: (p) => p.url() === `chrome-extension://${extensionId}/popup/index.html?consent` }), run()]);
      await expect(screen.getByTestId('consent')).toBeVisible();
      await screen.close();
      expect(await injected(page, worker)).toBe(false);
    }
    expect(await stored(worker)).toEqual({ consent: null });
  });

  test('in a tab of its own: Agree, then how to start, and Close', async ({ context, worker, extensionId }) => {
    const screen = await context.newPage();
    await screen.goto(`chrome-extension://${extensionId}/popup/index.html?consent`);
    await screen.getByTestId('consent-agree').click();
    const done = screen.getByTestId('consent-done');
    await expect(done).toContainText('You’re all set');
    await expect(done).toContainText(/Go back to the page and (press|click)/);
    expect(await stored(worker)).toEqual({ consent: CONSENT_VERSION });
    await Promise.all([screen.waitForEvent('close'), done.getByRole('button', { name: 'Close' }).click()]);
  });
});
