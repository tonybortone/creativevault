#!/usr/bin/env node
// The technical test from docs/scope.md, step 0. Captures parts of pages with
// the built extension (no UI, through the cv:extract message), then measures
// what we want to learn: how clean and how big the code is, whether the CSS
// could be read as rules, which motion has a readable recipe, how big the
// files are, and how closely the saved code renders like the original.
//
//   npm run build && npm run techtest
//   npm run techtest -- --site https://example.com "body > div"
//   npm run techtest -- --no-fixtures --site <url> <selector> --site ...
//
// Results go to a temp folder (printed at the end): one folder per target
// with index.html, styles.css, screenshot.png, copy.png and capture.json,
// plus summary.md and results.json.

import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { chromium } from '@playwright/test';
import { serveFixtures } from '../test/e2e/server.ts';

const ROOT = fileURLToPath(new URL('../', import.meta.url));
const args = process.argv.slice(2);
const sites = [];
for (let i = 0; i < args.length; i++) if (args[i] === '--site') sites.push({ url: args[i + 1], selector: args[i + 2] ?? 'body', kind: 'section' });
const outIndex = args.indexOf('--out');
const OUT = outIndex >= 0 ? args[outIndex + 1] : join(tmpdir(), 'creativevault-techtest');
const withFixtures = !args.includes('--no-fixtures');

function prepareExtension(dir) {
  rmSync(dir, { recursive: true, force: true });
  // The test build: the technical test uses the cv:extract hook.
  cpSync(join(ROOT, 'dist-test'), dir, { recursive: true });
  const manifest = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8'));
  // Test only: the real extension gets page access from activeTab on a click.
  manifest.host_permissions = ['<all_urls>'];
  manifest.permissions = [...manifest.permissions, 'tabs'];
  writeFileSync(join(dir, 'manifest.json'), JSON.stringify(manifest, null, 2));
  return dir;
}

const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 60);
const kb = (n) => (n >= 1024 * 1024 ? `${(n / 1024 / 1024).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1024))} KB`);

/** Share of pixels that differ clearly between two PNGs, drawn at the size of the first. */
async function visualDiff(page, a, b) {
  return page.evaluate(
    async ([a, b]) => {
      const load = (src) => new Promise((res, rej) => Object.assign(new Image(), { onload() { res(this); }, onerror: rej, src }));
      const [ia, ib] = await Promise.all([load(a), load(b)]);
      const w = ia.naturalWidth;
      const h = ia.naturalHeight;
      const draw = (img) => {
        const c = new OffscreenCanvas(w, h);
        const ctx = c.getContext('2d');
        ctx.fillStyle = '#fff';
        ctx.fillRect(0, 0, w, h);
        ctx.drawImage(img, 0, 0);
        return ctx.getImageData(0, 0, w, h).data;
      };
      const da = draw(ia);
      const db = draw(ib);
      let off = 0;
      for (let i = 0; i < da.length; i += 4) {
        if (Math.abs(da[i] - db[i]) > 40 || Math.abs(da[i + 1] - db[i + 1]) > 40 || Math.abs(da[i + 2] - db[i + 2]) > 40) off++;
      }
      return { mismatch: off / (w * h), sizeA: [w, h], sizeB: [ib.naturalWidth, ib.naturalHeight] };
    },
    [a, b],
  );
}

