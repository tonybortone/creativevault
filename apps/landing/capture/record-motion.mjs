// Step 6b: the Animations loop of the kinds browser. The real extension records the moving ticker on
// designcheer.com with Motion › Record and saves the video, in headless Chrome, recorded with Chrome's own screencast
// (CDP Page.startScreencast), like the Sections loop (record-pick.mjs): the page's pixels with the extension's capture
// bar, outline, recording frame, Save to and receipt. The save goes into the recording's own library
// ($CV_LIBRARY_REC), never into the captured one. Started by record-motion.sh.
//
// Two things differ from the Sections run, both because Motion › Record borrows the tab's picture:
// - Chrome lends a tab's picture to an extension only after its toolbar button was used on the tab, which automation
//   cannot do, so this temporary Chrome allows the test build to take it (--allowlisted-extension-id).
// - The page keeps the window's own size. A page size set apart from the window (page.setViewportSize) moves the
//   tab's picture against the page, and the recorded area came out 45 px too high. The window is made 87 px taller
//   than the page instead, the room headless Chrome keeps for its own frame, and the run stops unless the page is
//   1440 by 900.
//
// Writes $CV/raw/motion/frame-*.jpg and $CV/raw/motion/frames.json ([{ file, t }], t in seconds); encode.sh turns
// them into the video. The first and the last frames are the page at rest, so the loop has no seam.

import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { EXTENSION_ID } from '../../extension/test/mock-host/install.mjs';
import { launchChrome } from '../../extension/test/sites/launch.mjs';
import { driver, sleep } from './drive.mjs';
import { assertFenced } from './fence.mjs';

const HERE = fileURLToPath(new URL('.', import.meta.url));
const env = assertFenced();
const HOST = process.env.CV_HOST || join(HERE, '../../mac/.build/debug/creativevault-host');
const URL_ = 'https://designcheer.com/';
const TICKER = 'section[class*=ticker]';
const RECORD_MS = 3500;
const OUT = join(env.CV, 'raw', 'motion');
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
  args: [`--allowlisted-extension-id=${EXTENSION_ID}`],
});
const { startBar, saveTo, outcome, declineCookies, aim } = driver(run);
const page = await run.context.newPage();

try {
  const inner = await page.evaluate(() => [innerWidth, innerHeight]);
  if (inner[0] !== 1440 || inner[1] !== 900) throw new Error(`The page is ${inner.join(' by ')}, not 1440 by 900: change the window size in record-motion.mjs`);
  await page.goto(URL_, { waitUntil: 'domcontentloaded', timeout: 45000 });
  await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
  await sleep(2000);
  await declineCookies(page);
  // aim scrolls the ticker to the middle of the window and says where to point.
  const spot = await aim(page, TICKER, 'section');
  if (spot.error) throw new Error(spot.error);
  await page.mouse.move(1380, 860);
  await sleep(1500);

  const frames = [];
  const cdp = await run.context.newCDPSession(page);
  cdp.on('Page.screencastFrame', ({ data, metadata, sessionId }) => {
    const file = `frame-${String(frames.length).padStart(5, '0')}.jpg`;
    writeFileSync(join(OUT, file), Buffer.from(data, 'base64'));
    frames.push({ file, t: metadata.timestamp });
    cdp.send('Page.screencastFrameAck', { sessionId }).catch(() => undefined);
  });
  await cdp.send('Page.startScreencast', { format: 'jpeg', quality: 92, maxWidth: 1440, maxHeight: 900, everyNthFrame: 1 });
  const begun = Date.now();
  const at = async (ms) => sleep(Math.max(0, ms - (Date.now() - begun)));

  await at(600); // the page at rest, the ticker moving
  await startBar(page, 'motion'); // the capture bar, in Motion
  await at(1300);
  await page.mouse.move(spot.x, spot.y, { steps: 40 }); // the outline follows the pointer to the ticker
  await at(2200);
  for (let i = 0; i < spot.ups; i++) {
    await page.keyboard.press('ArrowUp');
    await sleep(220);
  }
  await page.keyboard.press('Enter'); // the motion bar: Record, Save timing, Cancel
  const bar = page.getByTestId('cv-motion-bar');
  await bar.locator('[data-item="record"]').waitFor({ timeout: 15000 });
  await at(3000);
  await bar.locator('[data-item="record"]').click(); // Recording this area
  await bar.locator('[data-item="stop"]').waitFor({ timeout: 15000 });
  await sleep(RECORD_MS);
  await bar.locator('[data-item="stop"]').click(); // Save to opens
  await sleep(500);
  await saveTo(page, 'Motion');
  const receipt = await outcome(page); // Saved to Motion
  await sleep(2200);
  // The receipt stays until it is closed (Esc keeps it, so the save still says where it went): close it as a person
  // does, then Esc ends capturing.
  await receipt.getByRole('button', { name: 'Close' }).first().click({ timeout: 5000 }).catch(() => undefined);
  await sleep(400);
  await page.keyboard.press('Escape');
  for (let i = 0; i < 25; i++) {
    const shown = (await page.getByTestId('cv-progress').isVisible().catch(() => false)) || (await page.getByTestId('cv-bar').isVisible().catch(() => false));
    if (!shown) break;
    await sleep(200);
  }
  await page.mouse.move(1380, 860);
  await sleep(1200); // rest, the ticker moving again as at the start
  await cdp.send('Page.stopScreencast');
  await sleep(300);
  const t0 = frames[0]?.t ?? 0;
  writeFileSync(join(OUT, 'frames.json'), `${JSON.stringify(frames.map((f) => ({ file: f.file, t: Number((f.t - t0).toFixed(4)) })), null, 1)}\n`);
  console.log(`${frames.length} frames over ${(frames.at(-1).t - t0).toFixed(2)} s in ${OUT}`);
} finally {
  await run.close();
}
