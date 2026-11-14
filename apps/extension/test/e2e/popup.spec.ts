// The toolbar popup: ready, app missing, Can't capture, and the first run.

import { existsSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { test, expect, readLibrary, realHost } from './fixtures';

test.describe('popup', () => {
  test('fits Chrome\'s popup without scrolling', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    const size = await popup.evaluate(() => ({ h: document.documentElement.scrollHeight, w: document.documentElement.scrollWidth }));
    expect(size.h).toBeLessThanOrEqual(600);
    expect(size.w).toBeLessThanOrEqual(380);
  });

  test('is ready when the app answers, and lists the one click saves', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('Ready to capture');
    await expect(popup.getByTestId('free-saves')).toHaveText('20 free saves left');
    await expect(popup.locator('.domain')).toHaveText('127.0.0.1');
    await expect(popup.getByTestId('pick')).toBeFocused();
    const actions = await popup.locator('.action strong').allTextContents();
    expect(actions).toEqual(['Section', 'Motion', 'Fonts', 'Colours', 'Images and icons', 'Whole page', 'Link']);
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
    await expect(popup.getByTestId('host-warning')).toContainText('Open CreativeVault on your Mac, then try again');
  });

  test('shows the Can’t capture state on pages Chrome keeps to itself', async ({ context, openPopup }) => {
    const blank = await context.newPage();
    await blank.goto('about:blank');
    const popup = await openPopup(blank);
    await expect(popup.getByTestId('cannot-capture')).toContainText('This page can’t be captured');
    await expect(popup.getByTestId('pick')).toHaveCount(0);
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

  test('says the app is not found but still lets you pick', async ({ page, server, openPopup }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('App not found');
    // Not installed and installed but never opened look the same to Chrome: opening the app comes first.
    await expect(popup.getByTestId('host-warning')).toContainText('Open the CreativeVault app once');
    await expect(popup.getByTestId('host-warning')).toContainText('Not installed yet? Install CreativeVault on your Mac first');
    await expect(popup.getByTestId('pick')).toBeEnabled();
  });

  test('explains the missing app as picking starts, before anything is picked', async ({ page, server, startPicker }) => {
    await page.goto(`${server.origin}/landing.html`);
    await startPicker(page);
    await expect(page.getByTestId('cv-notice')).toContainText('Open the CreativeVault app once');
    // Picking stopped: no outline, and the page takes clicks again.
    await expect(page.getByTestId('cv-bar')).toHaveCount(0);
  });
});

test.describe('first run', () => {
  test.use({ firstRunDone: false });

  test('opens How it works on the page, then the picker', async ({ page, server, openPopup, worker }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page, { waitUntilReady: false });
    if (!popup.isClosed()) await popup.waitForEvent('close');
    await page.bringToFront();
    const dialog = page.getByTestId('cv-how');
    await expect(dialog).toBeVisible();
    await expect(dialog.getByRole('heading').first()).toBeVisible();
    await page.getByTestId('cv-try').click();
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    expect(await worker.evaluate(() => chrome.storage.local.get('firstRunDone'))).toEqual({ firstRunDone: true });
  });
});

test.describe('before setup chose a library', () => {
  test('says to finish setup in the app, not that a space is gone', async ({ page, server, startPicker, library, openPopup }) => {
    rmSync(library, { recursive: true, force: true });
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    // ping answers before a library is chosen; the popup asks for the spaces too, so it already says so.
    await expect(popup.getByTestId('status')).toHaveText('Setup not finished');
    await expect(popup.getByTestId('host-warning')).toContainText('Finish setup in the CreativeVault app');
    await popup.close();
    // The notice comes as picking starts, before anything is picked.
    await startPicker(page);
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
    await expect(popup.getByTestId('status')).toHaveText('Ready to capture');
    await expect(popup.getByTestId('free-saves')).toHaveText('20 free saves left');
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

