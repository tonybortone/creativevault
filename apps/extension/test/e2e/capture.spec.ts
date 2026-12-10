// The capture flows on a real page, end to end: pick, Save to, native
// messaging to the mock host, and what lands in the library folder.

import { chmodSync, existsSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { Page, Worker } from '@playwright/test';
import { test, expect, expectPlaced, pngSize, readLibrary, realHost, savesSent, validateSchema, webpSize } from './fixtures';

const FIXTURES = fileURLToPath(new URL('../fixtures/', import.meta.url));

/** Chooses a space in the open Save to picker by typing, like a keyboard user. */
async function saveTo(page: Page, name: string) {
  const picker = page.getByTestId('cv-space-picker');
  await expect(picker.getByRole('option').first()).toBeVisible();
  await page.keyboard.type(name.slice(0, 4));
  await expect(picker.getByRole('option')).toHaveCount(1);
  await page.keyboard.press('Enter');
}

type CaptureCounts = { attached: number; refused: number; captured: number };
const fullCaptures = (worker: Worker) => worker.evaluate(() => (globalThis as unknown as { __cvTest: { fullCaptures(): CaptureCounts } }).__cvTest.fullCaptures());

/** Holds Chrome's debugger on the page's tab, as DevTools would, so a tall capture has to stitch. */
async function holdDebugger(worker: Worker, page: Page, hold: boolean) {
  await worker.evaluate(
    async ([url, on]) => {
      const tab = (await chrome.tabs.query({})).find((t) => t.url === url)!;
      if (on) await chrome.debugger.attach({ tabId: tab.id! }, '1.3');
      else await chrome.debugger.detach({ tabId: tab.id! }).catch(() => undefined);
    },
    [page.url(), hold] as const,
  );
}

/** RGB of points of a WebP file, decoded by Chrome. */
async function pixels(page: Page, file: string, points: [number, number][]): Promise<number[][]> {
  const data = readFileSync(file).toString('base64');
  return page.evaluate(
    async ({ data, points }) => {
      const img = new Image();
      img.src = `data:image/webp;base64,${data}`;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      const ctx = canvas.getContext('2d')!;
      ctx.drawImage(img, 0, 0);
      return points.map(([x, y]) => [...ctx.getImageData(x, y, 1, 1).data.slice(0, 3)]);
    },
    { data, points },
  );
}
const isBlue = ([r, g, b]: number[]) => r! < 60 && g! < 60 && b! > 200;
const isWhite = ([r, g, b]: number[]) => r! > 230 && g! > 230 && b! > 230;
const isRed = ([r, g, b]: number[]) => r! > 200 && g! < 60 && b! < 60;

async function waitSaved(page: Page) {
  const card = page.getByTestId('cv-progress');
  await expect(card).toHaveAttribute('data-state', 'saved');
  return card;
}

/** A space folder the app cannot write to, so a save fails with write_failed on any host. */
function lockSpace(library: string, folder: string, locked: boolean) {
  chmodSync(join(library, 'spaces', folder), locked ? 0o555 : 0o755);
}

function expectValid(save: object) {
  const ok = validateSchema(save);
  expect(validateSchema.errors ?? [], 'save.json follows schema/save.schema.json').toEqual([]);
  expect(ok).toBe(true);
}

test.describe('capture', () => {
  test.beforeEach(async ({ page, server }) => {
    await page.goto(`${server.origin}/landing.html`);
  });

  test('picks a section with the mouse and keys, and saves its code and screenshot', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    const label = page.getByTestId('cv-label');
    await expect(label).toContainText('Section ·');
    // ↑ goes to the parent: the whole hero.
    await page.keyboard.press('ArrowUp');
    const hero = await page.locator('#hero').boundingBox();
    await expect(label).toContainText(`${Math.round(hero!.width)} × ${Math.round(hero!.height)}`);
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    const card = await waitSaved(page);
    await expect(card).toContainText('Saved to Inspiration');
    // The toast shows the real preview of what was saved.
    await expect(card.locator('.cv-saved-thumb img')).toHaveAttribute('src', /^data:image\/webp;base64,/);
    // The receipt says what was kept, in the app's words, with Copy for AI and Open.
    await expect(card.locator('.cv-sub')).toContainText('Code');
    await expect(card.getByTestId('cv-copy-ai')).toBeVisible();
    // Picking carries on for the next save: the bar is back, and the hint says how to stop.
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    await expect(page.getByTestId('cv-label')).toContainText('Saved to Inspiration');

    const [item, ...rest] = readLibrary(library);
    expect(rest).toEqual([]);
    expect(item!.dir).toContain(join('spaces', 'inspiration'));
    expect(item!.files).toEqual(['code/index.html', 'code/styles.css', 'favicon.png', 'preview.webp', 'save.json', 'screenshot.png']);
    // The site icon, a 128 px PNG drawn from the page's SVG icon.
    expect(item!.save.source.favicon).toBe('favicon.png');
    expect(pngSize(join(item!.dir, 'favicon.png'))).toEqual({ width: 128, height: 128 });
    const save = item!.save;
    expectValid(save);
    expect(save).toMatchObject({
      kind: 'section',
      title: 'Hero: Plan and build products',
      space: 'inspiration',
      source: { domain: '127.0.0.1', pageTitle: 'Northwind, plan and build products' },
      files: { screenshot: 'screenshot.png', preview: 'preview.webp', html: 'code/index.html', css: 'code/styles.css' },
      box: { width: Math.round(hero!.width), height: Math.round(hero!.height) },
    });
    expect(save.fonts.map((f: { family: string }) => f.family)).toEqual(expect.arrayContaining(['Northwind Display', 'Inter']));
    expect(save.colours.map((c: { hex: string }) => c.hex)).toEqual(expect.arrayContaining(['#5E6AD2']));

    // Preview: the hero alone at 2x (at most 2400 px across), cropped exactly.
    const preview = webpSize(join(item!.dir, 'preview.webp'));
    expect(Math.abs(preview.width - Math.min(2400, Math.round(hero!.width * 2)))).toBeLessThanOrEqual(2);
    expect(Math.abs(preview.width / preview.height - hero!.width / hero!.height)).toBeLessThan(0.01);
    // screenshot.png: the visible page as it was, and the box that outlines the hero on it.
    await expectPlaced(page, item!, '#hero');

    const html = readFileSync(join(item!.dir, 'code/index.html'), 'utf8');
    expect(html).toContain('<h1>Plan and build products</h1>');
    expect(html).toContain('<html lang="en" data-theme="light">');
    expect(html).not.toMatch(/<script|onclick|secret-token|csrf/);

    const css = readFileSync(join(item!.dir, 'code/styles.css'), 'utf8');
    expect(css).toContain('.hero h1');
    expect(css).toMatch(/\.cta:hover/);
    expect(css).toContain('@keyframes float');
    expect(css).toContain('--brand');
    expect(css).toContain('@media (max-width: 720px)');
    expect(css).not.toContain('.unused-banner');
    expect(css).not.toContain('.footer');
  });

  test('Escape stops picking and leaves the page as it was', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Escape');
    await expect(page.locator('[data-creativevault]')).toHaveCount(0);
    // Clicks reach the page again: no shield is left over it.
    await page.evaluate(() => document.getElementById('cta')!.addEventListener('click', (e) => e.preventDefault()));
    await page.locator('#cta').click();
  });

  test('Escape or Done right after a save still shows where it went, sooner', async ({ page, startPicker }) => {
    for (const how of ['Escape', 'Done'] as const) {
      await startPicker(page);
      await page.locator('#hero h1').hover({ force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      // The save has landed and picking goes on, but the bar is still filling toward the receipt.
      const card = page.getByTestId('cv-progress');
      await expect(card).toHaveAttribute('data-landed', '');
      await expect(card).toHaveAttribute('data-state', 'saving');
      if (how === 'Escape') await page.keyboard.press('Escape');
      else await page.getByTestId('cv-bar').getByRole('button', { name: 'Done' }).click();
      // Picking ends at once, and the card stays to become the receipt.
      await expect(page.getByTestId('cv-bar')).toHaveCount(0);
      await expect(card).toHaveAttribute('data-state', 'saved', { timeout: 1000 });
      await expect(card).toContainText('Saved to Inspiration');
      await expect(card.getByTestId('cv-copy-ai')).toBeVisible();
      // Escape again closes it, and CreativeVault leaves the page.
      await page.keyboard.press('Escape');
      await expect(page.locator('[data-creativevault]')).toHaveCount(0);
    }
  });

  test('Escape with the focus in the capture bar ends picking at once', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Tab');
    await expect(page.getByTestId('cv-bar').locator('button:focus')).toHaveCount(1);
    await page.keyboard.press('Escape');
    await expect(page.locator('[data-creativevault]')).toHaveCount(0);
  });

  test('Escape with the focus in the capture bar goes back to picking from a chosen Motion part', async ({ page, startPicker }) => {
    await startPicker(page);
    // Motion chosen from the bar with the keys, then a part with the mouse: the focus stays in the bar.
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Tab');
    const motion = page.getByTestId('cv-bar').locator('[data-item="motion"]');
    while (!(await motion.evaluate((b) => b === (b.getRootNode() as ShadowRoot).activeElement))) await page.keyboard.press('ArrowRight');
    await page.keyboard.press('Enter');
    await expect(motion).toHaveAttribute('aria-pressed', 'true');
    await page.locator('#cta').click({ force: true });
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar).toBeVisible();
    expect(await motion.evaluate((b) => b === (b.getRootNode() as ShadowRoot).activeElement)).toBe(true);
    await page.keyboard.press('Escape');
    // As on the page: back to picking in Motion, with the capture bar still there.
    await expect(motionBar).toHaveCount(0);
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    await expect(page.getByTestId('cv-bar').locator('[data-item="motion"]')).toHaveAttribute('aria-pressed', 'true');
  });

  test('the page never enters its hover state while picking and saving', async ({ page, startPicker }) => {
    await startPicker(page);
    const cta = page.locator('#cta');
    await cta.hover({ force: true });
    await expect(page.getByTestId('cv-label')).toBeVisible();
    expect(await cta.evaluate((el) => el.matches(':hover'))).toBe(false);
    await page.keyboard.press('Enter');
    await expect(page.getByTestId('cv-space-picker')).toBeVisible();
    expect(await cta.evaluate((el) => el.matches(':hover'))).toBe(false);
  });

  for (const path of ['stitched', 'one render'] as const) {
    test(`a long capture stops cleanly when the user switches tabs (${path})`, async ({ page, worker, startPicker, library }) => {
      // A stitched capture scrolls screen by screen; one render scrolls the part through once first.
      if (path === 'stitched') await holdDebugger(worker, page, true);
      const before = await fullCaptures(worker);
      await startPicker(page);
      await page.locator('#tall h2').hover({ force: true });
      await page.keyboard.press('ArrowUp');
      await page.keyboard.press('Enter');
      await saveTo(page, 'Landing pages');
      // Open another tab in the same window as soon as the capture starts scrolling the page.
      const startY = await page.evaluate(() => scrollY);
      await page.waitForFunction((y) => Math.abs(scrollY - y) > 50, startY, { timeout: 20000, polling: 20 });
      await worker.evaluate(async (url) => {
        const tab = (await chrome.tabs.query({})).find((t) => t.url === url)!;
        const other = await chrome.tabs.create({ windowId: tab.windowId, url: 'data:text/html,<body style="background:magenta">Another tab</body>', active: true });
        await new Promise((r) => setTimeout(r, 2500));
        await chrome.tabs.update(tab.id!, { active: true });
        await chrome.tabs.remove(other.id!);
      }, page.url());
      const card = page.getByTestId('cv-progress');
      await expect(card).toHaveAttribute('data-state', 'error');
      await expect(card).toContainText('You switched tabs');
      // Nothing was saved, so nothing from the other tab can be in a save.
      expect(readLibrary(library)).toEqual([]);
      // The debugger was never lent for a capture that would be thrown away.
      if (path === 'one render') expect((await fullCaptures(worker)).attached).toBe(before.attached);
      if (path === 'stitched') await holdDebugger(worker, page, false);
    });
  }

  test('copying a part loads nothing again in the page, so no request carries the site’s cookies', async ({ context, page, server, startPicker, library }) => {
    await context.addCookies([{ name: 'sid', value: 'cv-cookie', url: server.origin }]);
    const sent: import('@playwright/test').Request[] = [];
    page.on('request', (request) => sent.push(request));
    await page.goto(`${server.origin}/quiet-copy.html`);
    await startPicker(page);
    await page.locator('#gallery').hover({ position: { x: 8, y: 8 }, force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const html = readFileSync(join(item!.dir, 'code/index.html'), 'utf8');
    expect(html).toContain('copy=lazy');
    expect(html).not.toContain('s3cret');
    // The page's own requests carry its cookie, which shows the check below can see one.
    const own = sent.filter((r) => r.url().includes('token=s3cret'));
    expect(own.length).toBeGreaterThan(0);
    expect(await own[0]!.headerValue('cookie')).toContain('cv-cookie');
    // The copy's addresses (lazy, without the secret, the video) are never asked for with it.
    const withCookie: string[] = [];
    for (const r of sent.filter((r) => /[?&]copy=/.test(r.url()) && !r.url().includes('token='))) {
      if ((await r.headerValue('cookie'))?.includes('cv-cookie')) withCookie.push(r.url());
    }
    expect(withCookie).toEqual([]);
  });

  test('a page served as XHTML keeps no token, typed text, handler or script in the copy', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/form.xhtml`);
    // There tagName keeps its case, so a check on it would let all of this through.
    expect(await page.evaluate(() => [document.contentType, document.querySelector('input')!.tagName])).toEqual(['application/xhtml+xml', 'input']);
    await startPicker(page);
    await page.locator('#signin').hover({ position: { x: 8, y: 8 }, force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const html = readFileSync(join(item!.dir, 'code/index.html'), 'utf8');
    expect(html).toContain('Sign in');
    expect(html).toContain('authenticity_token');
    expect(html).toMatch(/href="[^"]*\/forgot"/);
    for (const secret of ['hidden-s3cret', 'typed-name', 'typed-draft', 'cvRan', 's3cret']) expect(html, secret).not.toContain(secret);
  });

  test('a copy keeps no element inside one the saved file reads as text, so nothing in it comes alive', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/notes.xhtml`);
    // On the page, the xmp's text and its bold element are both there, and so are the odd names.
    expect(
      await page.evaluate(() => [
        document.contentType,
        document.querySelector('.code b')?.textContent,
        document.querySelector('.odd')?.hasAttribute('<x'),
        document.querySelector('.eq b')?.textContent,
        (window as { cvRan?: boolean }).cvRan,
      ]),
    ).toEqual(['application/xhtml+xml', 'bold', true, 'bold too', undefined]);
    await startPicker(page);
    await page.locator('#notes').hover({ position: { x: 8, y: 8 }, force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const html = readFileSync(join(item!.dir, 'code/index.html'), 'utf8');
    // Read back as HTML, the way the saved file is opened.
    const saved = await page.evaluate((text) => {
      const doc = new DOMParser().parseFromString(text, 'text/html');
      return {
        live: [...doc.querySelectorAll('*')].filter((el) => /^(img|script)$/.test(el.localName) || [...el.attributes].some((a) => a.name.startsWith('on'))).map((el) => el.outerHTML),
        bold: doc.querySelector('pre.code b')?.textContent ?? null,
        boldToo: doc.querySelector('pre.eq b')?.textContent ?? null,
        spans: [...doc.querySelectorAll('span.odd, span.accent')].map((el) => el.textContent),
        prefixed: doc.querySelector('b.prefixed')?.textContent ?? null,
        canvas: !!doc.querySelector('canvas.pcanvas'),
        drawing: doc.querySelector('svg.logo rect.after')?.namespaceURI ?? null,
        link: doc.querySelector('svg.logo a.plink')?.getAttributeNS('http://www.w3.org/1999/xlink', 'href') ?? null,
        scripted: [...doc.querySelectorAll('*')].flatMap((el) => [...el.attributes].filter((a) => /script:/i.test(a.value)).map((a) => a.name)),
        pres: [...doc.querySelectorAll('pre.split, pre.in-svg')].map((el) => el.textContent),
        text: doc.body.textContent ?? '',
      };
    }, html);
    expect(saved.live).toEqual([]);
    expect(saved.bold).toBe('bold');
    // Saved under a name an HTML parser reads as a tag, and without the names it would not take.
    expect(saved.boldToo).toBe('bold too');
    expect(saved.spans).toEqual(['odd name', 'accent']);
    expect(saved.prefixed).toBe('prefixed');
    expect(saved.canvas).toBe(true);
    expect(saved.drawing).toBe('http://www.w3.org/2000/svg');
    expect(saved.link).toBe('#ok');
    expect(saved.scripted).toEqual([]);
    expect(saved.pres).toEqual(['</xmp><img src="x" onerror="window.cvRan = true" />', '<img src="x" onerror="window.cvRan = true" />']);
    expect(saved.text).toContain('Notes');
  });

  test('a page address with a token never reaches the saved files', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/landing.html?token=s3cret&ref=mail#access_token=xyz`);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const files = ['save.json', 'code/index.html', 'code/styles.css'].map((f) => readFileSync(join(item!.dir, f), 'utf8'));
    for (const [i, text] of files.entries()) {
      expect(text, `file ${i}`).not.toContain('s3cret');
      expect(text, `file ${i}`).not.toContain('access_token');
    }
    expect(files[1]).toContain('landing.html?ref=mail');
  });

  test('the outline glides to a new part, and moves at once under reduced motion', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.waitForTimeout(700);
    /** The outline's box and the part's box grown by the 4 px outset, one frame after a key. */
    const measure = (selector: string) =>
      page.evaluate(async (selector) => {
        await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
        const box = document.querySelector('[data-creativevault]')!.shadowRoot!.querySelector('[data-testid="cv-highlight"]')!.getBoundingClientRect();
        const part = document.querySelector(selector)!.getBoundingClientRect();
        return { box: { x: box.x, w: box.width }, part: { x: part.x - 4, w: part.width + 8 } };
      }, selector);

    await page.keyboard.press('ArrowUp');
    const during = await measure('#hero');
    // On its way: wider than the heading was, not yet as wide as the hero.
    expect(during.box.w).toBeLessThan(during.part.w - 4);
    await page.waitForTimeout(700);
    const after = await measure('#hero');
    expect(Math.abs(after.box.w - after.part.w)).toBeLessThan(1);
    expect(Math.abs(after.box.x - after.part.x)).toBeLessThan(1);

    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.keyboard.press('ArrowDown');
    const reduced = await measure('#hero h1');
    expect(Math.abs(reduced.box.w - reduced.part.w)).toBeLessThan(1);
  });

  test('the Save to field shows where focus is', async ({ page, startPicker }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('combobox')).toBeFocused();
    // A real label, and a clear button with a 24 px target, measured once the picker has risen in.
    await expect(picker.getByLabel('Save to space')).toBeFocused();
    // A cancelled animation (a transition that restarts) rejects its finished promise and is over all
    // the same. New ones can start meanwhile, so wait until none is left.
    await picker.evaluate(async (el) => {
      for (let round = 0; round < 10; round++) {
        const running = el.getAnimations({ subtree: true });
        if (!running.length) return;
        await Promise.all(running.map((a) => a.finished.catch(() => undefined)));
      }
    });
    // Nothing to clear yet, so no clear button; it comes with the first letter.
    await expect(picker.getByRole('button', { name: 'Clear search' })).toBeHidden();
    await page.keyboard.type('I');
    const clear = await picker.getByRole('button', { name: 'Clear search' }).boundingBox();
    expect(clear!.width).toBeGreaterThanOrEqual(24);
    expect(clear!.height).toBeGreaterThanOrEqual(24);
    const line = () => picker.locator('.cv-search').evaluate((el) => getComputedStyle(el).boxShadow);
    // The line under the field turns 2 px while it has focus. It eases in and out, so read it once it has settled.
    await expect.poll(line).toContain('0px -2px 0px 0px inset');
    await picker.getByRole('button', { name: 'Clear search' }).focus();
    await expect.poll(line).not.toContain('-2px');
  });

  test('Done on the bar ends picking for mouse users, and text picks its block', async ({ page, startPicker }) => {
    await startPicker(page);
    // Hovering a word in a link picks the paragraph around it.
    const inline = page.locator('a, strong, em, span').filter({ hasText: /\S/ }).first();
    if (await inline.count()) {
      const block = await inline.evaluate((el) => {
        let e: Element = el;
        while (e.parentElement && getComputedStyle(e).display === 'inline') e = e.parentElement;
        const r = e.getBoundingClientRect();
        return `${Math.round(r.width)} × ${Math.round(r.height)}`;
      });
      await inline.hover({ force: true });
      await expect(page.getByTestId('cv-label')).toContainText(block);
    }
    await page.getByTestId('cv-bar').getByRole('button', { name: 'Done' }).click();
    await expect(page.getByTestId('cv-bar')).toHaveCount(0);
    await expect(page.locator('[data-creativevault]')).toHaveCount(0);
  });

  test('clicks while picking never reach the page', async ({ page, startPicker }) => {
    await page.evaluate(() => {
      (window as unknown as { clicks: number }).clicks = 0;
      document.addEventListener('click', () => (window as unknown as { clicks: number }).clicks++);
    });
    await startPicker(page);
    await page.locator('.card').first().click({ force: true });
    await expect(page.getByTestId('cv-space-picker')).toBeVisible();
    expect(await page.evaluate(() => (window as unknown as { clicks: number }).clicks)).toBe(0);
    expect(page.url()).toContain('/landing.html');
  });

  test('saves a hover animation with its timing', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.locator('#cta').hover({ force: true });
    // Return chooses the part; the bar then offers Record, Save timing and Cancel.
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar.locator('button')).toHaveText(['Record', 'Save timing', 'Cancel']);
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion ·');
    await motionBar.locator('[data-item="save-timing"]').click();
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    expectValid(item!.save);
    expect(item!.save.kind).toBe('motion');
    expect(item!.save.motion).toMatchObject({
      duration: 240,
      easing: 'cubic-bezier(0.2, 0.8, 0.2, 1)',
      trigger: 'hover',
      properties: expect.arrayContaining(['transform', 'box-shadow']),
    });
  });

  test('saves images and icons from the file itself, sharp', async ({ page, startPicker, library }) => {
    const pick = async (selector: string, key: string) => {
      await startPicker(page);
      await page.keyboard.press(key);
      await page.locator(selector).hover({ force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Brand moodboard');
      await waitSaved(page);
      await page.waitForTimeout(1600);
    };
    await pick('#photo', '4'); // Image, an SVG file
    await pick('#poster', '4'); // Image, a PNG with a srcset
    await pick('#icon-bolt', '4'); // Image mode saves an inline SVG as an icon

    const [image, poster, icon] = readLibrary(library);
    for (const item of [image!, poster!, icon!]) {
      expectValid(item.save);
      expect(item.files).toEqual(expect.arrayContaining(['preview.webp', 'screenshot.png']));
    }
    expect(image!.save).toMatchObject({ kind: 'image', title: 'Mountain lake at dawn', space: 'brand-moodboard', box: { width: 480, height: 320 } });
    // A vector image is drawn at twice its size, not cropped from the screen.
    expect(webpSize(join(image!.dir, 'preview.webp'))).toEqual({ width: 960, height: 640 });
    // The preview comes from the file; screenshot.png is still the page around it, with the box.
    await expectPlaced(page, image!, '#photo');
    await expectPlaced(page, poster!, '#poster');
    await expectPlaced(page, icon!, '#icon-bolt');
    expect(readFileSync(join(image!.dir, 'code/index.html'), 'utf8')).toMatch(/<img[^>]+src="http:\/\/127\.0\.0\.1:\d+\/images\/mountain\.svg"/);

    // Image saves also keep the original file, byte for byte; an icon does not.
    const fixtureFile = (name: string) => readFileSync(join(FIXTURES, 'images', name));
    expect(readFileSync(join(image!.dir, 'image.svg')).equals(fixtureFile('mountain.svg'))).toBe(true);
    expect(image!.save.files.image).toBe('image.svg');
    expect(readFileSync(join(poster!.dir, 'image.png')).equals(fixtureFile('poster-1600.png'))).toBe(true);
    expect(icon!.files.some((f: string) => f.startsWith('image.'))).toBe(false);

    // A raster image keeps the widest file of its srcset, 1600 px, though it shows at 320.
    expect(poster!.save).toMatchObject({ kind: 'image', title: 'Blue poster', box: { width: 320, height: 200 } });
    expect(webpSize(join(poster!.dir, 'preview.webp'))).toEqual({ width: 1600, height: 1000 });

    // An icon is rendered from its SVG, big enough for a card, and saved as a standalone SVG.
    expect(icon!.save).toMatchObject({ kind: 'icon', box: { width: 24, height: 24 } });
    expect(webpSize(join(icon!.dir, 'preview.webp'))).toEqual({ width: 512, height: 512 });
    const svg = readFileSync(join(icon!.dir, 'code/index.html'), 'utf8');
    expect(svg).toMatch(/^<svg[^>]*class="icon"/);
    expect(svg).toContain('xmlns="http://www.w3.org/2000/svg"');
    expect(svg).toContain('stroke: rgb(94, 106, 210)');
  });

  test('captures a part taller than the window whole, in one render', async ({ page, worker, startPicker, library }) => {
    const before = await fullCaptures(worker);
    await startPicker(page);
    await page.locator('#tall h2').hover({ force: true });
    await page.keyboard.press('ArrowUp');
    await page.keyboard.press('Enter');
    await saveTo(page, 'Landing pages');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const box = await page.locator('#tall').boundingBox();
    // 2600 px is more than three windows: Chrome drew it whole through its debugger, and let go.
    const after = await fullCaptures(worker);
    expect(after.captured).toBe(before.captured + 1);
    expect(after.refused).toBe(before.refused);
    const preview = webpSize(join(item!.dir, 'preview.webp'));
    expect(Math.abs(preview.width / preview.height - box!.width / box!.height)).toBeLessThan(0.01);
    expect(item!.save.box.height).toBe(Math.round(box!.height));
    // screenshot.png shows the window at its top; the box reaches past its bottom.
    const { box: placed } = await expectPlaced(page, item!, '#tall');
    expect(placed.y + placed.height).toBeGreaterThan(placed.viewportHeight);
  });

  test('nothing on the page moves while a tall part is captured', async ({ page, server, worker, startPicker, library }) => {
    await page.goto(`${server.origin}/scroll-moves.html`);
    await startPicker(page);
    await page.locator('#moving').hover({ position: { x: 400, y: 400 }, force: true });
    await expect(page.getByTestId('cv-label')).toContainText('800 × 2400');
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    // The part was scrolled through once for what loads on scroll, then put back before the one render.
    expect(await page.evaluate(() => scrollY)).toBe(0);
    const [item] = readLibrary(library);
    const preview = join(item!.dir, 'preview.webp');
    const { width } = webpSize(preview);
    const k = width / 800;
    const [left, right] = await pixels(page, preview, [
      [Math.round(50 * k), Math.round(50 * k)],
      [Math.round(250 * k), Math.round(50 * k)],
    ]);
    expect(isBlue(left!), `strip where it was: ${left}`).toBe(true);
    expect(isWhite(right!), `no strip where scrolling would have moved it: ${right}`).toBe(true);
    expect((await fullCaptures(worker)).captured).toBeGreaterThan(0);
  });

  test('stitches a tall part when another debugger holds the tab, and says nothing', async ({ page, server, worker, startPicker, library }) => {
    await page.goto(`${server.origin}/scroll-moves.html`);
    await holdDebugger(worker, page, true);
    try {
      const before = await fullCaptures(worker);
      await startPicker(page);
      await page.locator('#moving').hover({ position: { x: 400, y: 400 }, force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      const card = await waitSaved(page);
      await expect(card).toContainText('Saved to Inspiration');
      const after = await fullCaptures(worker);
      expect(after.refused).toBe(before.refused + 1);
      expect(after.captured).toBe(before.captured);
      // Stitched: the page scrolled screen by screen, and came back.
      expect(await page.evaluate(() => (window as unknown as { scrolls: number }).scrolls)).toBeGreaterThan(0);
      expect(await page.evaluate(() => scrollY)).toBe(0);
      const [item] = readLibrary(library);
      const preview = webpSize(join(item!.dir, 'preview.webp'));
      expect(Math.abs(preview.width / preview.height - 800 / 2400)).toBeLessThan(0.01);
    } finally {
      await holdDebugger(worker, page, false);
    }
  });

  test('stitches without touching its device size when another client, as DevTools, is on the tab', async ({ page, server, worker, context, startPicker, library }) => {
    await page.goto(`${server.origin}/scroll-moves.html`);
    // Another client holding a device size, as the DevTools device toolbar does.
    const devtools = await context.newCDPSession(page);
    await devtools.send('Emulation.setDeviceMetricsOverride', { width: 1100, height: 700, deviceScaleFactor: 0, mobile: false });
    await expect.poll(() => page.evaluate(() => innerWidth)).toBe(1100);
    await worker.evaluate(() => (globalThis as unknown as { __cvTest: { respectOtherClients(on: boolean): void } }).__cvTest.respectOtherClients(true));
    try {
      const before = await fullCaptures(worker);
      await startPicker(page);
      await page.locator('#moving').hover({ position: { x: 400, y: 300 }, force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      const after = await fullCaptures(worker);
      expect(after.refused).toBe(before.refused + 1);
      expect(after.attached).toBe(before.attached);
      // The other client's device size is still there.
      expect(await page.evaluate(() => [innerWidth, innerHeight])).toEqual([1100, 700]);
      const [item] = readLibrary(library);
      const preview = webpSize(join(item!.dir, 'preview.webp'));
      expect(Math.abs(preview.width / preview.height - 800 / 2400)).toBeLessThan(0.01);
    } finally {
      await worker.evaluate(() => (globalThis as unknown as { __cvTest: { respectOtherClients(on: boolean): void } }).__cvTest.respectOtherClients(false));
      await devtools.send('Emulation.clearDeviceMetricsOverride');
      await devtools.detach();
    }
  });

  for (const zoom of [1.5, 0.9]) {
    test(`captures a tall part whole at ${Math.round(zoom * 100)} % browser zoom`, async ({ page, server, worker, startPicker, library }) => {
      await page.goto(`${server.origin}/scroll-moves.html`);
      await worker.evaluate(
        async ([url, z]) => {
          const tab = (await chrome.tabs.query({})).find((t) => t.url === url)!;
          await chrome.tabs.setZoom(tab.id!, z);
        },
        [page.url(), zoom] as const,
      );
      await expect.poll(() => page.evaluate(() => Math.round(devicePixelRatio * 100))).toBe(Math.round(2 * zoom * 100));
      const before = await fullCaptures(worker);
      await startPicker(page);
      await page.locator('#moving').hover({ position: { x: 400, y: 200 }, force: true });
      await expect(page.getByTestId('cv-label')).toContainText('800 × 2400');
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      expect((await fullCaptures(worker)).captured).toBe(before.captured + 1);
      const [item] = readLibrary(library);
      expect(item!.save.box).toMatchObject({ width: 800, height: 2400 });
      // The whole part, framed right: its shape, the strip at its top left, white beside it, the red foot at its very bottom.
      const preview = join(item!.dir, 'preview.webp');
      const { width, height } = webpSize(preview);
      expect(Math.abs(width / height - 800 / 2400)).toBeLessThan(0.01);
      const k = width / 800;
      const [strip, beside, bottom, above] = await pixels(page, preview, [
        [Math.round(20 * k), Math.round(20 * k)],
        [Math.round(400 * k), Math.round(50 * k)],
        [Math.round(400 * k), height - 3],
        [Math.round(400 * k), height - Math.round(80 * k)],
      ]);
      expect(isBlue(strip!), `strip at the top left: ${strip}`).toBe(true);
      expect(isWhite(beside!), `white beside the strip: ${beside}`).toBe(true);
      expect(isRed(bottom!), `the red foot at the very bottom: ${bottom}`).toBe(true);
      expect(isWhite(above!), `white just above the foot: ${above}`).toBe(true);
    });
  }

  test('Image mode saves a picture and an icon inside a frame the page wrote itself', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/tryit.html`);
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="image"]').click();
    for (const [selector, kind] of [['#pic', 'image'], ['#icon', 'icon']] as const) {
      const box = (await page.frameLocator('#result').locator(selector).boundingBox())!;
      await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 3 });
      // The outline sits on the picture inside the frame.
      const outline = page.getByTestId('cv-highlight');
      await expect.poll(async () => {
        const r = await outline.boundingBox();
        return r ? Math.round(r.width - 8) : 0;
      }).toBe(Math.round(box.width));
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      await expect(page.getByTestId('cv-bar')).toBeVisible();
    }
    const [image, icon] = readLibrary(library);
    expect(image!.save.kind).toBe('image');
    expect(image!.files).toContain('image.png');
    expect(icon!.save.kind).toBe('icon');
    // The box is where the picture shows in the window, frame and all.
    const pic = (await page.frameLocator('#result').locator('#pic').boundingBox())!;
    expect(Math.abs(image!.save.box.x + image!.save.box.scrollX - (pic.x + (await page.evaluate(() => scrollX))))).toBeLessThanOrEqual(1);
    expect(Math.abs(image!.save.box.y + image!.save.box.scrollY - (pic.y + (await page.evaluate(() => scrollY))))).toBeLessThanOrEqual(1);
  });

  test('Area: drag a rectangle, adjust it, and Return saves exactly that area as a section', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="area"]').click();
    await page.mouse.move(100, 150);
    await page.mouse.down();
    await page.mouse.move(400, 260, { steps: 4 });
    await page.mouse.move(620, 300, { steps: 4 });
    await page.mouse.up();
    const label = page.getByTestId('cv-area-label');
    await expect(label).toContainText('Area · 520 × 150');
    // The bottom right handle makes it 20 px bigger each way.
    await page.mouse.move(620, 300);
    await page.mouse.down();
    await page.mouse.move(640, 320, { steps: 3 });
    await page.mouse.up();
    await expect(label).toContainText('Area · 540 × 170');
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    // Area carries on: the next one can be drawn at once.
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('section');
    // The box is the area, and screenshot.png is exactly it, at the device pixel ratio.
    expect(item!.save.box).toMatchObject({ x: 0, y: 0, width: 540, height: 170, scrollX: 100, scrollY: 150, viewportWidth: 540, viewportHeight: 170 });
    expect(pngSize(join(item!.dir, 'screenshot.png'))).toEqual({ width: 1080, height: 340 });
    const preview = webpSize(join(item!.dir, 'preview.webp'));
    expect(Math.abs(preview.width / preview.height - 540 / 170)).toBeLessThan(0.01);
    expect(item!.files).toContain('code/index.html');
    expectValid(item!.save);
  });

  test('Motion: drag an area to choose it, and Cancel keeps nothing', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="motion"]').click();
    await page.mouse.move(120, 160);
    await page.mouse.down();
    await page.mouse.move(420, 360, { steps: 6 });
    await page.mouse.up();
    // An area, not a part: no Save timing.
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar.locator('button')).toHaveText(['Record', 'Cancel']);
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion · 300 × 200');
    await motionBar.locator('[data-item="cancel"]').click();
    await expect(motionBar).toHaveCount(0);
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    expect(readLibrary(library)).toEqual([]);
  });

  test('Area: a drag let go over the capture bar ends there, and the page stops scrolling', async ({ page, server, startPicker }) => {
    await page.goto(`${server.origin}/tall-band.html`);
    await startPicker(page);
    const bar = page.getByTestId('cv-bar');
    await bar.locator('[data-item="area"]').click();
    const box = (await bar.boundingBox())!;
    // The bar's lower edge is in the band where a held drag scrolls the page.
    const release = { x: box.x + box.width / 2, y: box.y + box.height - 3 };
    expect(release.y).toBeGreaterThan((await page.evaluate(() => innerHeight)) - 32);
    await page.mouse.move(60, 40);
    await page.mouse.down();
    await page.mouse.move(release.x, release.y, { steps: 6 });
    await page.mouse.up();
    const label = page.getByTestId('cv-area-label');
    await expect(label).toContainText('Return to save');
    const words = await label.textContent();
    const scrolled = await page.evaluate(() => scrollY);
    // No button held: the rectangle stays put and so does the page.
    await page.mouse.move(300, 200, { steps: 4 });
    await page.waitForTimeout(600);
    expect(await page.evaluate(() => scrollY)).toBe(scrolled);
    await expect(label).toHaveText(words!);
  });

  test('Motion: a drag let go over the capture bar chooses the area drawn', async ({ page, startPicker }) => {
    await startPicker(page);
    const bar = page.getByTestId('cv-bar');
    await bar.locator('[data-item="motion"]').click();
    const box = (await bar.boundingBox())!;
    await page.mouse.move(120, 160);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 6 });
    await page.mouse.up();
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar.locator('button')).toHaveText(['Record', 'Cancel']);
    await expect(page.getByTestId('cv-area-label')).toContainText('Motion ·');
  });

  test('Motion: a mode key in the middle of a drag leaves no frame behind', async ({ page, startPicker }) => {
    await startPicker(page);
    const bar = page.getByTestId('cv-bar');
    await bar.locator('[data-item="motion"]').click();
    await page.mouse.move(120, 160);
    await page.mouse.down();
    await page.mouse.move(420, 360, { steps: 6 });
    await page.keyboard.press('1');
    await page.mouse.up();
    await expect(bar.locator('[data-item="section"]')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByTestId('cv-area-label')).toHaveCount(0);
    await expect(page.getByTestId('cv-area')).toHaveCount(0);
  });

  test('Area: Save on the frame saves the area after Motion framed a part', async ({ page, startPicker, library }) => {
    await startPicker(page);
    const bar = page.getByTestId('cv-bar');
    await bar.locator('[data-item="motion"]').click();
    await page.locator('#cta').hover({ force: true });
    await page.keyboard.press('Enter');
    const motionBar = page.getByTestId('cv-motion-bar');
    await expect(motionBar.locator('button')).toHaveText(['Record', 'Save timing', 'Cancel']);
    await motionBar.locator('[data-item="cancel"]').click();
    await expect(motionBar).toHaveCount(0);
    await bar.locator('[data-item="area"]').click();
    await page.mouse.move(100, 150);
    await page.mouse.down();
    await page.mouse.move(620, 300, { steps: 4 });
    await page.mouse.up();
    await expect(page.getByTestId('cv-area-label')).toContainText('Area · 520 × 150');
    await page.getByTestId('cv-area-save').click();
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    expect(item!.save.kind).toBe('section');
    expect(item!.save.box).toMatchObject({ width: 520, height: 150 });
  });

  test('Area: Esc removes the rectangle, and Esc again ends picking', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.keyboard.press('2');
    await page.mouse.move(80, 120);
    await page.mouse.down();
    await page.mouse.move(300, 260, { steps: 4 });
    await page.mouse.up();
    await expect(page.getByTestId('cv-area')).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(page.getByTestId('cv-area')).toHaveCount(0);
    await expect(page.getByTestId('cv-bar')).toBeVisible();
    // A click without a drag draws nothing.
    await page.mouse.click(200, 200);
    await expect(page.getByTestId('cv-area')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(page.getByTestId('cv-bar')).toHaveCount(0);
    expect(readLibrary(library)).toEqual([]);
  });

  test('Area: a drag held at the bottom edge scrolls the page, and the tall area is saved whole', async ({ page, server, worker, startPicker, library }) => {
    await page.goto(`${server.origin}/tall-band.html`);
    const before = await fullCaptures(worker);
    await startPicker(page);
    await page.getByTestId('cv-bar').locator('[data-item="area"]').click();
    const height = await page.evaluate(() => innerHeight);
    await page.mouse.move(60, 40);
    await page.mouse.down();
    await page.mouse.move(700, height - 4, { steps: 6 });
    // Held at the edge: the page scrolls and the area grows with it.
    await expect.poll(() => page.evaluate(() => scrollY), { timeout: 10000 }).toBeGreaterThan(height);
    await page.mouse.move(700, height - 200, { steps: 3 });
    await page.mouse.up();
    // The area's top is far above the window now, yet its label with Save is fully in sight.
    const save = page.getByTestId('cv-area-save');
    await expect(page.getByTestId('cv-area-label')).toBeInViewport({ ratio: 1 });
    await expect(save).toBeVisible();
    await save.click();
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    expect(item!.save.box.height).toBeGreaterThan(height);
    expect(item!.save.box.width).toBe(640);
    expect(pngSize(join(item!.dir, 'screenshot.png'))).toEqual({ width: 1280, height: item!.save.box.height * 2 });
    expect((await fullCaptures(worker)).captured).toBe(before.captured + 1);
  });

  for (const path of ['one render', 'stitched'] as const) {
    test(`Area taller than the window (${path}): a sticky table head inside it is drawn once where it sits, and the site bar and fixed button are left out`, async ({ page, server, worker, startPicker, library }) => {
      await page.goto(`${server.origin}/sticky-head.html`);
      // Another client on the tab: Chrome will not lend the debugger, so the area is stitched.
      if (path === 'stitched') await holdDebugger(worker, page, true);
      await startPicker(page);
      await page.keyboard.press('2');
      const height = await page.evaluate(() => innerHeight);
      // From just above the table, down past the window's bottom edge.
      await page.mouse.move(100, 220);
      await page.mouse.down();
      await page.mouse.move(700, height - 4, { steps: 6 });
      await expect.poll(() => page.evaluate(() => scrollY), { timeout: 10000 }).toBeGreaterThan(height);
      await page.mouse.move(700, height - 200, { steps: 3 });
      await page.mouse.up();
      await page.getByTestId('cv-area-save').click();
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      const [item] = readLibrary(library);
      const box = item!.save.box!;
      expect(box.height).toBeGreaterThan(height);
      const preview = join(item!.dir, 'preview.webp');
      const { width: w, height: h } = webpSize(preview);
      const scale = w / box.width;
      // The area starts 20 px above the table: the head is red near its top, where it sits with the page at the area, not a blank gap.
      const [above, head, body, low, corner] = await pixels(page, preview, [
        [Math.round(300 * scale), Math.round(10 * scale)],
        [Math.round(300 * scale), Math.round(60 * scale)],
        [Math.round(300 * scale), Math.round(200 * scale)],
        [Math.round(300 * scale), h - Math.round(30 * scale)],
        [w - Math.round(20 * scale), h - Math.round(20 * scale)],
      ]);
      expect(isWhite(above!)).toBe(true);
      expect(isRed(head!)).toBe(true);
      // Once only: green below it, and no site bar or chat button anywhere down the area.
      expect(isRed(body!) || isBlue(body!)).toBe(false);
      expect(isRed(low!) || isBlue(low!)).toBe(false);
      expect(isBlue(corner!)).toBe(false);
      // The page is as it was.
      for (const id of ['site', 'head', 'chat']) expect(await page.evaluate((id) => document.getElementById(id)!.getAttribute('style'), id)).toBeNull();
      if (path === 'stitched') await holdDebugger(worker, page, false);
    });
  }

  for (const path of ['one render', 'stitched'] as const) {
    test(`Area taller than the window (${path}): a bottom sticky bar inside it is drawn once at its place, not over the form`, async ({ page, server, worker, startPicker, library }) => {
      await page.goto(`${server.origin}/sticky-foot.html`);
      if (path === 'stitched') await holdDebugger(worker, page, true);
      await startPicker(page);
      await page.keyboard.press('2');
      const height = await page.evaluate(() => innerHeight);
      // From near the form's top, down until the area holds the whole form (it ends at 1400).
      await page.mouse.move(100, 20);
      await page.mouse.down();
      await page.mouse.move(700, height - 4, { steps: 6 });
      await expect.poll(() => page.evaluate(() => scrollY), { timeout: 15000 }).toBeGreaterThan(Math.max(height, 1700 - height));
      await page.mouse.move(700, height - 200, { steps: 3 });
      await page.mouse.up();
      await page.getByTestId('cv-area-save').click();
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      const [item] = readLibrary(library);
      const box = item!.save.box!;
      expect(box.height).toBeGreaterThan(1400);
      const preview = join(item!.dir, 'preview.webp');
      const { width: w } = webpSize(preview);
      const scale = w / box.width;
      // The area starts at 20: the bar's place is 1360 to 1400, so 1340 to 1380 in the picture.
      const [firstBottom, place] = await pixels(page, preview, [
        [Math.round(300 * scale), Math.round((height - 20) * scale)],
        [Math.round(300 * scale), Math.round(1360 * scale)],
      ]);
      expect(isRed(firstBottom!)).toBe(false);
      expect(isRed(place!)).toBe(true);
      expect(await page.evaluate(() => document.getElementById('send')!.getAttribute('style'))).toBeNull();
      if (path === 'stitched') await holdDebugger(worker, page, false);
    });
  }

  test('captures a tall part that does not start at the left edge', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/fixed-header.html`);
    await page.locator('#side').scrollIntoViewIfNeeded();
    await startPicker(page);
    await page.locator('#side').hover({ position: { x: 40, y: 120 }, force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    // It used to stop at once with "You switched tabs": the clip's left edge was read as the tab left flag.
    await waitSaved(page);
    const [item] = readLibrary(library);
    const preview = webpSize(join(item!.dir, 'preview.webp'));
    expect(Math.abs(preview.width / preview.height - 600 / 2000)).toBeLessThan(0.01);
    const { box } = await expectPlaced(page, item!, '#side');
    expect(box.x).toBe(120);
  });

  test('a fixed site header never covers the saved part', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/fixed-header.html`);
    for (const id of ['short', 'tall']) {
      await startPicker(page);
      await page.locator(`#${id}`).hover({ position: { x: 40, y: 120 }, force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      await expect(page.locator('#nav')).toBeVisible();
    }
    const items = readLibrary(library).sort((a, b) => a.save.box.height - b.save.box.height);
    const pixel = (file: string, x: number, y: number) =>
      page.evaluate(
        async ({ data, type, x, y }) => {
          const img = new Image();
          img.src = `data:${type};base64,${data}`;
          await img.decode();
          const canvas = document.createElement('canvas');
          canvas.width = img.width;
          canvas.height = img.height;
          const ctx = canvas.getContext('2d')!;
          ctx.drawImage(img, 0, 0);
          return [...ctx.getImageData(x, y, 1, 1).data.slice(0, 3)];
        },
        { data: readFileSync(file).toString('base64'), type: file.endsWith('.webp') ? 'image/webp' : 'image/png', x, y },
      );
    const near = (got: number[], want: readonly number[]) => got.every((v, i) => Math.abs(v - want[i]!) <= 6);
    for (const [item, rgb, id] of [
      [items[0]!, [0, 0, 255], '#short'],
      [items[1]!, [0, 160, 0], '#tall'],
    ] as const) {
      // The preview's top left pixel is the section's own colour, not the red header.
      expect(near(await pixel(join(item.dir, 'preview.webp'), 10, 10), rgb), `${id} preview`).toBe(true);
      // screenshot.png is the page as it looked: the header is there, over the top of the window.
      const { box, dpr } = await expectPlaced(page, item, id);
      // Mid header, away from its "Site" text.
      expect(near(await pixel(join(item.dir, 'screenshot.png'), Math.round((box.viewportWidth / 2) * dpr), Math.round(40 * dpr)), [255, 0, 0]), `${id} screenshot header`).toBe(true);
      // Under the box, below the header, the section itself.
      const below = Math.max(box.y, 64) + 40;
      expect(near(await pixel(join(item.dir, 'screenshot.png'), Math.round((box.x + 20) * dpr), Math.round(below * dpr)), rgb), `${id} screenshot part`).toBe(true);
    }
  });

  test('crops a part to its border box and shadow, centred, with clear rounded corners', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/cards.html`);
    for (const id of ['shadowed', 'rounded', 'edge', 'big']) {
      await startPicker(page);
      await page.locator(`#${id}`).hover({ force: true });
      await page.keyboard.press('Enter');
      await saveTo(page, 'Inspiration');
      await waitSaved(page);
      await page.waitForTimeout(1600);
    }
    const [shadowed, rounded, edge, big] = readLibrary(library);
    // 300 by 160, plus the shadow: 12 left and right, 16 above and below (the larger of 8 and 16). At 2x.
    expect(webpSize(join(shadowed!.dir, 'preview.webp'))).toEqual({ width: 648, height: 384 });
    expect(webpSize(join(rounded!.dir, 'preview.webp'))).toEqual({ width: 600, height: 320 });
    // screenshot.png is the page they sit on, each placed by its box.
    for (const [item, id] of [
      [shadowed!, '#shadowed'],
      [rounded!, '#rounded'],
      [edge!, '#edge'],
      [big!, '#big'],
    ] as const)
      await expectPlaced(page, item, id);

    /** Pixels at points, and the box of pixels close to a colour, in a PNG or WebP from the library. */
    const inspect = async (file: string, points: [number, number][], rgb?: [number, number, number]) => {
      const data = readFileSync(file).toString('base64');
      const type = file.endsWith('.webp') ? 'image/webp' : 'image/png';
      return page.evaluate(
        async ({ data, type, points, rgb }) => {
          const img = new Image();
          img.src = `data:${type};base64,${data}`;
          await img.decode();
          const canvas = document.createElement('canvas');
          canvas.width = img.width;
          canvas.height = img.height;
          const ctx = canvas.getContext('2d')!;
          ctx.drawImage(img, 0, 0);
          const px = ctx.getImageData(0, 0, img.width, img.height).data;
          let box = null as null | { left: number; top: number; right: number; bottom: number };
          if (rgb) {
            for (let y = 0; y < img.height; y++) {
              for (let x = 0; x < img.width; x++) {
                const k = (y * img.width + x) * 4;
                if (Math.abs(px[k]! - rgb[0]) + Math.abs(px[k + 1]! - rgb[1]) + Math.abs(px[k + 2]! - rgb[2]) > 12) continue;
                box = box ? { left: Math.min(box.left, x), top: Math.min(box.top, y), right: Math.max(box.right, x), bottom: Math.max(box.bottom, y) } : { left: x, top: y, right: x, bottom: y };
              }
            }
          }
          const margins = box && { left: box.left, right: img.width - 1 - box.right, top: box.top, bottom: img.height - 1 - box.bottom };
          return { width: img.width, height: img.height, margins, at: points.map(([x, y]) => [...ctx.getImageData(x, y, 1, 1).data]) };
        },
        { data, type, points, rgb },
      );
    };
    // No yellow page in the corners of the rounded part: they are transparent.
    const corners = await inspect(join(rounded!.dir, 'preview.webp'), [
      [2, 2],
      [300, 160],
    ]);
    expect(corners.at[0]![3]).toBe(0);
    // WebP is lossy: blue within a few levels, fully opaque.
    expect(corners.at[1]!.map((v, i) => Math.abs(v - [0, 0, 255, 255][i]!) <= 6)).toEqual([true, true, true, true]);

    // Centred: the same margin left and right, and above and below.
    for (const [item, rgb] of [
      [edge!, [255, 0, 128]],
      [big!, [0, 160, 0]],
      [shadowed!, [255, 255, 255]],
    ] as const) {
      const { margins } = await inspect(join(item.dir, 'preview.webp'), [], [...rgb]);
      expect(margins, item.save.title).not.toBeNull();
      expect(Math.abs(margins!.left - margins!.right), `${item.save.title} left and right`).toBeLessThanOrEqual(2);
      expect(Math.abs(margins!.top - margins!.bottom), `${item.save.title} top and bottom`).toBeLessThanOrEqual(2);
    }
    // 8 px from the right edge of the window: 8 px kept on each side, not 30 on the left only.
    const edgeLook = await inspect(join(edge!.dir, 'preview.webp'), [], [255, 0, 128]);
    expect(edgeLook.margins!.left).toBeLessThanOrEqual(18);
    // 0 40px 60px: 100 px above and below at 1x, so 200 at 2x.
    expect(webpSize(join(big!.dir, 'preview.webp'))).toEqual({ width: 840, height: 720 });

    // The site icon: apple-touch-icon first, as a 128 px PNG, its name in source.favicon.
    for (const item of [shadowed!, rounded!, edge!, big!]) {
      expect(item.files).toContain('favicon.png');
      expect(item.save.source.favicon).toBe('favicon.png');
    }
    expect(pngSize(join(big!.dir, 'favicon.png'))).toEqual({ width: 128, height: 128 });
    const icon = await inspect(join(big!.dir, 'favicon.png'), [
      [64, 4],
      [20, 64],
      [100, 64],
    ]);
    // The 1600 by 1000 poster, whole and centred: clear above, its two halves across the middle.
    expect(icon.at[0]![3]).toBe(0);
    expect(icon.at[1]!.slice(0, 3)).toEqual([30, 90, 200]);
    expect(icon.at[2]!.slice(0, 3)).toEqual([225, 165, 55]);
  });

  test('picks an image under a transparent link', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/cards.html`);
    await startPicker(page);
    await page.keyboard.press('4'); // Image (key 3 is Motion since Area came second)
    await page.locator('#covered-img').hover({ force: true });
    await expect(page.getByTestId('cv-label')).toContainText('Image · 320 × 200');
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    expect(item!.save).toMatchObject({ kind: 'image', title: 'Covered poster' });
    expect(webpSize(join(item!.dir, 'preview.webp'))).toEqual({ width: 800, height: 500 });
    await expectPlaced(page, item!, '#covered-img');
  });

  test('Save to still takes the keys when the page pulls focus back', async ({ page, server, useBar, library }) => {
    await page.goto(`${server.origin}/trap.html`);
    await useBar(page, 'link');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option').first()).toBeVisible();
    // The page's focus trap has the focus, not our field.
    await expect.poll(() => page.evaluate(() => document.activeElement?.id)).toBe('trap');
    await page.keyboard.type('Bran');
    await expect(picker.getByRole('option')).toHaveCount(1);
    await page.keyboard.press('Enter');
    await waitSaved(page);
    expect(readLibrary(library)[0]!.save.space).toBe('brand-moodboard');
  });

  test('the Found panel is a modal dialog that keeps Tab inside', async ({ page, useBar }) => {
    await useBar(page, 'found');
    const panel = page.getByTestId('cv-found');
    await expect(panel).toHaveAttribute('aria-modal', 'true');
    await expect(page.getByTestId('cv-found-save')).toBeEnabled();
    // The site icon is our own picture, fetched without the site's cookies, never the site's address.
    await expect(panel.locator('img.cv-favicon')).toHaveAttribute('src', /^data:image\/png;base64,/);
    const inside = () =>
      page.evaluate(() => {
        const host = document.querySelector('[data-creativevault]');
        return Boolean(host?.shadowRoot?.activeElement?.closest('[data-testid="cv-found"]'));
      });
    for (let i = 0; i < 30; i++) {
      await page.keyboard.press(i % 7 === 6 ? 'Shift+Tab' : 'Tab');
      expect(await inside(), `after ${i + 1} presses`).toBe(true);
    }
    await page.keyboard.press('Escape');
    await expect(panel).toHaveCount(0);
  });

  test('saves the fonts and colours found on the page', async ({ page, server, useBar, library }) => {
    await useBar(page, 'found');
    const panel = page.getByTestId('cv-found');
    await expect(panel).toContainText('Found on 127.0.0.1');
    const save = page.getByTestId('cv-found-save');
    await expect(save).toBeEnabled();
    await expect(save).toHaveText(/^Save \d+ fonts? and \d+ colours?$/);
    // Turn off the first font with the keyboard.
    await panel.locator('.cv-font-row').first().focus();
    await page.keyboard.press('Space');
    await expect(panel.locator('.cv-font-row').first()).toHaveAttribute('aria-checked', 'false');
    await save.click();
    await waitSaved(page);

    const items = readLibrary(library);
    expect(items.map((i) => i.save.kind).sort()).toEqual(['colours', 'font']);
    for (const i of items) expectValid(i.save);
    expect(items.find((i) => i.save.kind === 'colours')!.files).toEqual(['favicon.png', 'save.json']);
    const fonts = items.find((i) => i.save.kind === 'font')!.save;
    expect(fonts.title).toBe('Fonts from 127.0.0.1');
    const colours = items.find((i) => i.save.kind === 'colours')!.save;
    expect(colours.colours.map((c: { hex: string }) => c.hex)).toEqual(expect.arrayContaining(['#FFFFFF', '#5E6AD2']));
    expect(server.origin).toContain('127.0.0.1');
    // No screenshot: the app draws these cards from the data, so every field is there.
    for (const c of colours.colours) {
      expect(c).toEqual({ name: expect.any(String), hex: expect.stringMatching(/^#[0-9A-F]{6}$/), role: expect.any(String), coverage: expect.any(Number) });
      expect(c.name.length).toBeGreaterThan(0);
    }
    expect(fonts.fonts.length).toBeGreaterThan(0);
    // The font file the page serves through @font-face goes with the save, byte for byte.
    const fontItem = items.find((i) => i.save.kind === 'font')!;
    expect(fontItem.files).toContain('fonts/NorthwindDisplay-Bold.woff2');
    expect(fontItem.save.files.fonts).toEqual(['fonts/NorthwindDisplay-Bold.woff2']);
    expect(
      readFileSync(join(fontItem.dir, 'fonts', 'NorthwindDisplay-Bold.woff2')).equals(readFileSync(join(FIXTURES, 'fonts', 'northwind-display-700.woff2'))),
    ).toBe(true);
    for (const f of fonts.fonts) {
      expect(f).toEqual({ family: expect.any(String), weights: expect.any(Array), usage: expect.any(String) });
      expect(f.weights.length).toBeGreaterThan(0);
      expect(f.weights.every((w: number) => Number.isInteger(w) && w >= 100 && w <= 1000)).toBe(true);
    }
  });

  test('saves the link and the whole page from the bar', async ({ page, useBar, library }) => {
    for (const action of ['link', 'page']) {
      await useBar(page, action as 'link' | 'page');
      await saveTo(page, 'Landing pages');
      await waitSaved(page);
      // The page works again as soon as it says Saved to: no shield left over it.
      const top = await page.evaluate(() => document.elementFromPoint(innerWidth / 2, innerHeight / 2)?.hasAttribute('data-creativevault') ?? false);
      expect(top).toBe(false);
    }
    const [link, whole] = readLibrary(library);
    expectValid(link!.save);
    expectValid(whole!.save);
    expect(link!.save).toMatchObject({ kind: 'link', title: 'Northwind, plan and build products', files: { preview: 'preview.webp' } });
    expect(link!.files).toEqual(['favicon.png', 'preview.webp', 'save.json']);
    expect(whole!.save.kind).toBe('page');
    const html = readFileSync(join(whole!.dir, 'code/index.html'), 'utf8');
    expect(html).toMatch(/^<!doctype html>\n<html/);
    expect(html).toContain('<link rel="stylesheet" href="styles.css">');
    expect(html).not.toMatch(/<script|data-creativevault|secret-token|hidden-secret|person@example\.com/);
    const png = pngSize(join(whole!.dir, 'screenshot.png'));
    expect(png.height).toBeGreaterThan(png.width);
    // The whole page in screenshot.png, its first screen in the preview, at most 2400 px wide.
    const view = await page.evaluate(() => ({ w: innerWidth, h: innerHeight }));
    const preview = webpSize(join(whole!.dir, 'preview.webp'));
    expect(Math.max(preview.width, preview.height)).toBeLessThanOrEqual(2400);
    expect(Math.abs(preview.width / preview.height - view.w / view.h)).toBeLessThan(0.02);
    // A link shows the picture the site chose for sharing (og:image), whole, not a screenshot.
    expect(webpSize(join(link!.dir, 'preview.webp'))).toEqual({ width: 1600, height: 1000 });
  });

  test('shows why a save failed and saves on Try again', async ({ page, startPicker, library }) => {
    lockSpace(library, 'inspiration', true);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    const card = page.getByTestId('cv-progress');
    await expect(card).toHaveAttribute('data-state', 'error');
    await expect(card).toContainText('Couldn’t save to your library');
    expect(readLibrary(library)).toEqual([]);
    lockSpace(library, 'inspiration', false);
    await card.getByRole('button', { name: 'Try again' }).click();
    await waitSaved(page);
    expect(readLibrary(library)).toHaveLength(1);
    // Try again resends the same id, which the app uses as an idempotency key.
    // Only the mock keeps a log of what it received.
    if (realHost) return;
    const sent = savesSent(library);
    expect(sent.map((s) => s.code)).toEqual(['write_failed', null]);
    expect(new Set(sent.map((s) => s.id)).size).toBe(1);
  });

  test('Escape closes the card of a failed save', async ({ page, startPicker, library }) => {
    lockSpace(library, 'inspiration', true);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await expect(page.getByTestId('cv-progress')).toHaveAttribute('data-state', 'error');
    // Its button has the focus, with no ring until a key is pressed.
    const focused = page.getByTestId('cv-progress').locator('button:focus');
    await expect(focused).toHaveText('Try again');
    await expect(focused).toHaveCSS('outline-style', 'none');
    await page.keyboard.press('Shift');
    await expect(focused).not.toHaveCSS('outline-style', 'none');
    await page.keyboard.press('Escape');
    await expect(page.locator('[data-creativevault]')).toHaveCount(0);
    lockSpace(library, 'inspiration', false);
  });

  test('picks another space when the space is gone, and keeps the save id', async ({ page, startPicker, library }) => {
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    const picker = page.getByTestId('cv-space-picker');
    await expect(picker.getByRole('option')).toHaveCount(3);
    // The space goes away while the picker is open, as if deleted in the app.
    rmSync(join(library, 'spaces', 'inspiration'), { recursive: true });
    await saveTo(page, 'Inspiration');
    // No dead end Try again: the picker comes back with fresh spaces.
    await expect(picker.getByRole('option')).toHaveCount(2);
    await saveTo(page, 'Brand moodboard');
    await waitSaved(page);
    const items = readLibrary(library);
    expect(items).toHaveLength(1);
    expect(items[0]!.save.space).toBe('brand-moodboard');
    if (realHost) return;
    const sent = savesSent(library);
    expect(sent.map((s) => [s.space, s.code])).toEqual([
      ['inspiration', 'no_space'],
      ['brand-moodboard', null],
    ]);
    expect(sent[0]!.id).toBe(sent[1]!.id);
  });

  test('an older app that still answers trial_ended gets the general words and Try again, never a buy step', async ({ page, startPicker, library, failSaves }) => {
    test.skip(realHost, 'Only the mock can be told to answer with an old error code.');
    failSaves('trial_ended');
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    const card = page.getByTestId('cv-progress');
    await expect(card).toHaveAttribute('data-state', 'error');
    await expect(card).toContainText('Couldn’t save');
    await expect(card).not.toContainText(/free saves?|unlock|licen[cs]e|\bbuy\b|purchase|€/i);
    expect(readLibrary(library)).toEqual([]);
    failSaves(null);
    await card.getByRole('button', { name: 'Try again' }).click();
    await waitSaved(page);
    expect(readLibrary(library)).toHaveLength(1);
  });

  test('Open on the receipt asks the app to show the save', async ({ page, startPicker, library }) => {
    test.skip(realHost, 'The mock host records what it was asked to open.');
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    const card = await waitSaved(page);
    await card.getByTestId('cv-open').click();
    const [item] = readLibrary(library);
    await expect
      .poll(() => (existsSync(join(library, '.mock', 'opened.jsonl')) ? readFileSync(join(library, '.mock', 'opened.jsonl'), 'utf8') : ''))
      .toContain(`creativevault://save/${item!.save.id}`);
  });

  test.describe('our UI during the screenshots of a save', () => {
    // One space: a pick saves at once, so a second pick saves while the first receipt is on screen.
    test.use({ spaces: 'Inspiration:blue' });

    type Frame = { state: string | null; shooting: boolean; visible?: boolean; inWindow?: boolean; rect?: { x: number; y: number; width: number; height: number } };

    /** Notes, every frame, whether the save card is on screen and where, and whether a capture is under way. */
    const watchCard = (page: Page) =>
      page.evaluate(() => {
        const w = window as unknown as { __frames: unknown[]; __stop?: boolean };
        w.__frames = [];
        w.__stop = false;
        const tick = () => {
          const root = document.querySelector('[data-creativevault]')?.shadowRoot;
          const card = root?.querySelector<HTMLElement>('[data-testid="cv-progress"]');
          const layer = root?.querySelector<HTMLElement>('.cv-layer');
          const shooting = Boolean(layer?.hasAttribute('data-shooting'));
          if (card && layer) {
            const r = card.getBoundingClientRect();
            w.__frames.push({
              state: card.getAttribute('data-state'),
              shooting,
              visible: card.checkVisibility({ visibilityProperty: true, checkVisibilityCSS: true } as CheckVisibilityOptions) && getComputedStyle(layer).opacity !== '0',
              inWindow: r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight,
              rect: { x: r.left, y: r.top, width: r.width, height: r.height },
            });
          } else w.__frames.push({ state: null, shooting });
          if (!w.__stop) requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
      });

    /** The frames from the start of the watch until the save's receipt is on screen. */
    async function framesUntilSaved(page: Page): Promise<Frame[]> {
      await page.waitForFunction(() => {
        const frames = (window as unknown as { __frames: Frame[] }).__frames;
        const first = frames.findIndex((f) => f.state === 'saving');
        return first >= 0 && frames.slice(first).some((f) => f.state === 'saved');
      });
      const frames = await page.evaluate(() => {
        const w = window as unknown as { __frames: Frame[]; __stop?: boolean };
        w.__stop = true;
        return w.__frames;
      });
      const first = frames.findIndex((f) => f.state === 'saving');
      return frames.slice(0, frames.findIndex((f, i) => i > first && f.state === 'saved'));
    }

    /** Saves the part twice; the frames of the second save, which starts with the first receipt on screen. */
    async function saveTwice(page: Page, library: string, selector: string, at = { x: 60, y: 300 }): Promise<Frame[]> {
      await page.locator(selector).hover({ position: at, force: true });
      await page.keyboard.press('Enter');
      await waitSaved(page);
      await watchCard(page);
      await page.locator(selector).hover({ position: { x: at.x + 20, y: at.y + 20 }, force: true });
      await page.keyboard.press('Enter');
      await expect.poll(() => readLibrary(library).length, { timeout: 20000 }).toBe(2);
      return framesUntilSaved(page);
    }

    /**
     * The save card never blinks: once on screen it is there, whole and in the window, in every
     * frame until the receipt. The captures ran in the save, before the card came, as each of
     * them would have had it to hide. Returns where the card sat.
     */
    function expectNoBlink(frames: Frame[]) {
      const shown = frames.slice(frames.findIndex((f) => f.state === 'saving'));
      expect(shown.length).toBeGreaterThan(5);
      expect(shown.filter((f) => !f.visible || !f.inWindow)).toEqual([]);
      expect(frames.some((f) => f.shooting), 'the captures ran during the save').toBe(true);
      expect(shown.filter((f) => f.shooting), 'no capture while the card is on screen').toEqual([]);
      return shown.at(-1)!.rect!;
    }

    /** RGB at points (CSS pixels) of a picture in the library, and how many of its pixels are far from a colour. */
    const look = (page: Page, file: string, points: [number, number][], scale: number, rgb: number[]) =>
      page.evaluate(
        async ({ data, type, points, scale, rgb }) => {
          const img = new Image();
          img.src = `data:${type};base64,${data}`;
          await img.decode();
          const canvas = document.createElement('canvas');
          canvas.width = img.width;
          canvas.height = img.height;
          const ctx = canvas.getContext('2d')!;
          ctx.drawImage(img, 0, 0);
          const px = ctx.getImageData(0, 0, img.width, img.height).data;
          let far = 0;
          for (let k = 0; k < px.length; k += 4) if (Math.abs(px[k]! - rgb[0]!) + Math.abs(px[k + 1]! - rgb[1]!) + Math.abs(px[k + 2]! - rgb[2]!) > 60) far++;
          return { far, at: points.map(([x, y]) => [...ctx.getImageData(Math.round(x * scale), Math.round(y * scale), 1, 1).data.slice(0, 3)]) };
        },
        { data: readFileSync(file).toString('base64'), type: file.endsWith('.webp') ? 'image/webp' : 'image/png', points, scale, rgb },
      );
    const near = (got: number[], want: number[]) => got.every((v, i) => Math.abs(v - want[i]!) <= 8);
    /** Points inside a rectangle, at its edges and corners (2 px in) and across it. */
    const inside = (r: { x: number; y: number; width: number; height: number }): [number, number][] =>
      [2, 0.25, 0.5, 0.75, -2].flatMap((fx) =>
        [2, 0.25, 0.5, 0.75, -2].map((fy) => {
          const x = fx === 2 ? r.x + 2 : fx === -2 ? r.x + r.width - 2 : r.x + r.width * fx;
          const y = fy === 2 ? r.y + 2 : fy === -2 ? r.y + r.height - 2 : r.y + r.height * fy;
          return [x, y] as [number, number];
        }),
      );

    /** screenshot.png has the page, in this colour, where the card sat: no card, no receipt of the first save. */
    async function expectPageUnderCard(page: Page, file: string, card: Frame['rect'] & object, dpr: number, rgb: number[]) {
      const shot = await look(page, file, inside(card), dpr, rgb);
      for (const [i, got] of shot.at.entries()) expect(near(got, rgb), `screenshot.png under the card, point ${i}: ${got}`).toBe(true);
    }

    test('a part away from the card: the card never blinks, and is in no picture', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/card-room.html`);
      await startPicker(page);
      const card = expectNoBlink(await saveTwice(page, library, '#away', { x: 40, y: 120 }));
      const item = readLibrary(library)[1]!;
      const { dpr } = await expectPlaced(page, item, '#away');
      // Where it sat, over the green part at the window's corner: screenshot.png has the page there.
      await expectPageUnderCard(page, join(item.dir, 'screenshot.png'), card, dpr, [0, 160, 0]);
      expect((await look(page, join(item.dir, 'preview.webp'), [], 1, [0, 0, 255])).far, 'preview.webp is the part alone').toBe(0);
    });

    test('a part under the card: the card never blinks, and is in no picture', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/card-room.html`);
      await startPicker(page);
      const card = expectNoBlink(await saveTwice(page, library, '#under', { x: 40, y: 120 }));
      const under = (await page.locator('#under').boundingBox())!;
      expect(card.x >= under.x && card.y >= under.y, 'the card sits over the part').toBe(true);
      const item = readLibrary(library)[1]!;
      const { dpr } = await expectPlaced(page, item, '#under');
      expect((await look(page, join(item.dir, 'preview.webp'), [], 1, [0, 160, 0])).far, 'preview.webp has no card in it').toBe(0);
      await expectPageUnderCard(page, join(item.dir, 'screenshot.png'), card, dpr, [0, 160, 0]);
    });

    test('a part as wide as the window under a fixed header: the card never blinks, and is in no picture', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/card-header.html`);
      await startPicker(page);
      const card = expectNoBlink(await saveTwice(page, library, '#wide'));
      const item = readLibrary(library)[1]!;
      const { dpr } = await expectPlaced(page, item, '#wide');
      // The preview without the header; screenshot.png as the page was, header and all.
      expect((await look(page, join(item.dir, 'preview.webp'), [], 1, [0, 0, 255])).far, 'preview.webp is the part alone').toBe(0);
      expect((await look(page, join(item.dir, 'screenshot.png'), [[600, 20]], dpr, [20, 20, 20])).at[0], 'the header is in screenshot.png').toEqual([20, 20, 20]);
      await expectPageUnderCard(page, join(item.dir, 'screenshot.png'), card, dpr, [0, 0, 255]);
    });

    test('a part taller and as wide as the window, drawn through the debugger: the card never blinks, and is in no picture', async ({ page, server, worker, startPicker, library }) => {
      await page.goto(`${server.origin}/card-tall.html`);
      const before = await fullCaptures(worker);
      await startPicker(page);
      const card = expectNoBlink(await saveTwice(page, library, '#band'));
      expect((await fullCaptures(worker)).captured).toBe(before.captured + 2);
      const item = readLibrary(library)[1]!;
      const { dpr } = await expectPlaced(page, item, '#band');
      expect((await look(page, join(item.dir, 'preview.webp'), [], 1, [0, 160, 0])).far, 'preview.webp is the band alone').toBe(0);
      await expectPageUnderCard(page, join(item.dir, 'screenshot.png'), card, dpr, [0, 160, 0]);
    });

    test('a picture under the card, in Image mode: the card never blinks, and is in no picture', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/card-image.html`);
      await startPicker(page);
      await page.keyboard.press('4');
      const card = expectNoBlink(await saveTwice(page, library, '#picture', { x: 120, y: 120 }));
      const item = readLibrary(library)[1]!;
      expect(item.save.kind).toBe('image');
      const { dpr } = await expectPlaced(page, item, '#picture');
      await expectPageUnderCard(page, join(item.dir, 'screenshot.png'), card, dpr, [0, 160, 0]);
    });

    test('the whole page: the card comes once the page is stitched, and never blinks', async ({ page, server, useBar, library }) => {
      await page.goto(`${server.origin}/card-tall.html`);
      await useBar(page, 'page');
      await watchCard(page);
      await expect.poll(() => readLibrary(library).length, { timeout: 30000 }).toBe(1);
      expectNoBlink(await framesUntilSaved(page));
    });
  });

  test.describe('with one space', () => {
    test.use({ spaces: 'Inspiration:blue' });

    test('a pick saves at once; Shift opens Save to, already filled', async ({ page, startPicker, library }) => {
      await startPicker(page);
      await page.locator('#hero h1').hover({ force: true });
      await page.keyboard.press('Enter');
      await waitSaved(page);
      await expect(page.getByTestId('cv-space-picker')).toHaveCount(0);
      expect(readLibrary(library)).toHaveLength(1);
      // Shift asks where: the spaces are there at once, never a loading row.
      await page.locator('#features').hover({ force: true });
      await page.keyboard.press('Shift+Enter');
      const picker = page.getByTestId('cv-space-picker');
      await expect(picker.getByRole('option')).toHaveText([/Inspiration/]);
      await expect(picker).not.toContainText('Loading');
    });

    test('Area: Return with the button still held ends the drag, and the page stops scrolling', async ({ page, server, startPicker, library }) => {
      await page.goto(`${server.origin}/tall-band.html`);
      await startPicker(page);
      await page.getByTestId('cv-bar').locator('[data-item="area"]').click();
      const height = await page.evaluate(() => innerHeight);
      await page.mouse.move(60, 40);
      await page.mouse.down();
      await page.mouse.move(700, height - 4, { steps: 6 });
      await expect.poll(() => page.evaluate(() => scrollY), { timeout: 10000 }).toBeGreaterThan(0);
      // One space: Return saves at once while the button is still down.
      await page.keyboard.press('Enter');
      const scrolled = await page.evaluate(() => scrollY);
      await waitSaved(page);
      await page.mouse.up();
      await page.waitForTimeout(600);
      expect(await page.evaluate(() => scrollY)).toBe(scrolled);
      expect(readLibrary(library)).toHaveLength(1);
      expect(readLibrary(library)[0]!.save.kind).toBe('section');
    });
  });

  test('reads computed styles when the page CSS is on another origin', async ({ page, server, startPicker, library }) => {
    await page.goto(`${server.origin}/cross-origin.html`);
    await startPicker(page);
    await page.locator('#hero h1').hover({ force: true });
    await page.keyboard.press('ArrowUp');
    await page.keyboard.press('Enter');
    await saveTo(page, 'Inspiration');
    await waitSaved(page);
    const [item] = readLibrary(library);
    const css = readFileSync(join(item!.dir, 'code/styles.css'), 'utf8');
    expect(css).toMatch(/mode: computed|computed/i);
    expect(css).toMatch(/font-size: 56px/);
    // The link keeps its look: no browser underline comes back in the copy.
    expect(css).toMatch(/text-decoration-line: none/);
    // Keyframes, read from a sheet or from the running animation, lose their secrets and keep their pictures.
    expect(css).toContain('@keyframes cvpulse');
    expect(css).toContain('@keyframes cvglow');
    expect(css).toContain(`${server.origin}/images/poster-800.png`);
    expect(css).toMatch(/\/images\/mountain\.svg/);
    expect(css).toContain('https://cdn.example.com/x.png');
    expect(css).toContain('http://cdn.example.com/y.png');
    expect(css).not.toMatch(/SECRETK/);
    // A keyframes name is written escaped, so it adds no rule of its own.
    expect(css).toContain('@keyframes a\\{\\}');
    expect(css).not.toMatch(/\.zz\s*\{/);
  });
});
