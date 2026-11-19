// Playwright fixtures: a fresh Chrome for Testing profile per test with the
// built extension loaded and the mock native host installed in that profile,
// so nothing touches the real Chrome or a real library.

import { test as base, chromium, expect, type BrowserContext, type Page, type Worker } from '@playwright/test';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';
import { installHost, EXTENSION_ID } from '../mock-host/install.mjs';
import { parseSpaces, slugify } from '../mock-host/library.mjs';
import { serveFixtures, type StaticServer } from './server';

const ROOT = fileURLToPath(new URL('../../', import.meta.url));
// The test build, with its hooks (see src/env.d.ts), and the production build.
const DIST = join(ROOT, 'dist-test');
const DIST_PRODUCTION = join(ROOT, 'dist');
/**
 * Profiles, libraries and the extension copy live in the system temp folder,
 * not in the project: macOS does not let Chrome for Testing start a native
 * host from inside ~/Desktop or ~/Documents without a privacy prompt, and an
 * iCloud synced Desktop may evict files while a test runs.
 */
export const E2E_TMP = process.env.CV_E2E_TMP ?? join(tmpdir(), 'creativevault-e2e');

const schema = JSON.parse(readFileSync(join(ROOT, '../../schema/save.schema.json'), 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: false });
addFormats(ajv);
export const validateSchema = ajv.compile(schema);

/**
 * The built extension, copied with two test only permissions. In real use
 * activeTab grants access to the page and its URL when the user clicks the
 * toolbar button or presses the shortcut; a test cannot press those, so it
 * gets <all_urls> and tabs up front. Everything else is the shipped build.
 */
export function prepareExtension(worker: number, production = false): string {
  const source = production ? DIST_PRODUCTION : DIST;
  if (!existsSync(join(source, 'manifest.json'))) throw new Error(`Run npm run ${production ? 'build' : 'build:test'} before the end to end tests.`);
  const dir = join(E2E_TMP, `extension-${worker}${production ? '-production' : ''}`);
  rmSync(dir, { recursive: true, force: true });
  mkdirSync(dir, { recursive: true });
  cpSync(source, dir, { recursive: true });
  const manifestPath = join(dir, 'manifest.json');
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  manifest.host_permissions = ['<all_urls>'];
  manifest.permissions = [...manifest.permissions, 'tabs'];
  writeFileSync(manifestPath, JSON.stringify(manifest, null, 2));
  return dir;
}

export interface SavedItem {
  dir: string;
  save: Record<string, any>;
  files: string[];
}

/** Every save in the library, oldest first. */
/** Save requests the mock host received, oldest first, from <library>/.mock/log.jsonl. */
export function savesSent(library: string): { id: string; space: string; code: string | null }[] {
  const path = join(library, '.mock', 'log.jsonl');
  if (!existsSync(path)) return [];
  return readFileSync(path, 'utf8')
    .split('\n')
    .filter(Boolean)
    .map((line) => JSON.parse(line))
    .filter((e) => e.request?.type === 'save')
    .map((e) => ({ id: e.request.id, space: e.request.space, code: e.reply?.ok ? null : (e.reply?.error?.code ?? 'no_reply') }));
}

export function readLibrary(library: string): SavedItem[] {
  const spaces = join(library, 'spaces');
  if (!existsSync(spaces)) return [];
  const out: SavedItem[] = [];
  for (const space of readdirSync(spaces)) {
    const dir = join(spaces, space);
    if (!existsSync(join(dir, 'space.json'))) continue;
    for (const folder of readdirSync(dir)) {
      const saveDir = join(dir, folder);
      if (folder.startsWith('.') || !existsSync(join(saveDir, 'save.json'))) continue;
      const files = readdirSync(saveDir, { recursive: true, withFileTypes: true })
        .filter((d) => d.isFile())
        .map((d) => join(d.parentPath, d.name).slice(saveDir.length + 1))
        .sort();
      out.push({ dir: saveDir, save: JSON.parse(readFileSync(join(saveDir, 'save.json'), 'utf8')), files });
    }
  }
  return out.sort((a, b) => String(a.save.createdAt).localeCompare(String(b.save.createdAt)));
}

