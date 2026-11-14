// Installs the mock native host so the extension can save without the Mac app.
//
//   npm run host:install -- --space "Moodboard"   Google Chrome, library in ~/CreativeVault Mock
//   npm run host:install -- --browser chromium --library ~/Desktop/Vault --space "Web" --space "Type"
//   npm run host:uninstall
//
// The library starts empty, like the real app before its setup flow: no
// spaces and no saves. --space creates the spaces you name (any colour after
// a colon, "Moodboard:pink"). Nothing else is made up.
//
// It never replaces a real CreativeVault host: if one is installed it stops,
// unless you pass --force.

import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { BROWSER_DIRS, installHost, uninstallHost } from '../test/mock-host/install.mjs';
import { MockLibrary, parseSpaces } from '../test/mock-host/library.mjs';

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
    const names = args.flatMap((a, i) => (a === '--space' && args[i + 1] ? [args[i + 1]] : []));
    const mock = new MockLibrary(library);
    mock.ensure();
    const existing = new Set(mock.listSpaces().map((s) => s.name.toLowerCase()));
    for (const space of parseSpaces(names.join(','))) if (!existing.has(space.name.toLowerCase())) mock.createSpace(space.name, space.colour);
    const spaces = mock.listSpaces().map((s) => s.name);
    console.log(`Mock host installed.\n  Manifest: ${manifest}\n  Library:  ${library}\n  Spaces:   ${spaces.length ? spaces.join(', ') : 'none yet (add one with --space "Name")'}\nRestart Chrome so it reads the new host.`);
  }
} catch (e) {
  console.error(e instanceof Error ? e.message : String(e));
  process.exit(1);
}
