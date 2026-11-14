// The toolbar popup: ready, app missing, Can't capture, and the first run.

import { test, expect } from './fixtures';

test.describe('popup', () => {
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
    failSaves('disconnected');
    await page.goto(`${server.origin}/landing.html`);
    const popup = await openPopup(page);
    await expect(popup.getByTestId('status')).toHaveText('App not answering');
    await expect(popup.getByTestId('host-warning')).toContainText('Open CreativeVault on your Mac');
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
    await expect(popup.getByTestId('host-warning')).toContainText('Install the Mac app to save');
    await expect(popup.getByTestId('pick')).toBeEnabled();
  });

  test('explains the missing app when you try to save', async ({ page, server, startPicker }) => {
    await page.goto(`${server.origin}/landing.html`);
    await startPicker(page);
    await page.locator('#hero h1').hover();
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-notice')).toContainText('CreativeVault app not found');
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
