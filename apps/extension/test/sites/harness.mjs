// Real Google Chrome with the test build of the extension and a real host,
// for the runs on real websites (accuracy.mjs, host-errors.mjs): the library
// gets one space, and the helpers below drive the popup, Save to and the save
// card. Chrome itself starts through launch.mjs, on a fresh temporary profile
// that holds the host manifest; the host runs with CREATIVEVAULT_LIBRARY and
// CREATIVEVAULT_SUPPORT_DIR in the run's own folder. Nothing here touches the
// user's own Chrome profile, NativeMessagingHosts folder, library or licence.

import { mkdirSync, writeFileSync } from 'node:fs';
import { setTimeout as delay } from 'node:timers/promises';
import { join } from 'node:path';
import { launchChrome, sleep, CHROME, EXTENSION_ID, BUILDS } from './launch.mjs';

/** The test build (npm run build:test): open shadow root and the popup's ?tab= hook. */
export const DIST = BUILDS.test;
export { CHROME, EXTENSION_ID, sleep };

/**
 * Starts Chrome and loads the extension. The library gets one space, as the
 * user would make it in the app.
 *   hostSetup(dir, { library, support }): writes the host manifest itself,
 *     for the runs that check what happens when the app is not reachable.
 *   otherCopy: loads a copy without the manifest key, so it gets another id,
 *     like an old copy loaded from another folder.
 *   build: 'test' (default) loads dist-test, with its hooks, tabs and <all_urls>.
 *     'release' loads dist exactly as people get it: the popup then opens
 *     the way the toolbar button opens it (Extensions.triggerAction), which
 *     grants activeTab as a click does.
 * @param {{ out: string, host?: string, space: { name: string, folder: string, colour?: string }, size?: [number, number], hostSetup?: (dir: string, paths: { library: string, support: string }) => void, otherCopy?: boolean, build?: 'test' | 'release' }} options
 */
