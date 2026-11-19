// A capture is the page part and nothing of the browser: no scrollbar strip.
// Playwright's headless Chrome hides scrollbars, so these tests turn them back
// on. Where scrollbars are overlay ones (macOS), Chrome draws them over the
// page while it scrolls, as a stitched capture does screen by screen.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import type { Page } from '@playwright/test';
import { test, expect, readLibrary } from './fixtures';

const BAND: [number, number, number] = [0, 160, 0];
/** The sticky bar's height in tall-band.html, over the top of the band. */
const BAR = 48;

/**
 * The share of pixels, in the `columns` columns left of `right` (the image's
 * right edge by default) and rows `top` to `bottom`, that are not the band's green.
 */
function offBand(page: Page, image: Buffer, type: string, columns: number, rows?: { top: number; bottom: number }, right?: number) {
  return page.evaluate(
    async ({ data, type, columns, rows, right, band }) => {
      const img = new Image();
      img.src = `data:${type};base64,${data}`;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.width;
      canvas.height = img.height;
      const ctx = canvas.getContext('2d', { willReadFrequently: true })!;
      ctx.drawImage(img, 0, 0);
      const top = Math.max(0, Math.round(rows?.top ?? 0));
      const bottom = Math.min(img.height, Math.round(rows?.bottom ?? img.height));
      const edge = Math.min(img.width, Math.round(right ?? img.width));
      const px = ctx.getImageData(edge - columns, top, columns, bottom - top).data;
      let off = 0;
      for (let i = 0; i < px.length; i += 4) if (Math.abs(px[i]! - band[0]) + Math.abs(px[i + 1]! - band[1]) + Math.abs(px[i + 2]! - band[2]) > 36) off++;
      return off / (px.length / 4);
    },
    { data: image.toString('base64'), type, columns, rows, right, band: BAND },
  );
}

test.describe('captures with the page’s scrollbars drawn', () => {
  test.use({ scrollbars: true });

  test('a stitched part has no scrollbar strip at its edge', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/tall-band.html`);
    // The page's width without a classic scrollbar: an overlay one would be drawn over it, a classic one beside it.
    const contentWidth = await page.evaluate(() => document.documentElement.clientWidth);
    const contentHeight = await page.evaluate(() => document.documentElement.clientHeight);
    const overlay = await page.evaluate(() => innerWidth === document.documentElement.clientWidth);
    // Proof that this Chrome draws a scrollbar over the page while it scrolls, so a strip would show.
    let drawn = false;
    if (overlay) {
      await page.mouse.move(640, 400);
      await page.mouse.wheel(0, 400);
      await page.waitForTimeout(150);
      const dpr = await page.evaluate(() => devicePixelRatio);
      drawn = (await offBand(page, await page.screenshot(), 'image/png', 12 * dpr, { top: 0, bottom: 700 * dpr })) > 0.01;
      await page.evaluate(() => window.scrollTo({ top: 0, behavior: 'instant' }));
    }
    test.info().annotations.push({ type: 'scrollbars', description: overlay ? `overlay, ${drawn ? 'drawn over the page while it scrolls' : 'not drawn by this Chrome'}` : 'classic, beside the page' });

    await startPicker(page);
    await page.locator('#band').hover({ position: { x: 400, y: 300 }, force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    await page.keyboard.type('Insp');
    await expect(picker.getByRole('option')).toHaveCount(1);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');

    const [item] = readLibrary(library);
    expect(item!.save.box).toMatchObject({ height: 2400 });
    // The preview is the band, stitched from three screens: green to its right edge.
    expect(await offBand(page, readFileSync(join(item!.dir, 'preview.webp')), 'image/webp', 24)).toBeLessThan(0.002);
    // screenshot.png is the whole window: where the band shows in it, below the sticky bar
    // (the page as it was keeps it), green up to the page's right edge. A classic scrollbar
    // is part of the window, beside the page, so it stays.
    const box = item!.save.box!;
    const png = readFileSync(join(item!.dir, 'screenshot.png'));
    const scale = (png.readUInt32BE(16) as number) / box.viewportWidth!;
    expect(await offBand(page, png, 'image/png', 12 * scale, { top: (Math.max(0, box.y!) + BAR) * scale, bottom: contentHeight * scale }, contentWidth * scale)).toBeLessThan(0.002);
    // The page's own style is back as it was, also on the sticky bar the capture hid.
    expect(await page.evaluate(() => document.documentElement.getAttribute('style'))).toBeNull();
    expect(await page.evaluate(() => document.getElementById('bar')!.getAttribute('style'))).toBeNull();
  });

  test('an Area drawn to the window’s right edge stops at the page, with no grey scrollbar strip', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/classic-scrollbar.html`);
    const width = await page.evaluate(() => document.documentElement.clientWidth);
    const height = await page.evaluate(() => innerHeight);
    // The page styles its scrollbar, so it is a classic one: grey, beside the page.
    expect(await page.evaluate(() => innerWidth - document.documentElement.clientWidth)).toBe(16);
    await startPicker(page);
    await page.keyboard.press('2');
    await page.mouse.move(width - 300, 200);
    await page.mouse.down();
    await page.mouse.move(width + 10, Math.min(450, height - 100), { steps: 4 });
    await page.mouse.up();
    await expect(page.getByTestId('cv-area-label')).toContainText('Area · 300 ×');
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-space-picker').getByRole('option').first()).toBeVisible();
    await page.keyboard.type('Insp');
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'saved');
    const [item] = readLibrary(library);
    expect(item!.save.box!.width).toBe(300);
    // Green to its right edge: no scrollbar in it.
    expect(await offBand(page, readFileSync(join(item!.dir, 'preview.webp')), 'image/webp', 8)).toBeLessThan(0.002);
    expect(await offBand(page, readFileSync(join(item!.dir, 'screenshot.png')), 'image/png', 8)).toBeLessThan(0.002);
  });
});
