// Drives the extension in a Chrome started by the shared launcher (apps/extension/test/sites/launch.mjs), the way
// a person does: Start capturing in the popup, then the capture bar (its modes, Fonts and colours, Link), the
// picker (point, press ↑ until the outline is on the target, Enter), the Fonts and colours panel, Save to and the
// save card. Used by save-targets.mjs and record-pick.mjs.

import { sleep } from '../../extension/test/sites/launch.mjs';

export { sleep };

/** Helpers bound to one launcher run ({ context, worker, id }). */
export function driver({ context, worker, id }) {
  const tabIdOf = async (page) => {
    const tabId = await worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
    if (!tabId) throw new Error('No tab for the page');
    return tabId;
  };

  /**
   * Start capturing, as a click in the popup (the test build's ?tab= hook). The popup has no other action since the
   * capture bar took them (extension commit 1eae2a7): Link and Fonts and colours are bar items now.
   */
  async function runFromPopup(page) {
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 360, height: 640 });
    await popup.goto(`chrome-extension://${id}/popup/index.html?tab=${await tabIdOf(page)}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    // No Start capturing: the popup says why in its status line and its note (the app not answering, a page Chrome
    // keeps extensions off). Stop at once with those words instead of waiting for a close that never comes.
    await popup.locator('[data-testid="pick"], .note').first().waitFor({ timeout: 15000 });
    if (!(await popup.getByTestId('pick').isVisible())) {
      const status = await popup.getByTestId('status').innerText().catch(() => '');
      const note = await popup.locator('.note').innerText().catch(() => '');
      await popup.close().catch(() => undefined);
      throw new Error(`Start capturing is not offered on ${page.url()}: ${[status, note].filter(Boolean).join(' | ').replace(/\s+/g, ' ') || 'no message'}`);
    }
    const logs = [];
    popup.on('console', (m) => logs.push(m.text()));
    // The popup closes itself once the page has started; wait for both together so a slow click is not a crash.
    // When it stays open it shows why (run-error), and its console has the details.
    try {
      await Promise.all([popup.waitForEvent('close', { timeout: 15000 }), popup.getByTestId('pick').click({ timeout: 15000 })]);
    } catch (e) {
      const shown = await popup.getByTestId('run-error').innerText({ timeout: 1000 }).catch(() => null);
      await popup.close().catch(() => undefined);
      throw new Error(`Start capturing did not start on ${page.url()}: ${shown ?? 'no message'} | popup console: ${logs.join(' / ') || 'empty'} | ${e.message.split('\n')[0]}`);
    }
    await page.bringToFront();
  }

  /** Opens the capture bar and, when given, clicks one of its items ('motion', 'image', 'found', 'link', ...). */
  async function startBar(page, item) {
    await runFromPopup(page);
    const bar = page.getByTestId('cv-bar');
    await bar.waitFor({ timeout: 15000 });
    if (item && item !== 'section') await bar.locator(`[data-item="${item}"]`).click();
  }

  /** The Link item: saves the page's address, with its picture. */
  async function link(page) {
    await startBar(page, 'link');
  }

  /**
   * Types the start of a space's name into a space picker's search field, as a person can, and chooses it with Return
   * once the list shows only that space. The field is clicked first: after the Fonts and colours panel the keyboard
   * focus can stay elsewhere, and typed letters would miss the list.
   */
  async function choose(picker, space) {
    const field = picker.getByLabel('Save to space');
    await field.click();
    await field.pressSequentially(space.slice(0, 4), { delay: 40 });
    const options = picker.getByRole('option');
    for (let j = 0; j < 40; j++) {
      const names = await options.allInnerTexts().catch(() => []);
      if (names.length === 1 && names[0].includes(space)) break;
      if (j === 39) throw new Error(`Save to did not narrow to ${space}: ${names.join(' / ') || 'no options'}`);
      await sleep(150);
    }
    await field.press('Enter');
  }

  /** Chooses the space in Save to, when the save asks for one; a save that goes straight to its card needs none. */
  async function saveTo(page, space) {
    const picker = page.getByTestId('cv-space-picker');
    const option = picker.getByRole('option').first();
    const card = page.getByTestId('cv-progress');
    for (let i = 0; i < 80; i++) {
      if (await option.isVisible().catch(() => false)) return choose(picker, space);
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
   * When the selector matches several elements (the copies of an icon in a moving ticker), the first one wholly in
   * the window is the target. scroll: false aims again without moving the page, for a fresh spot once the bar is up.
   */
  async function aim(page, selector, mode, { scroll = true } = {}) {
    return page.evaluate(
      async ({ selector, mode, scroll }) => {
        const first = document.querySelector(selector);
        if (!first) return { error: `No ${selector} on the page` };
        if (scroll) {
          first.scrollIntoView({ block: first.getBoundingClientRect().height > innerHeight ? 'start' : 'center' });
          await new Promise((r) => setTimeout(r, 600));
        }
        const inWindow = (e) => {
          const b = e.getBoundingClientRect();
          return b.width > 0 && b.height > 0 && b.left >= 0 && b.top >= 0 && b.right <= innerWidth && b.bottom <= innerHeight;
        };
        const el = [...document.querySelectorAll(selector)].find(inWindow) ?? first;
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
      { selector, mode, scroll },
    );
  }

  /** The bar's mode for a target: icons are picked in Image mode (an img icon keeps its tag and a preview, an inline SVG its markup). */
  const BAR_MODE = { section: 'section', motion: 'motion', image: 'image', icon: 'image' };

  async function pick(page, target) {
    const first = await aim(page, target.selector, target.mode);
    if (first.error) throw new Error(first.error);
    await startBar(page, BAR_MODE[target.mode]);
    // Aim again now the bar is up: a target that moves (a ticker) has moved while the bar opened.
    const spot = await aim(page, target.selector, target.mode, { scroll: false });
    if (spot.error) throw new Error(spot.error);
    await page.mouse.move(spot.x, spot.y, { steps: 6 });
    await sleep(400);
    for (let i = 0; i < spot.ups; i++) await page.keyboard.press('ArrowUp');
    await page.keyboard.press('Enter');
    // Motion: Return chooses the part, then its own bar offers Record, Save timing and Cancel.
    if (target.mode === 'motion') await page.getByTestId('cv-motion-bar').locator('[data-item="save-timing"]').click({ timeout: 15000 });
  }

  /** The Fonts and colours panel saves a font save and a colours save; the other kind is unticked first. */
  async function found(page, target) {
    await startBar(page, 'found');
    const panel = page.getByTestId('cv-found');
    await panel.waitFor({ timeout: 20000 });
    const untick = target.mode === 'fonts' ? panel.locator('.cv-swatch[aria-pressed="true"]') : panel.locator('.cv-font-row[aria-checked="true"]');
    for (let i = await untick.count(); i > 0; i--) {
      await untick.first().click();
      await sleep(80);
    }
    // The panel has its own Save to: its space button opens the space picker, and Save goes straight to that space.
    const spaceButton = panel.locator('.cv-space-button');
    for (let i = 0; i < 40 && (await spaceButton.isDisabled()); i++) await sleep(250);
    await spaceButton.click();
    await choose(page.getByTestId('cv-space-picker'), target.space);
    const shown = (await spaceButton.innerText()).trim();
    if (!shown.includes(target.space)) throw new Error(`The panel's Save to shows ${shown}, not ${target.space}`);
    const save = page.getByTestId('cv-found-save');
    for (let i = 0; i < 40 && (await save.isDisabled()); i++) await sleep(250);
    await save.click();
  }

  return { tabIdOf, runFromPopup, startBar, link, saveTo, outcome, declineCookies, aim, pick, found };
}