export async function startChrome({ out, host, space, size = [1440, 900], hostSetup, otherCopy = false, build = 'test' }) {
  const library = join(out, 'library');
  const support = join(out, 'support');
  for (const dir of [library, support]) mkdirSync(dir, { recursive: true });

  const spaceDir = join(library, 'spaces', space.folder);
  mkdirSync(spaceDir, { recursive: true });
  writeFileSync(
    join(spaceDir, 'space.json'),
    `${JSON.stringify({ name: space.name, colour: space.colour ?? 'indigo', created: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z') }, null, 2)}\n`,
  );

  const { browser, context, worker, version, id, endpoint, close } = await launchChrome({ library, support, host, size, hostSetup, otherCopy, build });
  const http = endpoint.replace(/^ws/, 'http').replace(/\/devtools\/.*$/, '');

  /** The tab id Chrome gave this page. */
  const tabIdOf = async (page) => {
    // The release build cannot read tab addresses (no tabs permission): it takes the tab in front.
    if (build === 'release') await page.bringToFront();
    const tabId = await worker.evaluate(
      async ({ u, release }) => (release ? (await chrome.tabs.query({ active: true, lastFocusedWindow: true }))[0]?.id : (await chrome.tabs.query({})).find((t) => t.url === u)?.id) ?? null,
      { u: page.url(), release: build === 'release' },
    );
    if (!tabId) throw new Error('No tab for the page');
    return tabId;
  };

  const openPopup = async (page) => {
    const tabId = await tabIdOf(page);
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 360, height: 640 });
    await popup.goto(`chrome-extension://${id}/popup/index.html?tab=${tabId}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    return popup;
  };

  /**
   * The release build's popup, as the toolbar button opens it: Chrome runs
   * the extension's action on this tab (granting activeTab), and the popup
   * is driven over its own DevTools connection, as Playwright does not list it.
   */
  const actionPopup = async (page) => {
    const cdp = await browser.newBrowserCDPSession();
    const tabs = (await cdp.send('Target.getTargets', { filter: [{ type: 'tab', exclude: false }, {}] })).targetInfos;
    const tab = tabs.find((t) => t.type === 'tab' && t.url === page.url());
    if (!tab) throw new Error(`No tab target for ${page.url()}`);
    await cdp.send('Extensions.triggerAction', { id, targetId: tab.targetId });
    await cdp.detach().catch(() => undefined);
    let target;
    for (let i = 0; i < 60 && !target; i++) {
      await delay(250);
      target = (await (await fetch(`${http}/json`)).json()).find((t) => t.url.startsWith(`chrome-extension://${id}/popup/`));
    }
    if (!target) throw new Error('The popup did not open');
    const ws = new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve, reject) => {
      ws.addEventListener('open', resolve, { once: true });
      ws.addEventListener('error', reject, { once: true });
    });
    let n = 0;
    let gone = false;
    ws.addEventListener('close', () => (gone = true));
    const call = (method, params = {}) =>
      new Promise((resolve, reject) => {
        if (gone) return reject(new Error('The popup closed'));
        const callId = ++n;
        const on = (e) => {
          const m = JSON.parse(e.data);
          if (m.id !== callId) return;
          ws.removeEventListener('message', on);
          if (m.error) reject(new Error(m.error.message));
          else resolve(m.result);
        };
        ws.addEventListener('message', on);
        ws.send(JSON.stringify({ id: callId, method, params }));
        ws.addEventListener('close', () => reject(new Error('The popup closed')), { once: true });
      });
    const evaluate = async (expression) => (await call('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true })).result?.value;
    for (let i = 0; i < 60 && !(await evaluate(`!!document.querySelector('#app') && !document.querySelector('#app[aria-busy]')`)); i++) await delay(250);
    const q = (selector) => JSON.stringify(selector);
    return {
      text: async (selector) => String((await evaluate(`document.querySelector(${q(selector)})?.innerText ?? ''`)) ?? ''),
      visible: async (selector) => Boolean(await evaluate(`(() => { const e = document.querySelector(${q(selector)}); return !!e && e.getClientRects().length > 0; })()`)),
      disabled: async (selector) => Boolean(await evaluate(`document.querySelector(${q(selector)})?.disabled ?? false`)),
      click: async (selector) => {
        await evaluate(`document.querySelector(${q(selector)}).click()`);
      },
      screenshot: async (path) => {
        const { data } = await call('Page.captureScreenshot', { format: path.endsWith('.png') ? 'png' : 'jpeg', quality: 85 });
        writeFileSync(path, Buffer.from(data, 'base64'));
      },
      waitClosed: async (ms = 15000) => {
        for (let t = 0; t < ms && !gone; t += 100) await delay(100);
        return gone;
      },
      close: async () => {
        if (!gone) await evaluate('window.close()').catch(() => undefined);
        ws.close();
      },
    };
  };

  /** The popup for this page, as a small driver both builds share. */
  const popup = async (page) => {
    if (build === 'release') return actionPopup(page);
    const p = await openPopup(page);
    return {
      text: (selector) => p.locator(selector).first().innerText(),
      visible: (selector) => p.locator(selector).first().isVisible(),
      disabled: (selector) => p.locator(selector).first().isDisabled(),
      click: (selector) => p.locator(selector).first().click(),
      screenshot: (path) => p.screenshot({ path, type: path.endsWith('.png') ? 'png' : 'jpeg', quality: path.endsWith('.png') ? undefined : 85, scale: 'css' }),
      waitClosed: (ms = 15000) => p.waitForEvent('close', { timeout: ms }).then(() => true, () => p.isClosed()),
      close: () => p.close(),
    };
  };

  /**
   * Start capturing from the popup; for any other kind (found, page, link,
   * motion, image), then that item in the bar, where every kind lives.
   */
  const runFromPopup = async (page, action) => {
    const pop = await popup(page);
    await pop.click('[data-testid="pick"]');
    await pop.waitClosed();
    await page.bringToFront();
    if (action === 'pick') return;
    await ui(page).wait('[data-testid="cv-bar"]');
    await ui(page).click(`[data-testid="cv-bar"] [data-item="${action}"]`);
  };

  /**
   * The extension's own UI on the page, in both builds. The release build keeps
   * its shadow root closed, which Playwright cannot enter, so this reads it the
   * way DevTools does (DOM.describeNode with pierce). Clicks are real mouse
   * clicks at the element, as the UI ignores clicks a script makes.
   */
  const ui = (page) => {
    let session = null;
    const cdp = async () => (session ??= await context.newCDPSession(page));
    const resolve = async (selector, all = false) => {
      const s = await cdp();
      const { root } = await s.send('DOM.getDocument', { depth: 0 });
      const { nodeId: host } = await s.send('DOM.querySelector', { nodeId: root.nodeId, selector: '[data-creativevault]' });
      if (!host) return [];
      const { node } = await s.send('DOM.describeNode', { nodeId: host, depth: 1, pierce: true });
      const shadow = node.shadowRoots?.[0];
      if (!shadow) return [];
      const { nodeIds } = await s.send('DOM.pushNodesByBackendIdsToFrontend', { backendNodeIds: [shadow.backendNodeId] });
      const ids = all ? (await s.send('DOM.querySelectorAll', { nodeId: nodeIds[0], selector })).nodeIds : [(await s.send('DOM.querySelector', { nodeId: nodeIds[0], selector })).nodeId].filter(Boolean);
      const out = [];
      for (const nodeId of ids) out.push((await s.send('DOM.resolveNode', { nodeId })).object.objectId);
      return out;
    };
    const on = async (selector, fn, all = false) => {
      const s = await cdp();
      const values = [];
      for (const objectId of await resolve(selector, all)) values.push((await s.send('Runtime.callFunctionOn', { objectId, functionDeclaration: fn, returnByValue: true })).result.value);
      return all ? values : (values[0] ?? null);
    };
    const shown = 'function () { const r = this.getBoundingClientRect(); return r.width > 0 && r.height > 0 && getComputedStyle(this).visibility !== "hidden"; }';
    const api = {
      text: async (selector) => String((await on(selector, 'function () { return this.innerText; }')) ?? '').replace(/\s+/g, ' ').trim(),
      texts: async (selector) => (await on(selector, 'function () { return this.innerText; }', true)).map((t) => String(t).replace(/\s+/g, ' ').trim()),
      attr: (selector, name) => on(selector, `function () { return this.getAttribute(${JSON.stringify(name)}); }`),
      prop: (selector, name) => on(selector, `function () { return this[${JSON.stringify(name)}]; }`),
      visible: async (selector) => Boolean(await on(selector, shown)),
      count: async (selector) => (await resolve(selector, true)).length,
      box: (selector) => on(selector, 'function () { const r = this.getBoundingClientRect(); return { x: r.x, y: r.y, width: r.width, height: r.height }; }'),
      click: async (selector) => {
        const r = await api.box(selector);
        if (!r) throw new Error(`Nothing at ${selector} in our UI`);
        await page.mouse.click(r.x + r.width / 2, r.y + r.height / 2);
      },
      /** Waits until `selector` shows in our UI (or is gone, with gone: true). */
      wait: async (selector, { ms = 15000, gone = false } = {}) => {
        for (let t = 0; t < ms; t += 200) {
          if ((await api.visible(selector).catch(() => false)) !== gone) return;
          await sleep(200);
        }
        throw new Error(`${selector} ${gone ? 'still shows' : 'did not show'} after ${ms / 1000} s`);
      },
    };
    return api;
  };

  /** Chooses the space in Save to by typing its name. With one space there is no Save to: the pick saves at once. */
  const saveTo = async (page) => {
    const u = ui(page);
    for (let i = 0; i < 60; i++) {
      if (await u.visible('[data-testid="cv-progress"]').catch(() => false)) return;
      if (await u.visible('[data-testid="cv-space-picker"] [role="option"]').catch(() => false)) {
        await page.keyboard.type(space.name.slice(0, 4));
        await page.keyboard.press('Enter');
        return;
      }
      await sleep(250);
    }
    throw new Error('Neither Save to nor the save card appeared');
  };

  /** Waits up to 90 s for the save card to say saved or not saved, or for a notice. */
  const outcome = async (page) => {
    const u = ui(page);
    for (let i = 0; i < 180; i++) {
      if (await u.visible('[data-testid="cv-notice"]').catch(() => false)) return { ok: false, text: await u.text('[data-testid="cv-notice"]') };
      const state = await u.attr('[data-testid="cv-progress"]', 'data-state').catch(() => null);
      if (state === 'saved' || state === 'error') return { ok: state === 'saved', text: await u.text('[data-testid="cv-progress"]') };
      await sleep(500);
    }
    return { ok: false, text: 'No answer in 90 s' };
  };

  /**
   * Declines optional cookies where a banner offers it, waiting a few seconds
   * for banners that appear late. Never accepts on the user's behalf.
   */
  const declineCookies = async (page) => {
    const button = page.getByRole('button', { name: /^(reject all|reject|decline|deny|only necessary|necessary only|use necessary cookies only)$/i }).first();
    for (let i = 0; i < 12; i++) {
      if (await button.isVisible().catch(() => false)) {
        await button.click({ timeout: 3000 }).catch(() => undefined);
        await sleep(1500);
        return;
      }
      await sleep(500);
    }
  };

  /** Browser zoom, as ⌘ + sets it (1 is 100 %). */
  const setZoom = async (page, factor) => {
    const tabId = await tabIdOf(page);
    await worker.evaluate(({ tabId, factor }) => chrome.tabs.setZoom(tabId, factor), { tabId, factor });
    await sleep(800);
  };

  return { browser, context, worker, version, id, build, library, spaceDir, tabIdOf, openPopup, popup, runFromPopup, ui, saveTo, outcome, declineCookies, setZoom, close };
}
