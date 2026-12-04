// Selected text saved as a Prompt or Code, and code blocks picked in Section
// mode (save-kinds 3 and 7.3), end to end: the shortcut and the right click
// menu fired through the test build's hooks, the mock host, the library.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { Page, Worker } from '@playwright/test';
import { lowContrast } from './contrast';
import { test, expect, readLibrary, realHost, savesSent, validateSchema } from './fixtures';

const PROMPT = 'a lighthouse on a cliff at dusk, soft rim light, film grain, wide shot';

type Hooks = {
  handleCommand(command: string, tab: chrome.tabs.Tab): Promise<void>;
  handleMenuClick(info: chrome.contextMenus.OnClickData, tab: chrome.tabs.Tab): Promise<void>;
};

/** The tab that shows `url`, from the service worker. */
async function tabFor(worker: Worker, url: string) {
  return worker.evaluate(async (u) => {
    const tabs = await chrome.tabs.query({});
    return tabs.find((t) => t.url === u) ?? null;
  }, url);
}

/** The shortcut, as chrome.commands.onCommand would fire it. */
async function pressShortcut(worker: Worker, page: Page) {
  const tab = await tabFor(worker, page.url());
  expect(tab, 'the page’s tab').not.toBeNull();
  await worker.evaluate(async (t) => (globalThis as unknown as { __cvTest: Hooks }).__cvTest.handleCommand('start-picker', t), tab!);
}

/** Save selection to CreativeVault, as chrome.contextMenus.onClicked would fire it. */
async function chooseMenu(worker: Worker, page: Page, selectionText: string) {
  const tab = await tabFor(worker, page.url());
  expect(tab, 'the page’s tab').not.toBeNull();
  const info = { menuItemId: 'cv-save-selection', frameId: 0, editable: false, pageUrl: page.url(), selectionText };
  await worker.evaluate(async ([i, t]) => (globalThis as unknown as { __cvTest: Hooks }).__cvTest.handleMenuClick(i as chrome.contextMenus.OnClickData, t), [info, tab!] as const);
}

/** Selects everything inside `selector`, like dragging over it. */
async function selectAll(page: Page, selector: string) {
  await page.evaluate((sel) => {
    const range = document.createRange();
    range.selectNodeContents(document.querySelector(sel)!);
    const selection = getSelection()!;
    selection.removeAllRanges();
    selection.addRange(range);
  }, selector);
}

/** Chooses a space in the open Save to by typing, like a keyboard user. */
async function saveTo(page: Page, name: string) {
  const picker = page.getByTestId('cv-space-picker');
  await expect(picker.getByRole('option').first()).toBeVisible();
  await page.keyboard.type(name.slice(0, 4));
  await expect(picker.getByRole('option')).toHaveCount(1);
  await page.keyboard.press('Enter');
}

async function waitSaved(page: Page) {
  const card = page.getByTestId('cv-progress');
  await expect(card).toHaveAttribute('data-state', 'saved');
  return card;
}

function onlySave(library: string) {
  const items = readLibrary(library);
  expect(items, 'one save in the library').toHaveLength(1);
  const item = items[0]!;
  expect(validateSchema.errors ?? [], 'save.json follows schema/save.schema.json').toEqual([]);
  expect(validateSchema(item.save), JSON.stringify(validateSchema.errors)).toBe(true);
  return item;
}

const head = (page: Page) => page.getByTestId('cv-picker-head');
const chip = (page: Page) => head(page).locator('.cv-kind-chip');

