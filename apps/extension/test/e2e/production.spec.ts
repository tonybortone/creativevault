// The production build, as it ships: no test hooks, a closed shadow root.
// Picking, Save to and saving must still work through it, and the page must
// not be able to look inside. There is no ?tab= hook here, so the test drives
// the extension through its service worker, as the toolbar button would.

import { test, expect, readLibrary } from './fixtures';

test.use({ production: true });

test('picks and saves through a closed shadow root the page cannot read', async ({ page, server, worker, library }) => {
  await page.goto(`${server.origin}/landing.html`);
  await page.evaluate(() => {
    (window as unknown as { clicks: number }).clicks = 0;
    document.addEventListener('click', () => (window as unknown as { clicks: number }).clicks++);
  });
  const url = page.url();
  await worker.evaluate(async (u) => {
    const tab = (await chrome.tabs.query({})).find((t) => t.url === u)!;
    await chrome.scripting.executeScript({ target: { tabId: tab.id! }, files: ['content.js'] });
    await chrome.tabs.sendMessage(tab.id!, { type: 'cv:run', action: 'pick', mode: 'section' });
  }, url);

  // The UI is on the page, but the page cannot reach into it.
  await expect(page.locator('[data-creativevault]')).toHaveCount(1);
  expect(await page.evaluate(() => (document.querySelector('[data-creativevault]') as HTMLElement).shadowRoot)).toBeNull();
  // The popup's ?tab= hook is not in this build.
  const popupCode = await worker.evaluate(async () => (await fetch(chrome.runtime.getURL('popup.js'))).text());
  expect(popupCode).not.toMatch(/get\(["']tab["']\)/);

  // Pick with the mouse: the shield takes the click, the page never sees it.
  const box = (await page.locator('#hero h1').boundingBox())!;
  await page.mouse.move(box.x + 40, box.y + box.height / 2, { steps: 3 });
  await page.waitForTimeout(300);
  await page.mouse.click(box.x + 40, box.y + box.height / 2);
  expect(await page.evaluate(() => (window as unknown as { clicks: number }).clicks)).toBe(0);

  // Save to took focus inside the closed root; type a space and save.
  await page.waitForTimeout(500);
  await page.keyboard.type('Insp');
  await page.keyboard.press('Enter');
  await expect.poll(() => readLibrary(library).length, { timeout: 30000 }).toBe(1);
  expect(readLibrary(library)[0]!.save).toMatchObject({ kind: 'section', space: 'inspiration' });
});
