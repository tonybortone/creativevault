// The toolbar popup: ready, app missing, Can't capture, and the first run.

import { existsSync, rmSync } from 'node:fs';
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

  test('explains the missing app when you try to save', async ({ page, server, startPicker }) => {
    await page.goto(`${server.origin}/landing.html`);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-notice')).toContainText('Open the CreativeVault app once');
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
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const notice = page.getByTestId('cv-notice');
    await expect(notice).toContainText('Finish setup in the CreativeVault app');
    await expect(notice).not.toContainText('space is gone');
    expect(existsSync(library)).toBe(false);
  });
});

test.describe('first use with an empty library', () => {
  // Like the real app before its setup flow: no spaces, no saves.
  test.use({ spaces: '' });

  test('shows only what the app reports: 20 free saves and no spaces', async ({ page, server, openPopup, startPicker, library }) => {
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('Ready to capture');
    await expect(popup.getByTestId('free-saves')).toHaveText('20 free saves left');
    await popup.close();

    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker).toContainText('No spaces yet. Create one in the app.');
    await expect(picker.getByRole('option')).toHaveCount(0);
    await page.keyboard.press('Escape');

    // Found on this page cannot save anywhere either, and says so.
    await page.keyboard.press('Escape');
    const again = await openPopup(page);
    const closed = again.waitForEvent('close');
    await again.locator('[data-action="colours"]').click();
    await closed;
    await page.bringToFront();
    await expect(page.getByTestId('cv-found').locator('.cv-space-button')).toHaveText('No spaces');
    await expect(page.getByTestId('cv-found-save')).toBeDisabled();
    expect(readLibrary(library)).toEqual([]);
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