/** Width and height of a WebP file (lossy, lossless or extended). */
export function webpSize(path: string): { width: number; height: number } {
  const b = readFileSync(path);
  expect(b.subarray(0, 4).toString()).toBe('RIFF');
  expect(b.subarray(8, 12).toString()).toBe('WEBP');
  const chunk = b.subarray(12, 16).toString();
  if (chunk === 'VP8X') return { width: 1 + b.readUIntLE(24, 3), height: 1 + b.readUIntLE(27, 3) };
  if (chunk === 'VP8L') {
    const bits = b.readUInt32LE(21);
    return { width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1 };
  }
  return { width: b.readUInt16LE(26) & 0x3fff, height: b.readUInt16LE(28) & 0x3fff };
}

/** Width and height of a PNG file. */
export function pngSize(path: string): { width: number; height: number } {
  const b = readFileSync(path);
  expect(b.subarray(1, 4).toString()).toBe('PNG');
  return { width: b.readUInt32BE(16), height: b.readUInt32BE(20) };
}

/** How much shorter Chrome's "started debugging this browser" bar makes the window, at most, in CSS pixels. */
const DEBUG_BAR = 80;

/**
 * screenshot.png is the visible page when the part was saved, and save.box
 * places the part on it (SaveBox): its page position is x + scrollX and
 * y + scrollY, and the image is the window at the capture's scale. The
 * window's height is the one at the capture: Chrome's debugging bar, shown
 * while a tall part is captured and for a few seconds after, makes it
 * shorter, so it may differ from the window now by that bar.
 */
export async function expectPlaced(page: Page, item: SavedItem, selector: string) {
  const part = await page.locator(selector).evaluate((e) => {
    const r = e.getBoundingClientRect();
    return { x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height, vw: innerWidth, vh: innerHeight, dpr: devicePixelRatio };
  });
  const box = item.save.box;
  expect(box).toMatchObject({ width: Math.round(part.width), height: Math.round(part.height), viewportWidth: part.vw });
  expect(Math.abs(box.viewportHeight - part.vh), 'the window height, give or take the debugging bar').toBeLessThanOrEqual(DEBUG_BAR);
  expect(Math.abs(box.x + box.scrollX - part.x), `${selector} across the page`).toBeLessThanOrEqual(1);
  expect(Math.abs(box.y + box.scrollY - part.y), `${selector} down the page`).toBeLessThanOrEqual(1);
  // The screenshot is the window the box was placed on.
  const png = pngSize(join(item.dir, 'screenshot.png'));
  expect(Math.abs(png.width - box.viewportWidth * part.dpr)).toBeLessThanOrEqual(2);
  expect(Math.abs(png.height - box.viewportHeight * part.dpr)).toBeLessThanOrEqual(2);
  return { box, png, dpr: part.dpr };
}

/** Spaces the test library starts with. Test data only, never in the build. */
export const TEST_SPACES = 'Inspiration:blue,Brand moodboard:pink,Landing pages:green';

/**
 * The Swift creativevault-host to test against instead of the mock, from
 * CV_REAL_HOST. It runs with CREATIVEVAULT_LIBRARY and CREATIVEVAULT_SUPPORT_DIR
 * in the test's temp folder, so the real library and licence are never touched.
 */
export const REAL_HOST = process.env.CV_REAL_HOST || '';
export const realHost = REAL_HOST !== '';

/** Spaces as the app writes them: spaces/<folder>/space.json. */
function seedSpaces(library: string, spaces: string) {
  for (const space of parseSpaces(spaces)) {
    const dir = join(library, 'spaces', slugify(space.name) || 'space');
    mkdirSync(dir, { recursive: true });
    const created = new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
    writeFileSync(join(dir, 'space.json'), `${JSON.stringify({ name: space.name, colour: space.colour, created }, null, 2)}\n`);
  }
}

/** The support folder: where the save counter lives (licence.json). */
export const supportDir = (runDir: string, library: string) => (realHost ? join(runDir, 'support') : join(library, '.mock'));

interface Options {
  /** Install the mock host. Off to test the "app not found" state. */
  withHost: boolean;
  /** Spaces of the test library, CV_MOCK_SPACES format. Empty for a first use. */
  spaces: string;
  /** Saves already made on this Mac, as in licence.json. 20 ends the trial. */
  savesMade: number;
  /** Mark How it works as seen, as after the first use. */
  firstRunDone: boolean;
  /**
   * Let Chrome draw the page's scrollbars. Playwright's headless Chrome hides
   * them (--hide-scrollbars), so a scrollbar painted into a capture shows only
   * with this on. Overlay scrollbars where the platform has them.
   */
  scrollbars: boolean;
  /** The mock host answers like a 1.0 app (CV_MOCK_LEGACY=1): no kinds in its ping, text and results ignored. */
  legacy: boolean;
}

