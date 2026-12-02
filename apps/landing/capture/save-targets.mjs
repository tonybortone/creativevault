// Step 2 of the capture: saves every target in targets.json with the real extension, the way a person does, into
// the temporary library. Headless Google Chrome on a temporary profile through the extension's shared launcher
// (apps/extension/test/sites/launch.mjs), the test build, and the debug host on $CREATIVEVAULT_LIBRARY and
// $CREATIVEVAULT_SUPPORT_DIR. Started by save-targets.sh, which sources env.sh.
//
// Writes $CV/targets.saved.json ({ target: { save, space, spaceName } }) and, in $CV/raw, a 2x screenshot of each
// saved receipt (reference only) and the font receipt's "Aa" tile (receipt-fonts-aa.png), which the landing shows
// because the page cannot load the save's font.

import { existsSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { launchChrome } from '../../extension/test/sites/launch.mjs';
import { driver, sleep } from './drive.mjs';
import { assertFenced } from './fence.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const ROOT = join(HERE, '../../..');
const env = assertFenced();
const CV = env.CV;
const LIBRARY = env.CREATIVEVAULT_LIBRARY;
const SUPPORT = env.CREATIVEVAULT_SUPPORT_DIR;
const HOST = process.env.CV_HOST || join(ROOT, 'apps/mac/.build/debug/creativevault-host');
if (!existsSync(HOST)) throw new Error(`No debug host at ${HOST}. Run swift build in apps/mac.`);
const { targets } = JSON.parse(readFileSync(join(HERE, 'targets.json'), 'utf8'));
const ONLY = (process.env.CAPTURE_ONLY ?? '').split(',').filter(Boolean);
const savedPath = join(CV, 'targets.saved.json');
const saved = existsSync(savedPath) ? JSON.parse(readFileSync(savedPath, 'utf8')) : {};

/** Every save folder in the library: { dir, id, space }. */
function saves() {
  const out = [];
  const walk = (dir, space, depth) => {
    for (const name of readdirSync(dir, { withFileTypes: true })) {
      if (!name.isDirectory() || name.name.startsWith('.')) continue;
      const path = join(dir, name.name);
      if (existsSync(join(path, 'save.json'))) out.push({ dir: path, id: JSON.parse(readFileSync(join(path, 'save.json'), 'utf8')).id, space });
      else if (depth < 2) walk(path, space, depth + 1);
    }
  };
  for (const space of readdirSync(join(LIBRARY, 'spaces'), { withFileTypes: true })) {
    if (space.isDirectory()) walk(join(LIBRARY, 'spaces', space.name), space.name, 0);
  }
  return out;
}

const spaceName = (folder) => JSON.parse(readFileSync(join(LIBRARY, 'spaces', folder, 'space.json'), 'utf8')).name;

const run = await launchChrome({ library: LIBRARY, support: SUPPORT, host: HOST, build: 'test', headless: true, size: [1440, 900] });
const { context } = run;

const { link, saveTo, outcome, declineCookies, pick, found } = driver(run);

const page = await context.newPage();
await page.setViewportSize({ width: 1440, height: 900 });
try {
  for (const target of targets) {
    if (ONLY.length ? !ONLY.includes(target.id) : saved[target.id]) continue;
    // reducedMotion: "reduce" asks the site for reduced motion, which stops a moving band (the spark icon's ticker)
    // so the picker can point at it. The saved file is the same either way.
    await page.emulateMedia({ reducedMotion: target.reducedMotion ?? 'no-preference' });
    await page.goto(target.url, { waitUntil: 'domcontentloaded', timeout: 45000 });
    await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
    await sleep(2000);
    await declineCookies(page);
    if (target.follow) {
      const href = await page.evaluate((source) => [...document.querySelectorAll('a[href]')].map((a) => a.href).find((h) => new RegExp(source).test(h)) ?? null, target.follow);
      if (!href) throw new Error(`${target.id}: no link matching ${target.follow}`);
      await page.goto(href, { waitUntil: 'domcontentloaded', timeout: 45000 });
      await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
      await sleep(2000);
      await declineCookies(page);
    }
    const before = new Set(saves().map((s) => s.id));
    if (target.mode === 'link') await link(page);
    else if (target.mode === 'fonts' || target.mode === 'colours') await found(page, target);
    else await pick(page, target);
    await saveTo(page, target.space);
    const card = await outcome(page);
    await card.screenshot({ path: join(CV, 'raw', `receipt-${target.id}.png`) });
    if (target.mode === 'fonts') await card.locator('.cv-saved-thumb').screenshot({ path: join(CV, 'raw', 'receipt-fonts-aa.png') });
    const text = (await card.innerText()).replace(/\s+/g, ' ').trim();
    // The library is the truth: the one new save folder.
    let made = [];
    for (let i = 0; i < 40 && !made.length; i++) {
      made = saves().filter((s) => !before.has(s.id));
      if (!made.length) await sleep(250);
    }
    if (made.length !== 1) throw new Error(`${target.id}: expected one new save, found ${made.length}`);
    if (spaceName(made[0].space) !== target.space) throw new Error(`${target.id}: saved to ${spaceName(made[0].space)}, not ${target.space}`);
    saved[target.id] = { save: made[0].id, space: made[0].space, spaceName: spaceName(made[0].space), url: page.url(), receipt: text };
    writeFileSync(savedPath, `${JSON.stringify(saved, null, 2)}\n`);
    console.log(`saved ${target.id.padEnd(8)} ${made[0].id} in ${saved[target.id].spaceName}: ${text}`);
    await page.keyboard.press('Escape').catch(() => undefined);
    await sleep(600);
  }
} catch (e) {
  await page.screenshot({ path: join(CV, 'raw', 'save-targets-fail.png') }).catch(() => undefined);
  throw e;
} finally {
  await run.close();
}
