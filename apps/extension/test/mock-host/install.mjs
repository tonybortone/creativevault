// Writes the native messaging host manifest and a small launcher script that
// starts host.mjs with the right Node and library folder.
//
// Chrome looks for user level host manifests in
//   <Chrome user data folder>/NativeMessagingHosts/<host name>.json
// which also works for a test profile started with --user-data-dir.

import { chmodSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const HOST_NAME = 'com.designcheer.creativevault';
/** Fixed by the "key" in public/manifest.json. */
export const EXTENSION_ID = 'mlpepodlbdlfobmbcnfmamochhhnohgg';
export const HOST_SCRIPT = fileURLToPath(new URL('./host.mjs', import.meta.url));
const MARKER = 'CreativeVault mock host';

/** User level NativeMessagingHosts folders on a Mac, per browser. */
export const BROWSER_DIRS = {
  chrome: join(homedir(), 'Library/Application Support/Google/Chrome/NativeMessagingHosts'),
  'chrome-for-testing': join(homedir(), 'Library/Application Support/Google/Chrome for Testing/NativeMessagingHosts'),
  chromium: join(homedir(), 'Library/Application Support/Chromium/NativeMessagingHosts'),
};

const shellQuote = (s) => `'${String(s).replace(/'/g, `'\\''`)}'`;

/** True when the manifest in `dir` is ours (or there is none). */
export function isMockManifest(dir) {
  const path = join(dir, `${HOST_NAME}.json`);
  if (!existsSync(path)) return true;
  try {
    return JSON.parse(readFileSync(path, 'utf8')).description?.includes(MARKER) ?? false;
  } catch {
    return false;
  }
}

/**
 * @param {{ dir: string, library: string, node?: string, executable?: string, env?: Record<string,string>, force?: boolean, fixed?: boolean }} options
 *   executable: run this host instead of the mock, for example the Swift
 *   creativevault-host in the end to end tests against the real app.
 *   fixed: the launcher sets each variable to its value even when Chrome's
 *   environment already has it. By default a variable Chrome already has wins.
 * @returns {{ manifest: string, launcher: string }}
 */
export function installHost({ dir, library, node = process.execPath, executable, env = {}, force = false, fixed = false }) {
  if (!force && !isMockManifest(dir)) {
    throw new Error(`A different ${HOST_NAME} host is installed in ${dir}. Pass --force to replace it.`);
  }
  mkdirSync(dir, { recursive: true });
  mkdirSync(library, { recursive: true });
  const launcher = join(dir, `${HOST_NAME}.mock.sh`);
  const exports = Object.entries({ CV_MOCK_LIBRARY: library, ...env })
    .map(([k, v]) => (fixed ? `export ${k}=${shellQuote(v)}` : `export ${k}="\${${k}:-${String(v).replace(/(["\\$`])/g, '\\$1')}}"`))
    .join('\n');
  const command = executable ? shellQuote(executable) : `${shellQuote(node)} ${shellQuote(HOST_SCRIPT)}`;
  writeFileSync(launcher, `#!/bin/sh\n# ${MARKER} launcher\n${exports}\nexec ${command} "$@"\n`);
  chmodSync(launcher, 0o755);
  const manifest = join(dir, `${HOST_NAME}.json`);
  writeFileSync(
    manifest,
    `${JSON.stringify(
      {
        name: HOST_NAME,
        description: `${MARKER} (writes to ${library})`,
        path: launcher,
        type: 'stdio',
        allowed_origins: [`chrome-extension://${EXTENSION_ID}/`],
      },
      null,
      2,
    )}\n`,
  );
  return { manifest, launcher };
}

export function uninstallHost(dir) {
  if (!isMockManifest(dir)) throw new Error(`The ${HOST_NAME} host in ${dir} is not the mock. Leaving it alone.`);
  rmSync(join(dir, `${HOST_NAME}.json`), { force: true });
  rmSync(join(dir, `${HOST_NAME}.mock.sh`), { force: true });
}
