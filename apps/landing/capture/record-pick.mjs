// Step 6: the Sections loop of the kinds browser. The real extension picks the DesignCheer hero and saves it, in
// headless Chrome, recorded with Chrome's own screencast (CDP Page.startScreencast): the page's pixels with the
// extension's capture bar, outline, Save to and receipt, and no operating system pointer. The saves go into the
// recording's own library ($CV_LIBRARY_REC), never into the captured one. Started by record-pick.sh.
//
// The page must stay 1440 by 900 from the first frame to the last, or encode.sh stretches the shorter frames back to
// 900 and the bottom of Save to (its key line) falls out of the picture. Two things took height from it:
// - a page size set apart from the window (page.setViewportSize) held only until the popup opened, then the page got
//   the window's own height less the 87 px headless Chrome keeps for its frame. As in record-motion.mjs, the window
//   is made 87 px taller than the page instead;
// - Chrome's bar that says an extension started debugging the browser (56 px), shown while a section saves.
//   --silent-debugger-extension-api leaves it out, in this temporary Chrome only.
// The run stops if any frame is another size.
//
// Writes $CV/raw/pick/frame-*.jpg and $CV/raw/pick/frames.json ([{ file, t }], t in seconds); encode.sh turns
// them into the video. The first and the last frames are the page at rest, so the loop has no seam.

import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { launchChrome } from '../../extension/test/sites/launch.mjs';
import { driver, sleep } from './drive.mjs';
import { assertFenced } from './fence.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const env = assertFenced();
const HOST = process.env.CV_HOST || join(HERE, '../../mac/.build/debug/creativevault-host');
const URL_ = 'https://designcheer.com/';
const OUT = join(env.CV, 'raw', 'pick');
rmSync(OUT, { recursive: true, force: true });
mkdirSync(OUT, { recursive: true });

const run = await launchChrome({
  library: env.CV_LIBRARY_REC,
  support: env.CV_SUPPORT_REC,
  host: HOST,
  build: 'test',
  headless: true,
  size: [1440, 987],
  scale: 2,
  args: ['--silent-debugger-extension-api'],
});
const { runFromPopup, saveTo, outcome, declineCookies, aim } = driver(run);
const page = await run.context.newPage();

try {
  const inner = await page.evaluate(() => [innerWidth, innerHeight]);
  if (inner[0] !== 1440 || inner[1] !== 900) throw new Error(`The page is ${inner.join(' by ')}, not 1440 by 900: change the window size in record-pick.mjs`);
  await page.goto(URL_, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
  await sleep(2000);
  await declineCookies(page);
  // Where the hero is: aim scrolls it into view, so scroll back to the top afterwards.
  const spot = await aim(page, 'section#top', 'section');
  if (spot.error) throw new Error(spot.error);
  await page.evaluate(() => scrollTo(0, 0));
  await page.mouse.move(1380, 860);
  await sleep(1500);

  const frames = [];
  const cdp = await run.context.newCDPSession(page);
  cdp.on('Page.screencastFrame', ({ data, metadata, sessionId }) => {
    const file = `frame-${String(frames.length).padStart(5, '0')}.jpg`;
    writeFileSync(join(OUT, file), Buffer.from(data, 'base64'));
    frames.push({ file, t: metadata.timestamp, size: `${metadata.deviceWidth}x${metadata.deviceHeight}` });
    cdp.send('Page.screencastFrameAck', { sessionId }).catch(() => undefined);
  });
  await cdp.send('Page.startScreencast', { format: 'jpeg', quality: 92, maxWidth: 1440, maxHeight: 900, everyNthFrame: 1 });
  const begun = Date.now();
  const at = async (ms) => sleep(Math.max(0, ms - (Date.now() - begun)));

  await at(600); // the page at rest
  await runFromPopup(page); // the capture bar appears
  await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
  await at(900);
  await page.mouse.move(spot.x, spot.y, { steps: 40 }); // the outline follows the pointer to the hero
  await at(1900);
  for (let i = 0; i < spot.ups; i++) {
    await page.keyboard.press('ArrowUp'); // up to the whole hero
    await sleep(220);
  }
  await at(2400);
  await page.keyboard.press('Enter'); // Save to opens at the bottom centre, where the bar was
  await at(3600);
  await saveTo(page, 'Inspiration');
  await outcome(page); // Saved to Inspiration, with its parts and colour dots
  await sleep(2400);
  await page.keyboard.press('Escape'); // the receipt leaves
  for (let i = 0; i < 40; i++) {
    const shown = await page.getByTestId('cv-progress').isVisible().catch(() => false);
    if (!shown) break;
    await sleep(200);
  }
  await page.mouse.move(1380, 860);
  await sleep(1600); // rest, the same frame as the start
  await cdp.send('Page.stopScreencast');
  await sleep(300);
  const other = frames.filter((f) => f.size !== '1440x900');
  if (other.length) throw new Error(`${other.length} of ${frames.length} frames are not 1440 by 900 (first: ${other[0].file}, ${other[0].size})`);
  const t0 = frames[0]?.t ?? 0;
  writeFileSync(join(OUT, 'frames.json'), `${JSON.stringify(frames.map((f) => ({ file: f.file, t: Number((f.t - t0).toFixed(4)) })), null, 1)}\n`);
  console.log(`${frames.length} frames over ${(frames.at(-1).t - t0).toFixed(2)} s in ${OUT}`);
} finally {
  await run.close();
}
