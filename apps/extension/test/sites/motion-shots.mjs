// Screenshots of the capture bar, the save card and the popup, in light and
// dark, for design review of the motion work: the bar at full width, a little
// narrow (the instant actions as icons), narrow (icons only) and folded into
// More, hover states, Save to, the save card as
// its bar fills (sampled while a real save runs on the mock host), the success
// moment, the receipt, the popup, and two contact sheets (the save fill and
// the bar's sliding pill), and the receipt after Esc right after a save. Not
// part of npm test.
//
//   MOTION_SHOTS=<folder> [MOTION_LABEL=after] [MOTION_SITE=https://stripe.com/] [MOTION_HEADED=1] [MOTION_SCALE=1] npm run build:test && node test/sites/motion-shots.mjs
//
// Chrome starts through launch.mjs on a temporary profile with the test
// build, and the mock host writes into a temporary library that is deleted
// at the end. Only MOTION_SHOTS/<label> stays.

import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { launchChrome, sleep, EXTENSION_ID } from './launch.mjs';

const OUT = process.env.MOTION_SHOTS;
const LABEL = process.env.MOTION_LABEL || 'after';
const SITE = process.env.MOTION_SITE ?? 'https://stripe.com/';
const HEADED = process.env.MOTION_HEADED === '1';
if (!OUT) {
  console.error('Set MOTION_SHOTS to a folder.');
  process.exit(2);
}

const FIXTURES = fileURLToPath(new URL('../fixtures/', import.meta.url));
const shots = join(OUT, LABEL);
const run = mkdtempSync(join(tmpdir(), 'cv-motion-shots-'));
const library = join(run, 'library');
const support = join(run, 'support');
for (const dir of [shots, library, support]) mkdirSync(dir, { recursive: true });
// Two spaces, so Save to shows.
for (const [folder, name, colour] of [['moodboard', 'Moodboard', 'pink'], ['inspiration', 'Inspiration', 'blue']]) {
  mkdirSync(join(library, 'spaces', folder), { recursive: true });
  writeFileSync(join(library, 'spaces', folder, 'space.json'), `${JSON.stringify({ name, colour, created: '2026-11-14T00:00:00Z' })}\n`);
}

