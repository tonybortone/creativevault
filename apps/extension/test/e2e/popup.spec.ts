// The mini popup (extension-popup-area-recording 1): one status line, Start
// capturing or one line with at most one action, and the library link.

import { existsSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { test, expect, readLibrary, realHost } from './fixtures';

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
    // Twenty left is not few: no count.
    await expect(popup.getByTestId('free-saves')).toHaveCount(0);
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

  test('starts picking at once, with one line that says what to do', async ({ page, server, openPopup, worker }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page, { waitUntilReady: false });
    if (!popup.isClosed()) await popup.waitForEvent('close');
    await page.bringToFront();
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    await expect(page.getByText('Hover anything, click to save it')).toBeVisible();
    await expect(page.getByTestId('cv-how')).toHaveCount(0);
    expect(await worker.evaluate(() => chrome.storage.local.get('firstRunDone'))).toEqual({ firstRunDone: true });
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
    await expect(popup.getByTestId('free-saves')).toHaveCount(0);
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

  test.describe('with one free save left', () => {
    test.use({ savesMade: 19 });

    test('says 1 free save', async ({ page, server, openPopup }) => {
      await page.goto(`${server.origin}/landing.html`);
      const popup = await openPopup(page);
      await expect(popup.getByTestId('free-saves')).toHaveText('1 free save left');
    });
  });
});