test.describe('save text', () => {
  test.describe('a prompt next to its picture', () => {
    test.beforeEach(async ({ page, server }) => {
      await page.goto(`${server.origin}/prompt-card.html`);
    });

    test('the shortcut on a selected paragraph opens Save to with the prompt and saves it with its result', async ({ page, worker, library }) => {
      await selectAll(page, '#prompt');
      await pressShortcut(worker, page);
      await expect(head(page)).toBeVisible();
      await expect(chip(page)).toHaveText('PROMPT');
      await expect(head(page).locator('.cv-excerpt')).toHaveText(PROMPT);
      await expect(page.getByRole('group', { name: 'Saving a prompt', exact: true })).toBeVisible();
      await expect(page.getByRole('checkbox', { name: 'Add the picture from the page as a result' })).toBeChecked();
      await expect(page.getByRole('button', { name: 'Pick something else' })).toBeVisible();

      await saveTo(page, 'Inspiration');
      const card = await waitSaved(page);
      await expect(card).toContainText('Saved to Inspiration');
      await expect(card.locator('.cv-sub')).toContainText('Prompt with 1 result');
      await expect(card.getByTestId('cv-copy-ai')).toBeVisible();

      const item = onlySave(library);
      expect(item.dir).toContain(join('spaces', 'inspiration'));
      expect(item.save).toMatchObject({ kind: 'prompt', space: 'inspiration', files: { text: 'prompt.txt' }, prompt: { format: 'text' } });
      expect(item.files).toEqual(expect.arrayContaining(['prompt.txt', 'results/1.png', 'save.json']));
      expect(readFileSync(join(item.dir, 'prompt.txt'), 'utf8')).toBe(PROMPT);
      // The result is the picture's own file.
      expect(readFileSync(join(item.dir, 'results/1.png'))).toEqual(readFileSync(new URL('../fixtures/images/poster-800.png', import.meta.url)));
    });

    test('the shortcut on one double clicked word starts picking and saves nothing', async ({ page, worker, library }) => {
      await page.locator('#prompt').dblclick();
      expect((await page.evaluate(() => getSelection()!.toString())).trim()).toMatch(/^\S+$/);
      await pressShortcut(worker, page);
      await expect(page.getByTestId('cv-bar')).toBeVisible();
      await expect(page.getByTestId('cv-space-picker')).toHaveCount(0);
      await page.keyboard.press('Escape');
      await expect(page.getByTestId('cv-bar')).toHaveCount(0);
      expect(readLibrary(library)).toEqual([]);
    });

    test('the right click menu saves even one word', async ({ page, worker, library }) => {
      await page.locator('#prompt').dblclick();
      const word = (await page.evaluate(() => getSelection()!.toString())).trim();
      await chooseMenu(worker, page, word);
      await expect(chip(page)).toHaveText('PROMPT');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      const item = onlySave(library);
      expect(item.save.kind).toBe('prompt');
      expect(readFileSync(join(item.dir, 'prompt.txt'), 'utf8')).toBe(word);
    });

    test('Save to with a header works from the keyboard alone', async ({ page, worker, library }) => {
      await selectAll(page, '#prompt');
      await pressShortcut(worker, page);
      await expect(head(page)).toBeVisible();
      const search = page.getByTestId('cv-space-picker').getByRole('combobox');
      await expect(search).toBeFocused();
      await page.keyboard.press('Tab');
      await expect(page.getByRole('radio', { name: 'Prompt', exact: true })).toBeFocused();
      await page.keyboard.press('Tab');
      const results = page.getByRole('checkbox', { name: 'Add the picture from the page as a result' });
      await expect(results).toBeFocused();
      await page.keyboard.press('Space');
      await expect(results).not.toBeChecked();
      await page.keyboard.press('Tab');
      const instead = page.getByRole('button', { name: 'Pick something else' });
      await expect(instead).toBeFocused();
      await page.keyboard.press('Tab');
      await expect(search).toBeFocused();
      await page.keyboard.press('Shift+Tab');
      await expect(instead).toBeFocused();
      // Pick something else starts picking and saves nothing.
      await page.keyboard.press('Enter');
      await expect(page.getByTestId('cv-bar')).toBeVisible();
      await expect(page.getByTestId('cv-space-picker')).toHaveCount(0);
      expect(readLibrary(library)).toEqual([]);
      expect(savesSent(library)).toEqual([]);
    });

    for (const colorScheme of ['light', 'dark'] as const) {
      test.describe(`${colorScheme} mode`, () => {
        test.use({ colorScheme });
        test('every text on Save to with a header is readable', async ({ page, worker }) => {
          await selectAll(page, '#prompt');
          await pressShortcut(worker, page);
          await expect(head(page)).toBeVisible();
          await page.waitForTimeout(400);
          const low = await lowContrast(page);
          expect(low, JSON.stringify(low, null, 1)).toEqual([]);
        });
      });
    }
  });

  test('a picture from another site that the page may not draw gets no thumbnail by its address, so the page asks for nothing again', async ({ context, page, server, worker }) => {
    await context.addCookies([{ name: 'sid', value: 'cv-cookie', url: server.origin }]);
    const sent: import('@playwright/test').Request[] = [];
    page.on('request', (request) => sent.push(request));
    await page.goto(`${server.origin}/prompt-cross.html`);
    await page.locator('#result').evaluate((img: HTMLImageElement) => img.decode());
    const picture = () => sent.filter((r) => r.url().includes('copy=thumb'));
    // The page's own request carries the cookie (cookies go by host, not port), which shows the check below can see one.
    expect(picture()).toHaveLength(1);
    expect(await picture()[0]!.headerValue('cookie')).toContain('cv-cookie');

    await selectAll(page, '#prompt');
    await pressShortcut(worker, page);
    await expect(page.getByRole('checkbox', { name: 'Add the picture from the page as a result' })).toBeChecked();
    // The background asks for it without cookies; it refuses a private address of another origin, so the tile stays empty here.
    const tiles = head(page).locator('.cv-results-thumbs > *');
    await expect(tiles).toHaveCount(1);
    await expect(tiles.first()).toHaveClass('cv-thumb-empty');
    await page.waitForTimeout(500);
    await expect(head(page).locator('.cv-results-thumbs img')).toHaveCount(0);
    expect(picture()).toHaveLength(1);
  });

  test.describe('code on a docs page', () => {
    test.beforeEach(async ({ page, server }) => {
      await page.goto(`${server.origin}/docs-code.html`);
    });

    test('a selection in a pre opens as Code; Tab, then → saves it as a Prompt', async ({ page, worker, library }) => {
      await selectAll(page, '#code code');
      await pressShortcut(worker, page);
      await expect(chip(page)).toHaveText('CODE · TYPESCRIPT · 8 LINES');
      await expect(page.getByRole('group', { name: 'Saving code, TypeScript, 8 lines', exact: true })).toBeVisible();
      // Code has no results row.
      await expect(page.getByTestId('cv-results')).toHaveCount(0);
      await page.keyboard.press('Tab');
      await expect(page.getByRole('radio', { name: 'Code', exact: true })).toBeFocused();
      await page.keyboard.press('ArrowRight');
      await expect(page.getByRole('radio', { name: 'Prompt', exact: true })).toHaveAttribute('aria-checked', 'true');
      await expect(page.getByRole('radio', { name: 'Prompt', exact: true })).toBeFocused();
      await expect(chip(page)).toHaveText('PROMPT');
      // Return in Save as saves to the space that is lit.
      await page.keyboard.press('Enter');
      await waitSaved(page);
      const item = onlySave(library);
      expect(item.save.kind).toBe('prompt');
      expect(item.files).toContain('prompt.txt');
      expect(item.files).not.toContain('code/snippet.ts');
    });

    test('Section mode outlines the pre as Code, and a click saves the code as Code', async ({ page, startPicker, library }) => {
      await startPicker(page);
      await page.locator('#code').hover({ force: true });
      const label = page.getByTestId('cv-label');
      await expect(label).toContainText('Code · TypeScript · 8 lines');
      // The key hint next to it: ⌥ Return saves it as a section.
      await expect(page.locator('[data-hint="section"]')).toHaveText(/⌥ Return\s*saves it as a section/);
      await page.locator('#code').click({ force: true });
      await saveTo(page, 'Inspiration');
      const card = await waitSaved(page);
      await expect(card.locator('.cv-sub')).toContainText('Code');
      await expect(card.locator('.cv-sub')).toContainText('TypeScript');
      await expect(card.locator('.cv-sub')).toContainText('8 lines');
      // Picking carries on, as after every pick.
      await expect(page.getByTestId('cv-bar')).toBeVisible();

      const item = onlySave(library);
      expect(item.save).toMatchObject({ kind: 'code', files: { text: 'code/snippet.ts' }, code: { language: 'typescript', lines: 8 } });
      expect(item.files).toContain('code/snippet.ts');
      expect(item.files).not.toContain('screenshot.png');
      const text = await page.locator('#code').evaluate((e) => e.textContent ?? '');
      expect(readFileSync(join(item.dir, 'code/snippet.ts'), 'utf8')).toBe(text);
    });

    test('Section mode with ⌥ saves the pre as a section, not as Code', async ({ page, startPicker, library }) => {
      await startPicker(page);
      await page.locator('#code').hover({ force: true });
      await expect(page.getByTestId('cv-label')).toContainText('Code ·');
      await page.locator('#code').click({ force: true, modifiers: ['Alt'] });
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      const item = onlySave(library);
      expect(item.save.kind).toBe('section');
      expect(item.files).toEqual(expect.arrayContaining(['code/index.html', 'screenshot.png']));
      expect(item.files).not.toContain('code/snippet.ts');
    });
  });

  test.describe('with an app that does not list kinds', () => {
    test.use({ legacy: true });
    test.skip(realHost, 'Only the mock host can answer like a 1.0 app.');

    test('a selection says Update CreativeVault to save this, and nothing is saved', async ({ page, server, worker, library }) => {
      await page.goto(`${server.origin}/prompt-card.html`);
      await selectAll(page, '#prompt');
      await pressShortcut(worker, page);
      const notice = page.getByTestId('cv-notice');
      await expect(notice).toContainText('Update CreativeVault to save this');
      await expect(notice).toContainText('CreativeVault on your Mac can’t keep prompts and code yet. Update it, then save again.');
      await expect(page.getByTestId('cv-space-picker')).toHaveCount(0);
      expect(readLibrary(library)).toEqual([]);
      expect(savesSent(library)).toEqual([]);
    });

    test('a click on a pre in Section mode saves a section, with no notice', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/docs-code.html`);
      await startPicker(page);
      await page.locator('#code').hover({ force: true });
      await expect(page.getByTestId('cv-label')).toContainText('Section ·');
      await page.locator('#code').click({ force: true });
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      await expect(page.getByTestId('cv-notice')).toHaveCount(0);
      const item = onlySave(library);
      expect(item.save.kind).toBe('section');
      expect(item.files).not.toContain('code/snippet.ts');
    });
  });
});
