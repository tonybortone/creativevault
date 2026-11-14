// What the user sees when Chrome cannot reach the app, in real Google Chrome:
// for each way it can fail, the exact error Chrome gives, the popup's status
// and banner, and the notice on the page at Save to. Each case runs on its own
// temporary profile with its own host manifest; nothing touches the user's
// Chrome, NativeMessagingHosts folder, library or licence.
//
//   CV_REAL_HOST=<debug creativevault-host> HOST_ERRORS_OUT=<empty folder> npm run test:host-errors
//
// HOST_ERRORS_SHOTS=<folder> is where the screenshots go (default: <out>/shots).

import { chmodSync, mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { HOST_NAME, installHost } from '../mock-host/install.mjs';
import { startChrome, sleep, EXTENSION_ID } from './harness.mjs';

const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.HOST_ERRORS_OUT;
if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built debug creativevault-host and HOST_ERRORS_OUT to an empty folder.');
  process.exit(2);
}
const SHOTS = process.env.HOST_ERRORS_SHOTS || join(OUT, 'shots');
mkdirSync(SHOTS, { recursive: true });
const PAGE = 'https://example.com/';

const manifest = (dir, path, origins = [`chrome-extension://${EXTENSION_ID}/`]) => {
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, `${HOST_NAME}.json`), JSON.stringify({ name: HOST_NAME, description: 'CreativeVault test', path, type: 'stdio', allowed_origins: origins }, null, 2));
};

/** Each way Chrome can fail to reach the app, as the Mac would be set up for it. */
const CASES = [
  {
    id: 'not-installed',
    what: 'App not installed, or installed and never opened (Chrome has no host manifest)',
    hostSetup: () => undefined,
  },
  {
    id: 'moved',
    what: 'App opened once, then moved or deleted (the manifest points at a host that is gone)',
    hostSetup: (dir) => manifest(dir, '/Applications/CreativeVault.app/Contents/MacOS/creativevault-host-gone'),
  },
  {
    id: 'other-copy',
    what: 'Another copy of the extension, loaded from another folder, with a different id',
    hostSetup: (dir, { library, support }) =>
      installHost({ dir, library, executable: HOST, env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support } }),
    otherCopy: true,
  },
  {
    id: 'not-allowed',
    what: 'This extension, but the manifest on the Mac does not list its id',
    hostSetup: (dir) => manifest(dir, HOST, ['chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/']),
  },
  {
    id: 'exits',
    what: 'The host starts and exits without answering',
    hostSetup: (dir) => {
      mkdirSync(dir, { recursive: true });
      const script = join(dir, 'exits.sh');
      writeFileSync(script, '#!/bin/sh\nexit 0\n');
      chmodSync(script, 0o755);
      manifest(dir, script);
    },
  },
  {
    id: 'no-library',
    what: 'App opened, setup not finished: no library folder yet',
    hostSetup: (dir, { support }) => installHost({ dir, library: join(OUT, 'unused'), executable: HOST, env: { CREATIVEVAULT_LIBRARY: join(OUT, 'no-library-here', 'missing'), CREATIVEVAULT_SUPPORT_DIR: support } }),
  },
  {
    id: 'ready',
    what: 'Connected',
    hostSetup: (dir, { library, support }) =>
      installHost({ dir, library, executable: HOST, env: { CREATIVEVAULT_LIBRARY: library, CREATIVEVAULT_SUPPORT_DIR: support } }),
  },
];

const text = (s) => (s ?? '').replace(/\s+/g, ' ').trim();
const results = [];
let port = 9361;
for (const c of CASES) {
  const out = join(OUT, c.id);
  mkdirSync(out, { recursive: true });
  const chrome = await startChrome({ out, host: HOST, port: port++, space: { name: 'Errors', folder: 'errors' }, hostSetup: c.hostSetup, otherCopy: c.otherCopy });
  const result = { id: c.id, what: c.what, extensionId: chrome.id };
  try {
    result.chromeSays = await chrome.worker.evaluate(
      (host) =>
        new Promise((resolve) =>
          chrome.runtime.sendNativeMessage(host, { type: 'ping' }, (reply) => resolve(chrome.runtime.lastError?.message ?? `answered ${JSON.stringify(reply)}`)),
        ),
      HOST_NAME,
    );
    const page = await chrome.context.newPage();
    await page.goto(PAGE, { waitUntil: 'load', timeout: 30000 });
    const popup = await chrome.openPopup(page);
    result.popup = {
      status: text(await popup.getByTestId('status').innerText()),
      banner: (await popup.getByTestId('host-warning').count()) ? text(await popup.getByTestId('host-warning').innerText()) : null,
    };
    await popup.screenshot({ path: join(SHOTS, `${c.id}-popup.png`) });
    await popup.close();
    // At Save to, on the page.
    await chrome.runFromPopup(page, 'link');
    const notice = page.getByTestId('cv-notice');
    const picker = page.getByTestId('cv-space-picker');
    for (let i = 0; i < 40; i++) {
      if ((await notice.isVisible().catch(() => false)) || (await picker.getByRole('option').count().catch(() => 0))) break;
      await sleep(250);
    }
    if (await notice.isVisible().catch(() => false)) {
      result.saveTo = text(await notice.innerText());
      await page.screenshot({ path: join(SHOTS, `${c.id}-save-to.png`) });
    } else result.saveTo = 'Save to lists the spaces';
  } catch (e) {
    result.error = e.message.split('\n')[0];
  } finally {
    await chrome.close();
  }
  results.push(result);
  console.log(`${c.id.padEnd(14)} Chrome: ${result.chromeSays}\n${''.padEnd(14)} popup: ${result.popup?.status} | ${result.popup?.banner ?? 'no banner'}\n${''.padEnd(14)} Save to: ${result.saveTo ?? result.error}`);
}
writeFileSync(join(OUT, 'host-errors.json'), `${JSON.stringify(results, null, 2)}\n`);
console.log(`\nReport: ${join(OUT, 'host-errors.json')}, screenshots: ${SHOTS}`);
