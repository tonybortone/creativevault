// Drives the extension in a Chrome started by the shared launcher (apps/extension/test/sites/launch.mjs), the way
// a person does: the popup's actions, the picker (point, press ↑ until the outline is on the target, Enter), the
// Fonts and colours panel, Save to and the save card. Used by save-targets.mjs and record-pick.mjs.

import { sleep } from '../../extension/test/sites/launch.mjs';

export { sleep };

/** Helpers bound to one launcher run ({ context, worker, id }). */
export function driver({ context, worker, id }) {
  const tabIdOf = async (page) => {
    const tabId = await worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
    if (!tabId) throw new Error('No tab for the page');
    return tabId;
  };

  /** Pick, or one of the popup's actions, as a click in the popup (the test build's ?tab= hook). */
  async function runFromPopup(page, action) {
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 360, height: 640 });
    await popup.goto(`chrome-extension://${id}/popup/index.html?tab=${await tabIdOf(page)}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    const closed = popup.waitForEvent('close', { timeout: 15000 });
    await popup.locator(action === 'pick' ? '[data-testid="pick"]' : `[data-action="${action}"]`).click();
    await closed;
    await page.bringToFront();
  }

  /** Chooses the space in Save to by typing the start of its name, as a person can. */
  async function saveTo(page, space) {
    const option = page.getByTestId('cv-space-picker').getByRole('option').first();
    const card = page.getByTestId('cv-progress');
    for (let i = 0; i < 80; i++) {
      if (await option.isVisible().catch(() => false)) {
        await page.keyboard.type(space.slice(0, 4));
        await sleep(300);
        await page.keyboard.press('Enter');
        return;
      }
      if (await card.isVisible().catch(() => false)) return;
      await sleep(250);
    }
    throw new Error('Neither Save to nor the save card appeared');
  }

  /** Waits for the card to say saved, or fails with what it says. */
  async function outcome(page) {
    const card = page.getByTestId('cv-progress');
    const notice = page.getByTestId('cv-notice');
    for (let i = 0; i < 180; i++) {
      if (await notice.isVisible().catch(() => false)) throw new Error(`Notice: ${(await notice.innerText()).replace(/\s+/g, ' ')}`);
      const state = await card.getAttribute('data-state', { timeout: 500 }).catch(() => null);
      if (state === 'saved') return card;
      if (state === 'error') throw new Error(`Not saved: ${(await card.innerText()).replace(/\s+/g, ' ')}`);
      await sleep(500);
    }
    throw new Error('No answer in 90 s');
  }

  /** Declines optional cookies where a banner offers it. Never accepts. */
  async function declineCookies(page) {
    const button = page.getByRole('button', { name: /^(only essential|reject all|reject|decline|deny|only necessary|necessary only|use necessary cookies only)$/i }).first();
    for (let i = 0; i < 10; i++) {
      if (await button.isVisible().catch(() => false)) {
        await button.click({ timeout: 3000 }).catch(() => undefined);
        await sleep(1000);
        return;
      }
      await sleep(400);
    }
  }

  /**
   * Where to point and how many times to press ↑ so the picker's outline is on the target: the picker starts from
   * the block around the deepest element under the pointer (picking.ts), images and icons from the first picture.
   */
  async function aim(page, selector, mode) {
    return page.evaluate(
      async ({ selector, mode }) => {
        const el = document.querySelector(selector);
        if (!el) return { error: `No ${selector} on the page` };
        el.scrollIntoView({ block: el.getBoundingClientRect().height > innerHeight ? 'start' : 'center' });
        await new Promise((r) => setTimeout(r, 600));
        const host = document.querySelector('[data-creativevault]');
        const r = el.getBoundingClientRect();
        const x0 = Math.max(r.left, 0) + 4;
        const x1 = Math.min(r.right, innerWidth) - 4;
        const y0 = Math.max(r.top, 0) + 4;
        const y1 = Math.min(r.bottom, innerHeight) - 4;
        const spots = [{ x: (x0 + x1) / 2, y: (y0 + y1) / 2 }];
        for (let i = 1; i < 8; i++) for (let j = 1; j < 8; j++) spots.push({ x: x0 + ((x1 - x0) * i) / 8, y: y0 + ((y1 - y0) * j) / 8 });
        const REPLACED = new Set(['IMG', 'SVG', 'svg', 'VIDEO', 'CANVAS', 'PICTURE', 'IFRAME', 'INPUT', 'BUTTON', 'SELECT', 'TEXTAREA', 'OBJECT', 'EMBED']);
        const options = [];
        for (const s of spots) {
          const stack = document.elementsFromPoint(s.x, s.y).filter((e) => e !== host);
          if (mode === 'image' || mode === 'icon') {
            const media = stack.find((e) => ['IMG', 'PICTURE', 'VIDEO', 'CANVAS'].includes(e.tagName) || e instanceof SVGElement);
            if (media && (media === el || el.contains(media))) return { ...s, ups: 0 };
            continue;
          }
          let leaf = stack[0];
          while (leaf && leaf.parentElement && leaf.parentElement !== document.body && !REPLACED.has(leaf.tagName) && getComputedStyle(leaf).display === 'inline') leaf = leaf.parentElement;
          if (!leaf || !(leaf === el || el.contains(leaf))) continue;
          let ups = 0;
          for (let e = leaf; e !== el; e = e.parentElement) ups++;
          options.push({ ...s, ups });
        }
        options.sort((a, b) => a.ups - b.ups);
        return options[0] ?? { error: `${selector} is covered at every point` };
      },
      { selector, mode },
    );
  }

  const MODE_KEY = { motion: '2', image: '3', icon: '4' };

  async function pick(page, target) {
    const spot = await aim(page, target.selector, target.mode);
    if (spot.error) throw new Error(spot.error);
    await runFromPopup(page, 'pick');
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
    if (MODE_KEY[target.mode]) await page.keyboard.press(MODE_KEY[target.mode]);
    await page.mouse.move(spot.x, spot.y, { steps: 6 });
    await sleep(400);
    for (let i = 0; i < spot.ups; i++) await page.keyboard.press('ArrowUp');
    await page.keyboard.press('Enter');
  }

  /** The Fonts and colours panel saves a font save and a colours save; the other kind is unticked first. */
  async function found(page, target) {
    await runFromPopup(page, target.mode);
    const panel = page.getByTestId('cv-found');
    await panel.waitFor({ timeout: 20000 });
    const untick = target.mode === 'fonts' ? panel.locator('.cv-swatch[aria-pressed="true"]') : panel.locator('.cv-font-row[aria-checked="true"]');
    for (let i = await untick.count(); i > 0; i--) {
      await untick.first().click();
      await sleep(80);
    }
    const save = page.getByTestId('cv-found-save');
    for (let i = 0; i < 40 && (await save.isDisabled()); i++) await sleep(250);
    await save.click();
  }

  return { tabIdOf, runFromPopup, saveTo, outcome, declineCookies, aim, pick, found };
}
