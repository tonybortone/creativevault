// One real end to end check: save the hero of notion.com (the headline, the
// line under it, the buttons and the hero picture, as one part) with the
// extension and the real debug host, and show that the save holds exactly
// that part of the page. Not part of npm test: it needs the network, Google
// Chrome and a built debug host.
//
//   CV_REAL_HOST=<debug creativevault-host> [NOTION_SHOTS=<folder>] npm run test:notion
//
// The library and support folder live in <system temporary folder>/cv-notion-test
// and stay after the run, so the app can open the library afterwards; only
// the launcher's own Chrome profile is deleted. One space, Inspiration. The
// free saves count in the support folder starts again on every run, so the
// 21st run is not refused as a trial that has ended.
//
// What it writes in cv-notion-test:
//   reference.png  a plain CDP screenshot of the hero's box, taken before
//                  picking (what the page showed), fixed and sticky elements
//                  around it hidden as the capture hides them
//   saved-box.png  the save's screenshot.png cut at the save's box
//   report.json    the save's folder, kind, title and box, the sizes, and
//                  whether the save and the reference match
// NOTION_SHOTS, when set, gets copies of reference.png, screenshot.png,
// saved-box.png and preview.webp.

import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { startChrome, sleep } from './harness.mjs';
import { compare, cropTo, describe, hideFloating, imageSize, near, outline, planPick, round, showFloating } from './measure.mjs';

const HOST = process.env.CV_REAL_HOST;
if (!HOST) {
  console.error('Set CV_REAL_HOST to a built debug creativevault-host.');
  process.exit(2);
}
// The CREATIVEVAULT_* overrides only work in debug builds: a release host would write to the real library.
if (!/\/\.build\/(?:[^/]+\/)?debug\/creativevault-host$/.test(HOST) || !existsSync(HOST)) {
  console.error(`CV_REAL_HOST must be a debug build (…/.build/debug/creativevault-host) that exists, got ${HOST}`);
  process.exit(2);
}
const SITE = 'https://www.notion.com/';
const OUT = join(tmpdir(), 'cv-notion-test');
const SHOTS = process.env.NOTION_SHOTS;
const SPACE = { name: 'Inspiration', folder: 'inspiration', colour: 'blue' };
/** The picker's outline sits this far outside the element (highlight.ts OUTSET). */
const OUTSET = 4;

/**
 * The hero: the smallest ancestor of the first visible headline that also
 * holds a line of text after it, a link or button, and a picture. Runs in the page.
 */
function findHero() {
  const visible = (e) => {
    const r = e.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && getComputedStyle(e).visibility !== 'hidden';
  };
  const h1 = [...document.querySelectorAll('h1')].find((h) => visible(h) && h.getBoundingClientRect().top < innerHeight);
  if (!h1) return { error: 'no visible h1 in the first screen' };
  const top = h1.getBoundingClientRect().top;
  const text = (e) => (e.textContent ?? '').replace(/\s+/g, ' ').trim();
  for (let el = h1.parentElement; el && el !== document.body; el = el.parentElement) {
    const r = el.getBoundingClientRect();
    if (r.width < innerWidth * 0.5) continue;
    const line = [...el.querySelectorAll('p, h2')].find((p) => !p.contains(h1) && visible(p) && text(p).length > 20 && p.getBoundingClientRect().top >= top);
    const actions = [...el.querySelectorAll('a[href], button')].filter((a) => visible(a) && text(a).length > 1 && a.getBoundingClientRect().top >= top);
    const picture = [...el.querySelectorAll('img, picture, video, canvas, svg')].find((m) => {
      const mr = m.getBoundingClientRect();
      return visible(m) && mr.width >= 200 && mr.height >= 120;
    });
    if (!line || !actions.length || !picture) continue;
    // Never the whole page: a hero is at most two and a half windows tall.
    if (r.height > innerHeight * 2.5) return { error: `the smallest block with a line, a button and a picture is ${Math.round(r.height)} px tall (${el.tagName.toLowerCase()})` };
    return {
      el,
      point: h1,
      parts: {
        headline: text(h1).slice(0, 120),
        line: text(line).slice(0, 160),
        actions: actions.slice(0, 4).map((a) => text(a).slice(0, 40)),
        picture: { tag: picture.tagName.toLowerCase(), src: picture.currentSrc || picture.getAttribute('src') || null },
      },
    };
  }
  return { error: 'no ancestor of the h1 holds a line under it, a button and a picture' };
}

const report = { site: SITE, at: new Date().toISOString(), host: HOST, out: OUT };
// The debug host counts saves in the support folder (licence-test.json; licence.json for older
// hosts). A run is one save, so the count starts again here.
for (const name of ['licence-test.json', 'licence.json']) rmSync(join(OUT, 'support', name), { force: true });
const chrome = await startChrome({ out: OUT, host: HOST, space: SPACE, size: [1440, 900] });
const { context, spaceDir } = chrome;
const folders = () => new Set(readdirSync(spaceDir).filter((f) => existsSync(join(spaceDir, f, 'save.json'))));
let page;
let checker;

