// The keys added for keyboard users, in Chrome with the built extension: the
// arrows move and resize an Area, 1 to 9 and N in Save to, C and O on the
// receipt, the ? sheet, and none of them while the focus is in a field of
// the page. Motion's R, T, S and Esc are in recording.spec.ts.

import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { Page } from '@playwright/test';
import { test, expect, readLibrary, realHost } from './fixtures';

async function waitSaved(page: Page) {
  const card = page.getByTestId('cv-progress');
  await expect(card).toHaveAttribute('data-state', 'saved');
  return card;
}

/** Area, and a rectangle drawn from (100, 150) to (620, 300). */
async function drawArea(page: Page) {
  await page.getByTestId('cv-bar').locator('[data-item="area"]').click();
  await page.mouse.move(100, 150);
  await page.mouse.down();
  await page.mouse.move(400, 260, { steps: 4 });
  await page.mouse.move(620, 300, { steps: 4 });
  await page.mouse.up();
  await expect(page.getByTestId('cv-area-label')).toContainText('Area · 520 × 150');
}

/** A text field of the page, with the focus in it, while our UI is on screen. */
async function focusPageField(page: Page) {
  await page.evaluate(() => {
    const input = document.createElement('input');
    input.id = 'cv-test-field';
    Object.assign(input.style, { position: 'fixed', left: '8px', top: '8px' });
    document.body.append(input);
    input.focus();
  });
}