async function main() {
  mkdirSync(OUT, { recursive: true });
  const extension = prepareExtension(join(OUT, '.extension'));
  const profile = join(OUT, '.profile');
  rmSync(profile, { recursive: true, force: true });

  const cross = await serveFixtures('127.0.0.1');
  const server = await serveFixtures('127.0.0.1', cross.origin);
  const targets = withFixtures
    ? [
        { name: 'fixture hero', url: `${server.origin}/landing.html`, selector: '#hero', kind: 'section' },
        { name: 'fixture feature grid', url: `${server.origin}/landing.html`, selector: '#features', kind: 'section' },
        { name: 'fixture pricing with form', url: `${server.origin}/landing.html`, selector: '#pricing', kind: 'section' },
        { name: 'fixture tall section', url: `${server.origin}/landing.html`, selector: '#tall', kind: 'section' },
        { name: 'fixture cross origin CSS', url: `${server.origin}/cross-origin.html`, selector: '#hero', kind: 'section' },
        { name: 'motion: CSS transition', url: `${server.origin}/motion.html`, selector: '#transition', kind: 'motion' },
        { name: 'motion: CSS keyframes', url: `${server.origin}/motion.html`, selector: '#keyframes', kind: 'motion' },
        { name: 'motion: Web Animations', url: `${server.origin}/motion.html`, selector: '#waapi', kind: 'motion' },
        { name: 'motion: requestAnimationFrame', url: `${server.origin}/motion.html`, selector: '#raf', kind: 'motion' },
      ]
    : [];
  for (const s of sites) targets.push({ name: new URL(s.url).hostname, ...s });

  const context = await chromium.launchPersistentContext(profile, {
    channel: 'chromium',
    headless: !process.env.HEADED,
    viewport: null,
    args: [`--disable-extensions-except=${extension}`, `--load-extension=${extension}`, '--window-size=1280,800', '--force-device-scale-factor=2'],
  });
  const sw = context.serviceWorkers()[0] ?? (await context.waitForEvent('serviceworker'));
  const page = context.pages()[0] ?? (await context.newPage());
  const results = [];

  for (const target of targets) {
    const dir = join(OUT, slug(target.name));
    mkdirSync(dir, { recursive: true });
    const row = { name: target.name, url: target.url, selector: target.selector };
    try {
      await page.bringToFront();
      await page.goto(target.url, { waitUntil: 'load', timeout: 45_000 });
      await page.waitForTimeout(1200);
      const exists = await page.locator(target.selector).count();
      if (!exists) throw new Error(`No element for ${target.selector}`);
      const tabId = await sw.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id, page.url());
      await sw.evaluate((tabId) => chrome.scripting.executeScript({ target: { tabId }, files: ['content.js'] }), tabId);
      const started = Date.now();
      const reply = await sw.evaluate(
        ({ tabId, selector, kind }) => chrome.tabs.sendMessage(tabId, { type: 'cv:extract', selector, kind, withImages: true }),
        { tabId, selector: target.selector, kind: target.kind },
      );
      row.wallMs = Date.now() - started;
      if (!reply?.ok) throw new Error(reply?.error ?? 'No reply');
      const { capture, shot } = reply;
      writeFileSync(join(dir, 'index.html'), capture.html);
      writeFileSync(join(dir, 'styles.css'), capture.css);
      if (shot.screenshot) writeFileSync(join(dir, 'screenshot.png'), Buffer.from(shot.screenshot.split(',')[1], 'base64'));
      const { html: _h, css: _c, ...meta } = capture;
      writeFileSync(join(dir, 'capture.json'), `${JSON.stringify({ ...meta, shot: { ...shot, screenshot: undefined } }, null, 2)}\n`);

      Object.assign(row, {
        title: capture.title,
        box: `${capture.box.width} × ${capture.box.height}`,
        htmlBytes: Buffer.byteLength(capture.html),
        cssBytes: Buffer.byteLength(capture.css),
        cssMode: capture.cssStats.mode,
        rulesMatched: capture.cssStats.rulesMatched,
        rulesScanned: capture.cssStats.rulesScanned,
        unreadableSheets: capture.cssStats.unreadable,
        coverage: capture.cssStats.coverage,
        elements: capture.cssStats.elements,
        fonts: capture.fonts.map((f) => f.family).join(', '),
        colours: capture.colours.length,
        motion: capture.motion.main ?? null,
        motionDetails: capture.motion.details.length,
        scriptedChanges: capture.motion.scriptedChanges,
        pngBytes: shot.pngBytes,
        webpBytes: shot.webpBytes,
        shot: shot.ok === false ? shot.error : `${shot.width} × ${shot.height}`,
        timings: capture.timings,
      });

      // Does the saved code look like the original? Original element via
      // Playwright, copy rendered from the saved files at the same width.
      if (target.kind === 'section') {
        try {
        const original = await page.locator(target.selector).first().screenshot({ animations: 'disabled', timeout: 10_000 });
        const copyPage = await context.newPage();
        await copyPage.goto(pathToFileURL(join(dir, 'index.html')).href, { waitUntil: 'load' });
        await copyPage.waitForTimeout(600);
        const copyLocator = copyPage.locator(target.selector).first();
        if (await copyLocator.count()) {
          const copy = await copyLocator.screenshot({ animations: 'disabled', timeout: 10_000 });
          writeFileSync(join(dir, 'copy.png'), copy);
          writeFileSync(join(dir, 'original.png'), original);
          const diff = await visualDiff(copyPage, `data:image/png;base64,${original.toString('base64')}`, `data:image/png;base64,${copy.toString('base64')}`);
          row.visualMismatch = Math.round(diff.mismatch * 1000) / 10;
          row.copySize = diff.sizeB.join(' × ');
          row.originalSize = diff.sizeA.join(' × ');
        }
        await copyPage.close();
        } catch (e) {
          // The capture worked; only the reference screenshot failed (busy pages).
          row.visualError = e instanceof Error ? e.message.split('\n')[0] : String(e);
        }
      }
    } catch (e) {
      row.error = e instanceof Error ? e.message.split('\n')[0] : String(e);
    }
    results.push(row);
    console.log(row.error ? `✗ ${row.name}: ${row.error}` : `✓ ${row.name}`);
  }

  await context.close();
  await server.close();
  await cross.close();
  rmSync(profile, { recursive: true, force: true });

  const lines = [
    '| Target | CSS | Rules used | HTML | CSS size | Screenshot (PNG, WebP) | Render difference | Capture time |',
    '| --- | --- | --- | --- | --- | --- | --- | --- |',
    ...results
      .filter((r) => !r.error && !r.name.startsWith('motion'))
      .map(
        (r) =>
          `| ${r.name} | ${r.cssMode}${r.unreadableSheets ? `, ${r.unreadableSheets} unreadable sheet` : ''} | ${r.cssMode === 'rules' ? `${r.rulesMatched} of ${r.rulesScanned}` : `${r.elements} elements`} | ${kb(r.htmlBytes)} | ${kb(r.cssBytes)} | ${kb(r.pngBytes)}, ${kb(r.webpBytes)} | ${r.visualMismatch ?? 'n/a'} % | ${r.timings.total} ms |`,
      ),
    '',
    '| Motion | Read as recipe | Duration | Easing | Trigger | Style changes in 0.8 s |',
    '| --- | --- | --- | --- | --- | --- |',
    ...results
      .filter((r) => !r.error && r.name.startsWith('motion'))
      .map((r) => `| ${r.name.replace('motion: ', '')} | ${r.motion?.duration ? 'yes' : 'no'} | ${r.motion?.duration ?? ''} ${r.motion?.duration ? 'ms' : ''} | ${r.motion?.easing ?? ''} | ${r.motion?.trigger ?? ''} | ${r.scriptedChanges} |`),
    ...results.filter((r) => r.error).map((r) => `\nFailed: ${r.name} (${r.url}): ${r.error}`),
    '',
  ];
  writeFileSync(join(OUT, 'summary.md'), lines.join('\n'));
  writeFileSync(join(OUT, 'results.json'), `${JSON.stringify(results, null, 2)}\n`);
  console.log(`\n${lines.join('\n')}\nResults: ${OUT}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
