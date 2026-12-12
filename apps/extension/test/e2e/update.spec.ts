// The Mac app refreshes the extension's folder while Chrome is open
// (BundledExtension.swift). Chrome then opens the new popup from disk, but its
// background is still the old one until the extension reloads. Quitting Chrome
// does not change that when both builds have the same version.

import { chromium, type BrowserContext } from '@playwright/test';
import { cpSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { test, expect } from './fixtures';
import { EXTENSION_ID } from '../mock-host/install.mjs';
import { CONSENT_VERSION } from '../../src/shared/storage';

const POPUP = `chrome-extension://${EXTENSION_ID}/popup/index.html`;

/** The build before this one: its background does not know `messages`, like 0.1.2 and Agree. */
function olderBackground(background: string, messages: string[]): string {
  return messages.reduce((code, name) => {
    const line = `case "${name}":`;
    expect(code, `${line} in background.js`).toContain(line);
    return code.replace(line, `case "older ${name}":`);
  }, background);
}

async function launch(profile: string, extension: string): Promise<BrowserContext> {
  const context = await chromium.launchPersistentContext(profile, {
    channel: 'chromium',
    headless: !process.env.HEADED,
    args: [`--disable-extensions-except=${extension}`, `--load-extension=${extension}`],
  });
  // The event comes before Chrome has read background.js: files swapped right then would be the ones it runs.
  const worker = context.serviceWorkers()[0] ?? (await context.waitForEvent('serviceworker'));
  await expect.poll(() => worker.evaluate(() => chrome.runtime.onMessage.hasListeners()).catch(() => false)).toBe(true);
  // As it is for anyone who loaded the extension from a folder: without it Chrome turns such an extension off when it reloads.
  const settings = await context.newPage();
  await settings.goto('chrome://extensions');
  await settings.evaluate(() => {
    const { developerPrivate } = chrome as unknown as { developerPrivate: { updateProfileConfiguration(update: { inDeveloperMode: boolean }): Promise<void> } };
    return developerPrivate.updateProfileConfiguration({ inDeveloperMode: true });
  });
  await settings.close();
  return context;
}

test.describe('after the app updated the extension folder', () => {
  for (const { name, page, restart } of [
    { name: 'the popup', page: '', restart: false },
    { name: 'the consent screen in a tab', page: '?consent', restart: false },
    { name: 'the popup, once Chrome was quit and opened again,', page: '', restart: true },
  ]) {
    test(`${name} says so, and one click loads the new version, where Agree works`, async ({ extensionPath, runDir }) => {
      const extension = join(runDir, 'extension');
      mkdirSync(extension, { recursive: true });
      cpSync(extensionPath, extension, { recursive: true });
      const file = join(extension, 'background.js');
      const background = readFileSync(file, 'utf8');
      writeFileSync(file, olderBackground(background, ['consent:open', 'consent:agree', 'consent:decline', 'worker:build']));

      const profile = join(runDir, 'profile');
      let context = await launch(profile, extension);
      try {
        // The app opens and puts the new files in place. Chrome keeps the background it has, also after it quits.
        writeFileSync(file, background);
        if (restart) {
          await context.close();
          context = await launch(profile, extension);
        }
        const popup = await context.newPage();
        await popup.goto(`${POPUP}${page}`);
        await expect(popup.getByTestId('updated')).toContainText('CreativeVault was updated');
        await expect(popup.getByTestId('consent')).toHaveCount(0);

        const reloaded = context.waitForEvent('serviceworker');
        await Promise.all([popup.waitForEvent('close'), popup.getByTestId('finish-update').click()]);
        const worker = await reloaded;

        const again = await context.newPage();
        await again.goto(`${POPUP}${page}`);
        await expect(again.getByTestId('updated')).toHaveCount(0);
        await again.getByTestId('consent-agree').click();
        await expect(again.getByTestId('consent')).toHaveCount(0);
        expect(await worker.evaluate(() => chrome.storage.local.get('consent'))).toEqual({ consent: CONSENT_VERSION });
      } finally {
        await context.close();
      }
    });
  }
});