const server = createServer((req, res) => {
  const path = decodeURIComponent(new URL(req.url ?? '/', 'http://x').pathname);
  const file = normalize(join(FIXTURES, path === '/' ? 'landing.html' : path));
  if (!file.startsWith(FIXTURES)) return void res.writeHead(403).end();
  try {
    const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png' };
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' }).end(readFileSync(file));
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const fixture = `http://127.0.0.1:${server.address().port}/landing.html`;

let chrome;
const ui = (page) => ({
  /** Runs `fn` with our shadow root (open in the test build). */
  eval: (fn, arg) => page.evaluate(([src, a]) => new Function('root', 'arg', `return (${src})(root, arg)`)(document.querySelector('[data-creativevault]')?.shadowRoot, a), [fn.toString(), arg]),
});

try {
  chrome = await launchChrome({ library, support, headless: !HEADED, size: [1440, 900], scale: Number(process.env.MOTION_SCALE) || 2 });
  const { context, worker, browser } = chrome;

  const tabIdFor = (page) => worker.evaluate(async (u) => (await chrome.tabs.query({})).find((t) => t.url === u)?.id ?? null, page.url());
  const popupFor = async (page, scheme) => {
    const popup = await context.newPage();
    await popup.emulateMedia({ colorScheme: scheme });
    await popup.setViewportSize({ width: 320, height: 260 });
    await popup.goto(`chrome-extension://${EXTENSION_ID}/popup/index.html?tab=${await tabIdFor(page)}`);
    await popup.locator('#app:not([aria-busy])').waitFor({ timeout: 15000 });
    return popup;
  };
  const startPicking = async (page, scheme) => {
    const popup = await popupFor(page, scheme);
    const closed = popup.waitForEvent('close', { timeout: 15000 });
    await popup.locator('[data-testid="pick"]').click();
    await closed;
    await page.bringToFront();
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
  };
  const save = async (page, name, clip) => {
    await page.screenshot({ path: join(shots, `${name}.png`), ...(clip ? { clip } : {}) });
    console.log(`  ${name}.png`);
  };
  const barClip = async (page, pad = 56) => {
    const r = await ui(page).eval((root) => {
      const b = root.querySelector('[data-testid="cv-bar"]').getBoundingClientRect();
      return { x: b.x, y: b.y, w: b.width, h: b.height };
    });
    const vw = page.viewportSize().width;
    const x = Math.max(0, r.x - pad);
    return { x, y: Math.max(0, r.y - pad - 24), width: Math.min(vw - x, r.w + pad * 2), height: r.h + pad * 2 + 24 };
  };
  const cardClip = async (page) => {
    const r = await ui(page).eval((root) => {
      const c = root.querySelector('[data-testid="cv-progress"]')?.getBoundingClientRect();
      return c ? { x: c.x, y: c.y, w: c.width, h: c.height } : null;
    });
    if (!r) return null;
    // Room above for the card to rise when the bar comes back, and for the receipt.
    const vp = page.viewportSize();
    const x = Math.max(0, vp.width - 400);
    const y = Math.max(0, r.y - 96);
    return { x, y, width: vp.width - x, height: vp.height - y };
  };
  /** Several frames into one picture, with their captions, drawn by Chrome. */
  const contactSheet = async (name, frames, scheme) => {
    const page = await context.newPage();
    await page.emulateMedia({ colorScheme: scheme });
    const cells = frames.map((f) => `<figure><img src="data:image/png;base64,${f.png.toString('base64')}"><figcaption>${f.caption}</figcaption></figure>`).join('');
    await page.setContent(`<!doctype html><style>
      body { margin: 0; padding: 24px; font: 13px/1.4 -apple-system, system-ui; background: ${scheme === 'dark' ? '#111' : '#f4f4f5'}; color: ${scheme === 'dark' ? '#ddd' : '#333'}; }
      main { display: grid; grid-template-columns: repeat(${Math.min(4, frames.length)}, max-content); gap: 16px; }
      figure { margin: 0; } img { display: block; width: ${frames[0]?.width ?? 360}px; border-radius: 8px; } figcaption { margin-top: 6px; }
    </style><main>${cells}</main>`);
    await page.locator('main').screenshot({ path: join(shots, `${name}.png`) });
    console.log(`  ${name}.png`);
    await page.close();
  };

  for (const scheme of ['light', 'dark']) {
    for (const [where, url] of [['fixture', fixture], ...(SITE ? [['site', SITE]] : [])]) {
      console.log(`${scheme} ${where}`);
      const page = await context.newPage();
      await page.setViewportSize({ width: 1440, height: 900 });
      await page.emulateMedia({ colorScheme: scheme });
      await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 }).catch(() => undefined);
      await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
      await sleep(1200);
      const cdp = await context.newCDPSession(page);
      await cdp.send('Animation.enable');

      // The popup for this page.
      const popup = await popupFor(page, scheme);
      await sleep(400);
      await popup.screenshot({ path: join(shots, `${scheme}-${where}-popup.png`) });
      console.log(`  ${scheme}-${where}-popup.png`);
      await popup.close();

      await startPicking(page, scheme);
      const target = await page.evaluate(() => {
        const h = [...document.querySelectorAll('h1, h2, section, main > div')].find((e) => {
          const r = e.getBoundingClientRect();
          return r.width > 160 && r.top > 60 && r.bottom < innerHeight - 200;
        });
        if (!h) return null;
        const r = h.getBoundingClientRect();
        return { x: r.left + Math.min(r.width / 2, 220), y: r.top + r.height / 2 };
      });
      if (target) await page.mouse.move(target.x, target.y, { steps: 4 });
      await sleep(600);
      await save(page, `${scheme}-${where}-1-picking`);
      await save(page, `${scheme}-${where}-2-bar-full`, await barClip(page));
      // Where the bar and its mode cells sit: whole pixels, 96 px cells.
      console.log('  bar', JSON.stringify(await ui(page).eval((root) => {
        const bar = root.querySelector('[data-testid="cv-bar"]');
        const r = (el) => { const b = el.getBoundingClientRect(); return [b.x, b.width]; };
        return { bar: r(bar), modes: [...bar.querySelectorAll('.cv-bar-modes > button')].map((b) => [...r(b), b.scrollWidth > b.clientWidth]) };
      })));

      // Hover and focus states on the bar.
      const area = page.getByTestId('cv-bar').locator('[data-item="area"]');
      const box = await area.boundingBox();
      if (box) {
        await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2, { steps: 3 });
        await sleep(450);
        await save(page, `${scheme}-${where}-3-bar-hover`, await barClip(page));
      }

      if (where === 'fixture') {
        // The sliding pill, slowed to a tenth so the frames show its path.
        await cdp.send('Animation.setPlaybackRate', { playbackRate: 0.1 });
        const frames = [];
        const clip = await barClip(page, 16);
        await page.keyboard.press('3');
        const t0 = Date.now();
        while (Date.now() - t0 < 3000 && frames.length < 8) {
          frames.push({ png: await page.screenshot({ clip }), caption: `${Math.round((Date.now() - t0) / 10)} ms`, width: Math.round(clip.width) });
          await sleep(220);
        }
        await cdp.send('Animation.setPlaybackRate', { playbackRate: 1 });
        await contactSheet(`${scheme}-sheet-sliding-pill`, frames, scheme);
        await page.keyboard.press('1');
        await sleep(400);
      }

      // Narrower windows: the instant actions as icons, icons only, then folded into More with its menu open.
      for (const width of [900, 600, 340]) {
        await page.setViewportSize({ width, height: 900 });
        await sleep(500);
        const fit = await ui(page).eval((root) => {
          const b = root.querySelector('[data-testid="cv-bar"]');
          return b.hasAttribute('data-folded') ? 'folded' : b.hasAttribute('data-compact') ? 'narrow' : b.hasAttribute('data-short') ? 'short' : 'full';
        });
        await save(page, `${scheme}-${where}-4-bar-${fit}-${width}`, await barClip(page, 24));
      }
      const more = page.getByTestId('cv-bar').locator('[data-item="more"]');
      if (await more.isVisible().catch(() => false)) {
        await more.click();
        await sleep(400);
        const clip = await barClip(page, 24);
        await save(page, `${scheme}-${where}-4-bar-more-open`, { ...clip, y: Math.max(0, clip.y - 160), height: clip.height + 160 });
        await page.keyboard.press('Escape');
      }
      await page.setViewportSize({ width: 1440, height: 900 });
      await sleep(400);
      await page.getByTestId('cv-bar').locator('[data-item="section"]').click();
      if (target) await page.mouse.move(target.x + 2, target.y + 2, { steps: 2 });
      await sleep(300);

      // Save to, then the save: frames of the card while its bar fills.
      if (target) await page.mouse.move(target.x, target.y, { steps: 2 });
      await sleep(300);
      await page.keyboard.press('Enter');
      const picker = page.getByTestId('cv-space-picker');
      if (await picker.getByRole('option').first().waitFor({ timeout: 8000 }).then(() => true, () => false)) {
        await sleep(450);
        await save(page, `${scheme}-${where}-5-save-to`);
        await page.keyboard.press('Enter');
        const frames = [];
        const t0 = Date.now();
        let clip = null;
        let savedAt = 0;
        while (Date.now() - t0 < 12000) {
          const state = await ui(page).eval((root) => {
            const card = root.querySelector('[data-testid="cv-progress"]');
            const bar = card?.querySelector('[role="progressbar"]');
            return card ? { state: card.getAttribute('data-state'), fill: card.getAttribute('data-fill'), value: bar?.getAttribute('aria-valuenow') ?? null } : null;
          });
          if (state) {
            clip ??= await cardClip(page);
            if (clip) frames.push({ png: await page.screenshot({ clip }), caption: `${Date.now() - t0} ms · ${state.state ?? 'saving'}${state.fill ? ` · ${state.fill}` : ''}${state.value !== null ? ` · ${state.value}%` : ''}`, value: Number(state.value), state, width: 300 });
            if (state.state === 'saved' && !savedAt) savedAt = Date.now();
            if (savedAt && Date.now() - savedAt > 500) break;
          }
          await sleep(40);
        }
        // The frames nearest 0, 40, 80 and 100 percent, the success moment and the receipt.
        const pick = (want) => frames.filter((f) => f.state.state !== 'saved').reduce((best, f) => (best && Math.abs(best.value - want) <= Math.abs(f.value - want) ? best : f), null);
        const marks = [
          ['0', pick(0)],
          ['40', pick(40)],
          ['80', pick(80)],
          ['100', frames.find((f) => f.value >= 100 && f.state.state !== 'saved')],
          // The success moment once its check has drawn in: the last frame before the receipt.
          ['success', frames.filter((f) => f.state.fill === 'full').at(-1)],
          ['receipt', frames.at(-1)],
        ];
        for (const [mark, f] of marks) {
          if (!f) continue;
          writeFileSync(join(shots, `${scheme}-${where}-6-card-${mark}.png`), f.png);
          console.log(`  ${scheme}-${where}-6-card-${mark}.png (${f.caption})`);
        }
        if (where === 'fixture' && frames.length) {
          const step = Math.max(1, Math.floor(frames.length / 12));
          await contactSheet(`${scheme}-sheet-save-fill`, frames.filter((_, i) => i % step === 0 || i === frames.length - 1).slice(0, 16), scheme);
        }
        // Esc right after the next save lands: picking ends at once, and the receipt still shows.
        if (where === 'fixture' && target) {
          await sleep(1500);
          await page.mouse.move(target.x, target.y + 4, { steps: 2 });
          await sleep(300);
          await page.keyboard.press('Enter');
          if (await picker.getByRole('option').first().waitFor({ timeout: 8000 }).then(() => true, () => false)) {
            await page.keyboard.press('Enter');
            const t0 = Date.now();
            while (Date.now() - t0 < 8000 && !(await ui(page).eval((root) => root?.querySelector('[data-testid="cv-progress"][data-landed]') !== null))) await sleep(20);
            await page.keyboard.press('Escape');
            const clip = await cardClip(page);
            const t1 = Date.now();
            while (Date.now() - t1 < 3000 && !(await ui(page).eval((root) => root?.querySelector('[data-testid="cv-progress"][data-state="saved"]') !== null))) await sleep(20);
            console.log(`  receipt ${Date.now() - t1} ms after Esc`);
            // Long enough for the preview to land in the thumbnail.
            await sleep(1200);
            console.log('  thumbnail landed:', await ui(page).eval((root) => !root?.querySelector('.cv-saved-thumb[data-landing]')));
            if (clip) await save(page, `${scheme}-${where}-7-esc-receipt`, clip);
          }
        }
      } else console.log('  no Save to');
      await page.keyboard.press('Escape').catch(() => undefined);
      await page.close();
    }
  }
  void browser;
} finally {
  await chrome?.close().catch((e) => console.error(e.message));
  server.close();
  rmSync(run, { recursive: true, force: true });
}
