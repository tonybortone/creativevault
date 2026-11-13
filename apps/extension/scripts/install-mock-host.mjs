// Installs the mock native host so the extension can save without the Mac app.
//
//   npm run host:install                      Google Chrome, library in ~/CreativeVault Mock
//   npm run host:install -- --browser chromium --library ~/Desktop/Vault
//   npm run host:uninstall
//
// It never replaces a real CreativeVault host: if one is installed it stops,
// unless you pass --force.

import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { BROWSER_DIRS, installHost, uninstallHost } from '../test/mock-host/install.mjs';

const args = process.argv.slice(2);
const flag = (name) => args.includes(`--${name}`);
const option = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};

const browser = option('browser', 'chrome');
const dir = option('dir', BROWSER_DIRS[browser]);
if (!dir) {
  console.error(`Unknown browser "${browser}". Use one of: ${Object.keys(BROWSER_DIRS).join(', ')}, or pass --dir.`);
  process.exit(1);
}
const expand = (p) => resolve(p.replace(/^~(?=$|\/)/, homedir()));

try {
  if (flag('uninstall')) {
    uninstallHost(dir);
    console.log(`Removed the mock host from ${dir}`);
  } else {
    const library = expand(option('library', join(homedir(), 'CreativeVault Mock')));
    const { manifest } = installHost({ dir, library, force: flag('force') });
    console.log(`Mock host installed.\n  Manifest: ${manifest}\n  Library:  ${library}\nRestart Chrome so it reads the new host.`);
  }
} catch (e) {
  console.error(e instanceof Error ? e.message : String(e));
  process.exit(1);
}