interface TestFixtures {
  /** A temp folder for this test: profile and library. */
  runDir: string;
  library: string;
  context: BrowserContext;
  worker: Worker;
  extensionId: string;
  page: Page;
  /** Opens the popup for the tab of `target` as a page and waits until it is ready. */
  openPopup: (target: Page, options?: { waitUntilReady?: boolean }) => Promise<Page>;
  /** Writes an error code the mock host answers saves with, or clears it. */
  failSaves: (code: string | null) => void;
  /** Starts the picker from the popup and returns once the capture bar shows. */
  startPicker: (target: Page) => Promise<void>;
  /** The shortcut (⌃⇧C), through the handler Chrome calls: it starts picking also when the popup shows a problem instead of Start capturing. */
  shortcut: (target: Page) => Promise<void>;
  /** Fonts and colours, Whole page or Link: start capturing, then that item in the bar, where every kind lives. */
  useBar: (target: Page, item: 'found' | 'page' | 'link' | 'motion' | 'image') => Promise<void>;
}

interface WorkerFixtures {
  server: StaticServer;
  crossServer: StaticServer;
  extensionPath: string;
  /** Load the production build (dist) instead of the test build (dist-test). */
  production: boolean;
}

export const test = base.extend<TestFixtures & Options, WorkerFixtures>({
  withHost: [true, { option: true }],
  spaces: [TEST_SPACES, { option: true }],
  savesMade: [0, { option: true }],
  firstRunDone: [true, { option: true }],
  scrollbars: [false, { option: true }],
  legacy: [false, { option: true }],

  crossServer: [
    async ({}, use) => {
      const server = await serveFixtures('127.0.0.1');
      await use(server);
      await server.close();
    },
    { scope: 'worker' },
  ],
  server: [
    async ({ crossServer }, use) => {
      const server = await serveFixtures('127.0.0.1', crossServer.origin);
      await use(server);
      await server.close();
    },
    { scope: 'worker' },
  ],
  production: [false, { scope: 'worker', option: true }],
  extensionPath: [async ({ production }, use, workerInfo) => use(prepareExtension(workerInfo.workerIndex, production)), { scope: 'worker' }],

  runDir: async ({}, use, testInfo) => {
    const dir = join(E2E_TMP, 'run', testInfo.testId);
    rmSync(dir, { recursive: true, force: true });
    mkdirSync(dir, { recursive: true });
    await use(dir);
    // Keep the library of a failed test for a look; clean up the rest.
    if (testInfo.status === testInfo.expectedStatus) rmSync(dir, { recursive: true, force: true });
    else testInfo.annotations.push({ type: 'library', description: join(dir, 'library') });
  },

  library: async ({ runDir }, use) => {
    const dir = join(runDir, 'library');
    mkdirSync(dir, { recursive: true });
    await use(dir);
  },

  context: async ({ extensionPath, library, withHost, spaces, savesMade, scrollbars, legacy, runDir }, use, testInfo) => {
    const profile = join(runDir, 'profile');
    if (withHost) {
      seedSpaces(library, spaces);
      const support = supportDir(runDir, library);
      mkdirSync(support, { recursive: true });
      // licence.json for the mock and older hosts, licence-test.json for debug Swift
      // hosts that keep the real count in the Keychain.
      if (savesMade) for (const name of ['licence.json', 'licence-test.json']) writeFileSync(join(support, name), `${JSON.stringify({ savesMade })}\n`);
      const dir = join(profile, 'NativeMessagingHosts');
      if (realHost) installHost({ dir, library, executable: REAL_HOST, env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support } });
      else installHost({ dir, library, ...(legacy ? { env: { CV_MOCK_LEGACY: '1' } } : {}) });
    }
    const context = await chromium.launchPersistentContext(profile, {
      channel: 'chromium',
      headless: !process.env.HEADED,
      // A real window instead of viewport emulation: captureVisibleTab reads
      // the window surface, which emulation does not resize.
      viewport: null,
      ...(scrollbars ? { ignoreDefaultArgs: ['--hide-scrollbars'] } : {}),
      args: [
        `--disable-extensions-except=${extensionPath}`,
        `--load-extension=${extensionPath}`,
        '--window-size=1280,800',
        '--force-device-scale-factor=2',
        // A page that asks to share its own tab (Motion, in a browser that sends no picture through tabCapture) gets it without the prompt.
        '--auto-accept-this-tab-capture',
        ...(scrollbars ? ['--enable-features=OverlayScrollbar'] : []),
      ],
    });
    await use(context);
    await context.close();
    // Proof that the Swift host answered, not a mock left over: it writes
    // extension.json into the support folder on every ping.
    if (realHost && withHost && testInfo.status !== 'skipped') expect(existsSync(join(supportDir(runDir, library), 'extension.json')), 'the Swift host answered a ping').toBe(true);
    // Profiles are large, so they go right away.
    rmSync(profile, { recursive: true, force: true });
  },

  worker: async ({ context, firstRunDone }, use) => {
    const worker = context.serviceWorkers()[0] ?? (await context.waitForEvent('serviceworker'));
    // Let onInstalled run first, then set the first run flag the test wants.
    await worker.evaluate(() => new Promise((r) => setTimeout(r, 100)));
    await worker.evaluate((done) => chrome.storage.local.set({ firstRunDone: done }), firstRunDone);
    // Playwright is a debugging client on every page it drives, which would make every tall capture
    // stitch; the tests of that rule turn it back on. The production build has no hooks.
    await worker.evaluate(() => (globalThis as unknown as { __cvTest?: { respectOtherClients(on: boolean): void } }).__cvTest?.respectOtherClients(false));
    await use(worker);
  },

  extensionId: async ({ worker }, use) => {
    const id = new URL(worker.url()).host;
    expect(id).toBe(EXTENSION_ID);
    await use(id);
  },

  page: async ({ context }, use) => {
    const page = context.pages()[0] ?? (await context.newPage());
    await use(page);
  },

  openPopup: async ({ context, worker, extensionId }, use) => {
    await use(async (target, options = {}) => {
      const url = target.url();
      const tabId = await worker.evaluate(async (u) => {
        const tabs = await chrome.tabs.query({});
        return tabs.find((t) => t.url === u || t.pendingUrl === u)?.id ?? null;
      }, url);
      expect(tabId, `tab for ${url}`).not.toBeNull();
      const popup = await context.newPage();
      // Chrome's popup: as wide as the body (380 px), at most 600 px tall.
      // Chrome's popup: as wide as the body (320 px), at most 600 px tall.
      await popup.setViewportSize({ width: 320, height: 600 });
      await popup.goto(`chrome-extension://${extensionId}/popup/index.html?tab=${tabId}`);
      if (options.waitUntilReady !== false) await popup.locator('#app:not([aria-busy])').waitFor();
      return popup;
    });
  },

  failSaves: async ({ library }, use) => {
    await use((code) => {
      // Only the mock can be told to fail; tests that need it skip on the real host.
      if (realHost) throw new Error('failSaves needs the mock host');
      const dir = join(library, '.mock');
      mkdirSync(dir, { recursive: true });
      if (code) writeFileSync(join(dir, 'fail'), code);
      else rmSync(join(dir, 'fail'), { force: true });
    });
  },

  startPicker: async ({ openPopup }, use) => {
    await use(async (target) => {
      const popup = await openPopup(target);
      const closed = popup.waitForEvent('close');
      await popup.getByTestId('pick').click();
      await closed;
      await target.bringToFront();
      // Picking starts, or a notice says why it can't (no app, no free saves left).
      await expect(target.getByTestId('cv-bar').or(target.getByTestId('cv-notice'))).toBeVisible();
    });
  },

  shortcut: async ({ worker }, use) => {
    await use(async (target) => {
      await worker.evaluate(async (url) => {
        const tab = (await chrome.tabs.query({})).find((t) => t.url === url)!;
        await (globalThis as unknown as { __cvTest: { handleCommand(c: string, t: chrome.tabs.Tab): Promise<void> } }).__cvTest.handleCommand('start-picker', tab);
      }, target.url());
      await expect(target.getByTestId('cv-bar').or(target.getByTestId('cv-notice'))).toBeVisible();
    });
  },

  useBar: async ({ startPicker }, use) => {
    await use(async (target, item) => {
      await startPicker(target);
      await target.getByTestId('cv-bar').locator(`[data-item="${item}"]`).click();
    });
  },
});

export { expect };
