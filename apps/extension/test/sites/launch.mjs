// The one way the runs on real pages start Google Chrome with the extension:
// the sites, accuracy, host errors and screenshot runs here, and the landing's
// capture scripts (apps/landing/capture). See README.md in this folder.
//
// Chrome 137 and later no longer load an unpacked extension from the command
// line, so Chrome starts with --enable-unsafe-extension-debugging and the
// extension is loaded over CDP (Extensions.loadUnpacked).
//
// Two builds:
//   test     dist-test (npm run build:test): an open shadow root and the
//            popup's ?tab= hook. activeTab cannot be granted from a script, so
//            the copy also gets <all_urls> (for captureVisibleTab) and tabs (to
//            open the popup as a page for a given tab).
//   release  dist (npm run build) exactly as it ships, with no manifest edits.
//            activeTab comes the normal way: a real click on the toolbar
//            button or a real press of the shortcut, so it suits headed runs.
//
// Only temporary folders: the profile (and so its NativeMessagingHosts folder,
// where the host manifest goes) must be inside the system temporary folder,
// and the library and support folder the host gets must not be the real ones.
// The host gets exactly those two folders: Chrome starts without the caller's
// CREATIVEVAULT_* and mock host folder variables, and the host manifest's
// launcher sets its folders as fixed values. Nothing here reads or writes the
// user's own Chrome profile, the user level NativeMessagingHosts folder or
// ~/CreativeVault.