// From here on, whatever fails, the finally below writes the report and closes Chrome.
try {
  checker = await context.newPage();
  report.chrome = chrome.browser.version();
  report.extension = chrome.version;
  page = await context.newPage();
  await page.goto(SITE, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await page.waitForLoadState('load', { timeout: 30000 }).catch(() => undefined);
  await page.waitForLoadState('networkidle', { timeout: 15000 }).catch(() => undefined);
  await sleep(2500);
  // Never accepts: reject or necessary only, when a banner offers it.
  await chrome.declineCookies(page);
  await page.evaluate(() => window.scrollTo({ left: 0, top: 0, behavior: 'instant' }));
  await page.mouse.move(2, 2);
  await sleep(2000);

  // 1. The hero, and what the page showed there.
  const found = await page.evaluateHandle(findHero);
  const error = await (await found.getProperty('error')).jsonValue();
  if (error) throw new Error(`No hero: ${error}`);
  const el = (await found.getProperty('el')).asElement();
  const point = (await found.getProperty('point')).asElement();
  report.hero = await (await found.getProperty('parts')).jsonValue();
  const meant = await el.evaluate(describe);
  report.hero.element = { tag: meant.tag, id: meant.id, classes: meant.classes.slice(0, 200), rect: meant.page };

  await el.evaluate(hideFloating);
  await sleep(200);
  const cdp = await context.newCDPSession(page);
  const beyond = meant.rect.y < 0 || meant.rect.y + meant.rect.height > meant.viewport.height;
  const { data } = await cdp.send('Page.captureScreenshot', {
    format: 'png',
    clip: { x: meant.page.x, y: meant.page.y, width: meant.rect.width, height: meant.rect.height, scale: 1 },
    captureBeyondViewport: beyond,
  });
  await cdp.detach();
  await page.evaluate(showFloating);
  await page.evaluate(({ x, y }) => window.scrollTo({ left: x, top: y, behavior: 'instant' }), meant.scroll);
  await sleep(300);
  const referencePath = join(OUT, 'reference.png');
  writeFileSync(referencePath, Buffer.from(data, 'base64'));
  report.reference = { path: referencePath, size: await imageSize(checker, data, 'image/png') };

  // 2. Pick it as a person does: pointer on the headline, ↑ until the outline is on the hero, Enter.
  await chrome.runFromPopup(page, 'pick');
  await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
  await sleep(200);
  const plan = await el.evaluate(planPick, { mode: 'section', point });
  if (!plan) throw new Error('No spot on the hero the pointer can reach');
  report.pick = { x: round(plan.x, 0), y: round(plan.y, 0), ups: plan.ups };
  await page.mouse.move(plan.x, plan.y, { steps: 5 });
  await sleep(350);
  for (let i = 0; i < plan.ups; i++) {
    await page.keyboard.press('ArrowUp');
    await sleep(90);
  }
  let shown = null;
  for (let i = 0; i < 30; i++) {
    await sleep(120);
    const now = await page.evaluate(outline);
    if (shown && now && ['x', 'y', 'width', 'height'].every((k) => near(now[k], shown[k], 0.3))) break;
    shown = now;
  }
  const nowRect = await el.evaluate((e) => {
    const r = e.getBoundingClientRect();
    return { x: r.left, y: r.top, width: r.width, height: r.height };
  });
  report.outline = {
    ok: Boolean(shown) && ['x', 'y'].every((k) => near(shown[k], nowRect[k] - OUTSET, 1.5)) && ['width', 'height'].every((k) => near(shown[k], nowRect[k] + OUTSET * 2, 1.5)),
    label: shown?.label ?? null,
  };
  if (!report.outline.ok) throw new Error(`The outline is not on the hero: ${JSON.stringify(shown)} against ${JSON.stringify(nowRect)}`);
  const before = folders();
  await page.keyboard.press('Enter');
  await chrome.saveTo(page);
  const told = await chrome.outcome(page);
  report.told = told.text;
  await sleep(800);
  const added = [...folders()].filter((f) => !before.has(f));
  if (added.length !== 1) throw new Error(`Expected one new save, found ${added.length} (${told.text})`);

  // 3. What the save holds.
  const dir = join(spaceDir, added[0]);
  const save = JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8'));
  const box = save.box ?? {};
  report.save = { folder: dir, kind: save.kind, title: save.title, box, files: readdirSync(dir).sort() };
  report.boxMatchesHero = near(box.width ?? -1, meant.rect.width, 1.5) && near(box.height ?? -1, meant.rect.height, 1.5) && near((box.x ?? 0) + (box.scrollX ?? 0), meant.page.x, 2) && near((box.y ?? 0) + (box.scrollY ?? 0), meant.page.y, 2);

  const shot = readFileSync(join(dir, 'screenshot.png')).toString('base64');
  const shotSize = await imageSize(checker, shot, 'image/png');
  const scale = shotSize.width / box.viewportWidth;
  report.screenshot = { path: join(dir, 'screenshot.png'), size: shotSize, scale, what: 'the visible page when it was saved; the box says where the hero is in it' };
  // The box cut out of screenshot.png (the part of it inside the window).
  const inView = { x: Math.max(0, box.x), y: Math.max(0, box.y) };
  inView.width = Math.min(box.viewportWidth, box.x + box.width) - inView.x;
  inView.height = Math.min(box.viewportHeight, box.y + box.height) - inView.y;
  const cut = await cropTo(checker, shot, inView, { width: box.viewportWidth });
  const savedBoxPath = join(OUT, 'saved-box.png');
  writeFileSync(savedBoxPath, Buffer.from(cut, 'base64'));
  const cutSize = await imageSize(checker, cut, 'image/png');
  const whole = inView.width === box.width && inView.height === box.height;
  report.savedBox = { path: savedBoxPath, size: cutSize, wholeHeroInWindow: whole };
  report.sizeMatches = whole ? near(cutSize.width, report.reference.size.width, 2) && near(cutSize.height, report.reference.size.height, 2) : null;
  // Likeness of the cut against the same part of the reference.
  const rk = report.reference.size.width / box.width;
  const likeness = await compare(checker, {
    ref: data,
    refType: 'image/png',
    refCrop: { x: (inView.x - box.x) * rk, y: (inView.y - box.y) * rk, w: inView.width * rk, h: inView.height * rk },
    saved: cut,
    savedType: 'image/png',
  });
  report.savedBox.similarity = round(likeness.similarity, 3);
  report.savedBox.ncc = round(likeness.ncc, 3);

  const previewPath = join(dir, 'preview.webp');
  if (existsSync(previewPath)) {
    const preview = readFileSync(previewPath).toString('base64');
    const size = await imageSize(checker, preview, 'image/webp');
    const k = size.width / (meant.rect.width + meant.pad.x * 2);
    const crop = { x: meant.pad.x * k, y: meant.pad.y * k, w: size.width - 2 * meant.pad.x * k, h: size.height - 2 * meant.pad.y * k };
    const vs = await compare(checker, { ref: data, refType: 'image/png', saved: preview, savedType: 'image/webp', savedCrop: crop });
    report.preview = { path: previewPath, size, shape: round(vs.savedAspect / vs.refAspect, 3), similarity: round(vs.similarity, 3), ncc: round(vs.ncc, 3) };
  }

  if (SHOTS) {
    mkdirSync(SHOTS, { recursive: true });
    copyFileSync(referencePath, join(SHOTS, 'reference.png'));
    copyFileSync(join(dir, 'screenshot.png'), join(SHOTS, 'screenshot.png'));
    copyFileSync(savedBoxPath, join(SHOTS, 'saved-box.png'));
    if (existsSync(previewPath)) copyFileSync(previewPath, join(SHOTS, 'preview.webp'));
    report.copiedTo = SHOTS;
  }
  report.ok = report.outline.ok && report.boxMatchesHero && report.sizeMatches !== false;
} catch (e) {
  report.ok = false;
  report.error = e.message.split('\n')[0];
  await page?.screenshot({ path: join(OUT, 'fail.png') }).catch(() => undefined);
} finally {
  await page?.keyboard.press('Escape').catch(() => undefined);
  writeFileSync(join(OUT, 'report.json'), `${JSON.stringify(report, null, 2)}\n`);
  // Only the launcher's own profile goes; the library and support folder stay for the app.
  await chrome.close();
}

const r = report;
console.log(`${r.ok ? 'ok  ' : 'FAIL'} notion.com hero${r.error ? `: ${r.error}` : ''}`);
if (r.hero) console.log(`  hero      ${r.hero.element?.tag} ${Math.round(r.hero.element?.rect.width ?? 0)} × ${Math.round(r.hero.element?.rect.height ?? 0)}: "${r.hero.headline}" / "${r.hero.line}" / ${r.hero.actions?.join(', ')} / ${r.hero.picture?.tag}`);
if (r.save) console.log(`  save      ${r.save.folder}\n            ${r.save.kind}, "${r.save.title}", box ${r.save.box.width} × ${r.save.box.height} at ${r.save.box.x}, ${r.save.box.y}${r.boxMatchesHero ? ' (the hero)' : ' (NOT the hero)'}`);
if (r.screenshot) console.log(`  screenshot.png ${r.screenshot.size.width} × ${r.screenshot.size.height} (the visible page at ${r.screenshot.scale}x)`);
if (r.reference) console.log(`  reference ${r.reference.path} ${r.reference.size.width} × ${r.reference.size.height}`);
if (r.savedBox) console.log(`  box cut   ${r.savedBox.size.width} × ${r.savedBox.size.height}, sizes match: ${r.sizeMatches ?? 'the hero runs past the window, compared in part'}, likeness ${r.savedBox.similarity} (ncc ${r.savedBox.ncc})`);
if (r.preview) console.log(`  preview   ${r.preview.size.width} × ${r.preview.size.height}, shape ${r.preview.shape}, likeness ${r.preview.similarity} (ncc ${r.preview.ncc})`);
console.log(`  report    ${join(OUT, 'report.json')}`);
process.exit(r.ok ? 0 : 1);