test.describe('keys', () => {
  test.beforeEach(async ({ page, server }) => {
    await page.goto(`${server.origin}/landing.html`);
  });

  test('Area: the arrows move the area 1 px, Shift 10 px, Option resizes it, and Return saves just that', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await drawArea(page);
    const label = page.getByTestId('cv-area-label');
    const before = (await page.getByTestId('cv-area').boundingBox())!;
    for (let i = 0; i < 3; i++) await page.keyboard.press('ArrowRight');
    await page.keyboard.press('Shift+ArrowDown');
    await expect.poll(async () => (await page.getByTestId('cv-area').boundingBox())!.x).toBe(before.x + 3);
    expect((await page.getByTestId('cv-area').boundingBox())!.y).toBe(before.y + 10);
    await page.keyboard.press('Alt+ArrowRight');
    await page.keyboard.press('Alt+Shift+ArrowDown');
    await expect(label).toContainText('Area · 521 × 160');
    // The page did not scroll with the arrows.
    expect(await page.evaluate(() => scrollY)).toBe(0);
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    await waitSaved(page);
    const [item] = readLibrary(library);
    expect(item!.save.box).toMatchObject({ width: 521, height: 160, scrollX: 103, scrollY: 160 });
  });

  test('Area: with the focus in a field of the page, the arrows stay the field’s', async ({ page, startPicker }) => {
    await startPicker(page);
    await drawArea(page);
    const before = (await page.getByTestId('cv-area').boundingBox())!;
    await focusPageField(page);
    await page.keyboard.press('ArrowRight');
    await page.keyboard.press('Alt+ArrowRight');
    await page.waitForTimeout(100);
    expect(await page.getByTestId('cv-area').boundingBox()).toEqual(before);
    await expect(page.getByTestId('cv-area-label')).toContainText('Area · 520 × 150');
  });

  test('Save to: a number saves to the space in that row, and N makes a new space from the name typed next', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    // The keys are said under the list.
    await expect(picker.locator('.cv-list-footer')).toContainText('1 to 3 picks · N new space');
    const second = (await picker.getByRole('option').nth(1).locator('.cv-name').textContent())!;
    await page.keyboard.press('2');
    await waitSaved(page);
    const [first] = readLibrary(library);
    const folder = first!.dir.split('/').at(-2)!;
    expect(JSON.parse(readFileSync(join(library, 'spaces', folder, 'space.json'), 'utf8')).name).toBe(second);
    // The next save: N, a name, Return.
    await page.locator('#hero p').first().hover({ force: true });
    await page.keyboard.press('Enter');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.press('n');
    await expect(picker.locator('input')).toHaveAttribute('placeholder', 'Name the new space');
    await page.keyboard.type('Keys test');
    await expect(picker.getByRole('option')).toHaveText(['New space “Keys test”']);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toContainText('Saved to Keys test');
    const items = readLibrary(library);
    expect(items).toHaveLength(2);
    expect(items[1]!.dir).toContain(join('spaces', 'keys-test'));
  });

  test('the receipt: C copies for AI and O opens the save in the app', async ({ page, startPicker, library }) => {
    test.skip(realHost, 'The mock host records what it was asked to open.');
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    const card = await waitSaved(page);
    await expect(card.getByTestId('cv-copy-ai')).toHaveAttribute('aria-keyshortcuts', 'C');
    await page.keyboard.press('c');
    await expect(card.getByTestId('cv-copy-ai')).toHaveText(/Copied|Couldn’t copy/);
    // Picking carries on underneath, untouched by the key.
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    await page.keyboard.press('o');
    const [item] = readLibrary(library);
    await expect
      .poll(() => (existsSync(join(library, '.mock', 'opened.jsonl')) ? readFileSync(join(library, '.mock', 'opened.jsonl'), 'utf8') : ''))
      .toContain(`creativevault://save/${item!.save.id}`);
  });

  test('the receipt once the flow ended: C is the page’s again, unless the pointer is on the receipt', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="link"]').click();
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.press('1');
    const card = await waitSaved(page);
    await expect(page.getByTestId('cv-bar')).toHaveCount(0);
    const copy = card.getByTestId('cv-copy-ai');
    await page.mouse.move(400, 300);
    await page.keyboard.press('c');
    await page.waitForTimeout(300);
    await expect(copy).toHaveText('Copy for AI');
    await card.hover();
    await page.keyboard.press('c');
    await expect(copy).toHaveText(/Copied|Couldn’t copy/);
  });

  test('? shows every shortcut over the page, Esc closes it and picking goes on; never from a field of the page', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.keyboard.press('Shift+Slash');
    const sheet = page.getByTestId('cv-keys');
    await expect(sheet).toBeVisible();
    await expect(sheet).toContainText('Keyboard shortcuts');
    for (const words of ['stop and save', 'save timing', 'copy for AI', 'new space', 'resize it']) await expect(sheet).toContainText(words);
    await page.keyboard.press('Escape');
    await expect(sheet).toHaveCount(0);
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    // From a field the key types.
    await focusPageField(page);
    await page.keyboard.press('Shift+Slash');
    await page.waitForTimeout(100);
    await expect(sheet).toHaveCount(0);
    expect(await page.locator('#cv-test-field').inputValue()).toBe('?');
  });

  test('How it works lists every shortcut', async ({ page, worker, startPicker }) => {
    // Picking puts the page's script in; then How it works, as the popup asks for it.
    await startPicker(page);
    await worker.evaluate(async (url) => {
      const tab = (await chrome.tabs.query({})).find((t) => t.url === url);
      await chrome.tabs.sendMessage(tab!.id!, { type: 'cv:run', action: 'howItWorks' });
    }, page.url());
    const how = page.getByTestId('cv-how');
    await expect(how).toBeVisible();
    await how.locator('summary').click();
    const keys = page.getByTestId('cv-how-keys');
    for (const words of ['record', 'stop and save', 'copy for AI', 'pick a space', 'show these shortcuts']) await expect(keys).toContainText(words);
  });
});

test.describe('Save to, with a space whose name starts with a number', () => {
  test.use({ spaces: 'Inspo:blue,Clients:pink,2025 Moodboard:green' });

  test('typing 2025 finds that space: the 2 types, nothing is saved until Return', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/landing.html`);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.type('2025');
    await expect(picker.locator('input')).toHaveValue('2025');
    await expect(picker.getByRole('option')).toHaveCount(1);
    await expect(picker.getByRole('option').locator('.cv-name')).toHaveText('2025 Moodboard');
    expect(readLibrary(library)).toEqual([]);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toContainText('Saved to 2025 Moodboard');
  });
});