import { chromium } from '@playwright/test';
import { spawn } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { basename, dirname, join, relative, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';
import { installHost, EXTENSION_ID } from '../mock-host/install.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
export const BUILDS = { test: join(HERE, '../../dist-test'), release: join(HERE, '../../dist') };
export const CHROME = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
export { EXTENSION_ID };

/** The consent screen's version (CONSENT_VERSION in src/shared/storage.ts), read from the source so the two never differ. */
const CONSENT_VERSION = Number(/export const CONSENT_VERSION = (\d+);/.exec(readFileSync(join(HERE, '../../src/shared/storage.ts'), 'utf8'))?.[1]);
if (!Number.isInteger(CONSENT_VERSION)) throw new Error('CONSENT_VERSION not found in src/shared/storage.ts');

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** The real path of `path`, also for a path that does not exist yet (its nearest existing parent is resolved). */
export function resolvePath(path) {
  let head = path;
  const tail = [];
  while (!existsSync(head)) {
    const up = dirname(head);
    if (up === head) break;
    tail.unshift(basename(head));
    head = up;
  }
  return join(existsSync(head) ? realpathSync(head) : head, ...tail);
}

const inside = (child, parent) => {
  const rel = relative(parent, child);
  return rel === '' || (!rel.startsWith('..') && !isAbsolute(rel));
};

const HOME = resolvePath(homedir());
/** Folders a run must never use: the real Chrome data, library, support folder and iCloud Drive. */
export const FORBIDDEN = [
  'Library/Application Support/Google',
  'Library/Application Support/Chromium',
  'Library/Application Support/CreativeVault',
  'Library/Mobile Documents',
  'CreativeVault',
].map((p) => join(HOME, p));

/** The system temporary folders a profile may live in. None of them may hold the home folder. */
export function temporaryRoots() {
  const roots = [...new Set([tmpdir(), '/tmp'].map(resolvePath))];
  return roots.filter((root) => root !== '/' && !inside(HOME, root));
}

/** Throws unless `path` is outside every real folder a run must not touch. */
export function assertNotReal(path, what) {
  if (!path || !isAbsolute(path)) throw new Error(`${what} must be an absolute path, got ${JSON.stringify(path)}`);
  const real = resolvePath(path);
  for (const bad of FORBIDDEN) if (inside(real, bad) || inside(bad, real)) throw new Error(`${what} (${real}) is or holds ${bad}, a real folder. Use a temporary one.`);
  return real;
}

/** Throws unless `path` is a folder inside the system temporary folder, and not a real one. */
export function assertTemporary(path, what) {
  const real = assertNotReal(path, what);
  if (!temporaryRoots().some((root) => real !== root && inside(real, root))) {
    throw new Error(`${what} (${real}) is not inside the temporary folder (${temporaryRoots().join(' or ')}).`);
  }
  return real;
}

/**
 * The environment Chrome starts with: the caller's, without the variables
 * that would send the host's saves somewhere else (every CREATIVEVAULT_*
 * override and the mock host's folders). The host inherits it from Chrome.
 */
export function chromeEnv(env = process.env) {
  const out = { ...env };
  for (const key of Object.keys(out)) {
    if (key.startsWith('CREATIVEVAULT_') || key === 'CV_MOCK_LIBRARY' || key === 'CV_MOCK_SUPPORT_DIR') delete out[key];
  }
  return out;
}

/**
 * Waits for Chrome's DevToolsActivePort file (written into the profile when
 * Chrome is started with --remote-debugging-port=0) and returns the browser's
 * WebSocket endpoint. Throws as soon as `failed()` returns an error.
 */
async function devToolsEndpoint(userData, failed, timeout = 20000) {
  const file = join(userData, 'DevToolsActivePort');
  const until = Date.now() + timeout;
  while (Date.now() < until) {
    const failure = failed();
    if (failure) throw failure;
    if (existsSync(file)) {
      const [port, path] = readFileSync(file, 'utf8').split('\n').map((line) => line.trim());
      if (/^\d+$/.test(port ?? '') && path?.startsWith('/devtools/browser/')) return `ws://127.0.0.1:${port}${path}`;
    }
    await sleep(100);
  }
  throw new Error(`Chrome wrote no ${file} in ${timeout / 1000} s`);
}

/**
 * Starts Google Chrome on a temporary profile and loads the extension.
 *
 * @param {object} options
 * @param {string} options.library   The library the host writes to.
 * @param {string} options.support   The host's support folder (CREATIVEVAULT_SUPPORT_DIR).
 * @param {string} [options.host]    The host executable, for example a debug creativevault-host. Default: the mock host.
 * @param {'test' | 'release'} [options.build]  Default test.
 * @param {boolean} [options.headless]  Default true.
 * @param {string} [options.profile]  The --user-data-dir, inside the temporary folder. Default: a new one, deleted by close().
 * @param {[number, number]} [options.size]  The window size. Default 1440 by 900.
 * @param {number | null} [options.scale]  --force-device-scale-factor. Default 2 headless, the display's own headed.
 * @param {(dir: string, paths: { library: string, support: string }) => void} [options.hostSetup]
 *   Writes the host manifest itself into dir (the profile's NativeMessagingHosts), for the runs that check
 *   what happens when the app is not reachable.
 * @param {boolean} [options.otherCopy]  Loads a copy without the manifest key, so it gets another id, like an
 *   old copy loaded from another folder.
 * @param {boolean} [options.firstRun]  Keeps the first run state. Default false: the first run counts as done.
 * @param {boolean} [options.consent]  Agrees to the consent screen up front, as a person does before their first
 *   capture. Default true. False keeps the screen, so nothing can be captured until someone chooses Agree.
 * @param {string} [options.url]  The first tab. Default about:blank.
 * @param {string[]} [options.args]  More Chrome switches, such as --auto-accept-this-tab-capture for a run that shares a tab.
 */
export async function launchChrome({
  library,
  support,
  host,
  build = 'test',
  headless = true,
  profile,
  size = [1440, 900],
  scale,
  hostSetup,
  otherCopy = false,
  firstRun = false,
  consent = true,
  url = 'about:blank',
  args: extra = [],
}) {
  // Every check that needs no folder comes first, so a refusal leaves nothing behind.
  const dist = BUILDS[build];
  if (!dist) throw new Error(`build is test or release, got ${JSON.stringify(build)}`);
  if (!existsSync(join(dist, 'manifest.json'))) throw new Error(`No ${build} build in ${dist}. Run npm run ${build === 'test' ? 'build:test' : 'build'} first.`);
  assertNotReal(library, 'library');
  assertNotReal(support, 'support');
  if (profile) assertTemporary(profile, 'profile');

  const made = [];
  let chrome;
  let browser;
  const close = async () => {
    await browser?.close().catch(() => undefined);
    if (chrome && chrome.exitCode === null && chrome.signalCode === null) {
      const exited = new Promise((resolve) => chrome.once('exit', resolve));
      chrome.kill();
      await Promise.race([exited, sleep(5000)]);
    }
    // The profile (when the launcher made it) and the copy of the build go; the library and support folder stay.
    // Chrome's helper processes can still write into the profile for a moment after it exits, so removal retries.
    const left = [];
    for (const dir of made) {
      try {
        rmSync(dir, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
      } catch {
        left.push(dir);
      }
    }
    if (left.length) throw new Error(`Could not remove ${left.join(', ')}`);
  };

  try {
    const userData = profile ?? mkdtempSync(join(tmpdir(), 'cv-chrome-'));
    if (!profile) made.push(userData);
    assertTemporary(userData, 'profile');
    for (const dir of [library, support, userData]) mkdirSync(dir, { recursive: true });
    // A port file left by an earlier run on the same profile would point at a Chrome that is gone.
    rmSync(join(userData, 'DevToolsActivePort'), { force: true });

    // A copy of the build, so a rebuild during the run changes nothing and the test copy can be edited.
    const copies = mkdtempSync(join(tmpdir(), 'cv-extension-'));
    made.push(copies);
    const extension = join(copies, 'extension');
    cpSync(dist, extension, { recursive: true });
    if (build === 'test' || otherCopy) {
      const manifest = JSON.parse(readFileSync(join(extension, 'manifest.json'), 'utf8'));
      if (build === 'test') {
        manifest.permissions = [...manifest.permissions, 'tabs'];
        manifest.host_permissions = ['<all_urls>'];
      }
      if (otherCopy) delete manifest.key;
      writeFileSync(join(extension, 'manifest.json'), JSON.stringify(manifest, null, 2));
    }

    const hostsDir = join(userData, 'NativeMessagingHosts');
    if (hostSetup) hostSetup(hostsDir, { library, support });
    else installHost({ dir: hostsDir, library, executable: host, fixed: true, env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support } });

    const factor = scale === undefined ? (headless ? 2 : null) : scale;
    const args = [
      `--user-data-dir=${userData}`,
      ...(headless ? ['--headless=new'] : []),
      // Port 0: Chrome picks a free port and writes it to DevToolsActivePort, so no other browser can answer.
      '--remote-debugging-port=0',
      '--enable-unsafe-extension-debugging',
      '--no-first-run',
      '--no-default-browser-check',
      `--window-size=${size[0]},${size[1]}`,
      ...(factor ? [`--force-device-scale-factor=${factor}`] : []),
      ...extra,
      url,
    ];
    let failure;
    chrome = spawn(CHROME, args, { stdio: 'ignore', env: chromeEnv() });
    chrome.once('error', (e) => {
      failure ??= new Error(`Chrome could not start (${CHROME}): ${e.message}`);
    });
    chrome.once('exit', (code, signal) => {
      failure ??= new Error(`Chrome exited (${signal ?? `code ${code}`}) before it was ready`);
    });

    const endpoint = await devToolsEndpoint(userData, () => failure);
    browser = await chromium.connectOverCDP(endpoint);
    const cdp = await browser.newBrowserCDPSession();
    const { id } = await cdp.send('Extensions.loadUnpacked', { path: extension });
    if (!otherCopy && id !== EXTENSION_ID) throw new Error(`Unexpected extension id ${id}`);
    if (otherCopy && id === EXTENSION_ID) throw new Error('The copy without a key still got the usual id');
    const context = browser.contexts()[0];
    const isOurs = (w) => w.url().startsWith(`chrome-extension://${id}/`);
    const worker = context.serviceWorkers().find(isOurs) ?? (await context.waitForEvent('serviceworker', { predicate: isOurs, timeout: 15000 }));
    if (!firstRun) await worker.evaluate(() => chrome.storage.local.set({ firstRunDone: true }));
    if (consent) await worker.evaluate((version) => chrome.storage.local.set({ consent: version }), CONSENT_VERSION);
    // This harness drives Chrome as a debugging client, which a person never does; without this,
    // every tall part would stitch. Only the test build has the hook.
    await worker.evaluate(() => globalThis.__cvTest?.respectOtherClients(false));
    const version = await worker.evaluate(() => chrome.runtime.getManifest().version);
    return { browser, context, worker, id, version, pid: chrome.pid, profile: userData, extension, build, endpoint, close };
  } catch (e) {
    // A failed clean up must not hide why the start failed.
    await close().catch((c) => console.error(c.message));
    throw e;
  }
}
