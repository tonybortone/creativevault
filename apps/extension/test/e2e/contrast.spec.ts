// Every text the extension draws on a page must be readable, in light and
// dark mode: at least 4.5:1 against what is really behind it (3:1 for large
// text). Backgrounds with transparency are composited over both a white and
// a black page, and the worse result counts.

import { chmodSync } from 'node:fs';
import { join } from 'node:path';
import { lowContrast, type Low } from './contrast';
import { test, expect } from './fixtures';

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`contrast, ${colorScheme} mode`, () => {
    test.use({ colorScheme });

    test('every text on the overlay is readable', async ({ page, server, startPicker, openPopup, library }) => {
      await page.goto(`${server.origin}/landing.html`);
      const problems: (Low & { state: string })[] = [];
      const check = async (state: string) => problems.push(...(await lowContrast(page)).map((p) => ({ ...p, state })));

      const first = await openPopup(page);
      problems.push(...(await lowContrast(first, true)).map((p) => ({ ...p, state: 'popup' })));
      await first.close();

      await startPicker(page);
      await page.locator('#hero h1').hover({ force: true });
      await page.waitForTimeout(500);
      await check('picking');

      await page.keyboard.press('Enter');
      await page.getByTestId('cv-space-picker').getByRole('option').first().waitFor();
      await page.waitForTimeout(300);
      await check('save to');

      await page.keyboard.type('Insp');
      await page.keyboard.press('Enter');
      await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
      await page.waitForTimeout(300);
      await check('saved toast');
      await page.waitForTimeout(3200);

      const popup = await openPopup(page);
      const closed = popup.waitForEvent('close');
      await popup.locator('[data-action="found"]').click();
      await closed;
      await page.bringToFront();
      await expect(page.getByTestId('cv-found-save')).toBeEnabled();
      await page.waitForTimeout(400);
      await check('found');
      await page.keyboard.press('Escape');

      chmodSync(join(library, 'spaces', 'inspiration'), 0o555);
      try {
        const again = await openPopup(page);
        const gone = again.waitForEvent('close');
        await again.locator('[data-action="link"]').click();
        await gone;
        await page.bringToFront();
        await page.getByTestId('cv-space-picker').getByRole('option').first().waitFor();
        await page.keyboard.type('Insp');
        await page.keyboard.press('Enter');
        await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'error');
        await page.waitForTimeout(300);
        await check('error');
      } finally {
        chmodSync(join(library, 'spaces', 'inspiration'), 0o755);
      }

      expect(problems, JSON.stringify(problems, null, 1)).toEqual([]);
    });
  });
}
