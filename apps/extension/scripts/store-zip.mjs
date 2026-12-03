// Makes the zip the Chrome Web Store takes: the built extension in dist, with manifest.json at the root of
// the zip and without the manifest's "key". The Store refuses a key and gives its item an id of its own, so
// the Store copy's id differs from the unpacked copy's (docs/chrome-web-store.md).
//
//   npm run store-zip                       store/CreativeVault-<version>-chrome-web-store.zip, from dist
//   node scripts/store-zip.mjs <file.zip>   that file instead
//
// Run npm run build first: dist must hold the build of the current public/manifest.json. The zip is
// checked after it is written: manifest.json at its root and the same as dist's but for the key, no
// update_url, every file of dist in it and nothing else, and no name that starts with an underscore.
// The release workflow runs it after the build (.github/workflows/release.yml).

import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, isAbsolute, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';

const here = fileURLToPath(new URL('..', import.meta.url));
const dist = join(here, 'dist');

function fail(message) {
  console.error(`No Chrome Web Store zip: ${message}`);
  process.exit(1);
}

function run(command, args, cwd) {
  const result = spawnSync(command, args, { cwd, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (result.error) fail(`${command} did not run (${result.error.message})`);
  if (result.status !== 0) fail(`${command} ${args.join(' ')} failed: ${result.stderr.trim()}`);
  return result.stdout;
}

/** Every file under dir, as paths relative to it with forward slashes. */
function files(dir, rel = '') {
  return readdirSync(join(dir, rel), { withFileTypes: true }).flatMap((entry) => {
    const path = rel ? `${rel}/${entry.name}` : entry.name;
    return entry.isDirectory() ? files(dir, path) : [path];
  });
}

if (!existsSync(join(dist, 'manifest.json'))) fail('dist has no manifest.json. Run npm run build first.');
const source = JSON.parse(readFileSync(join(here, 'public/manifest.json'), 'utf8'));
const built = JSON.parse(readFileSync(join(dist, 'manifest.json'), 'utf8'));
if (!isDeepStrictEqual(source, built)) fail('dist/manifest.json is not public/manifest.json. Run npm run build again.');
if (!built.key) fail('public/manifest.json has no key, so this is not the extension the app bundles.');
if (built.update_url) fail('the manifest has an update_url, which only an extension hosted outside the Chrome Web Store may have.');

const version = built.version;
const out = resolve(process.argv[2] ?? join(here, 'store', `CreativeVault-${version}-chrome-web-store.zip`));
if (!out.endsWith('.zip')) fail(`${out} does not end in .zip`);
const inDist = relative(dist, out);
if (!inDist.startsWith('..') && !isAbsolute(inDist)) fail(`${out} is inside dist, which the zip is made from. Write it somewhere else.`);

// A copy of dist whose manifest has no key, zipped from inside so manifest.json sits at the root.
const stage = mkdtempSync(join(tmpdir(), 'creativevault-store-'));
try {
  cpSync(dist, stage, { recursive: true });
  const { key: _key, ...storeManifest } = built;
  writeFileSync(join(stage, 'manifest.json'), `${JSON.stringify(storeManifest, null, 2)}\n`);
  mkdirSync(dirname(out), { recursive: true });
  // zip adds to an archive that is already there, so start from nothing.
  rmSync(out, { force: true });
  run('zip', ['-qrX', out, '.'], stage);
} finally {
  rmSync(stage, { recursive: true, force: true });
}

// Read the zip back, the way the Store will.
const problems = [];
const names = run('unzip', ['-Z1', out]).split('\n').filter((name) => name && !name.endsWith('/'));
const inZip = new Set(names);
if (!inZip.has('manifest.json')) problems.push('manifest.json is not at the root');
for (const path of files(dist)) if (!inZip.has(path)) problems.push(`${path} is missing`);
for (const name of names) {
  if (!existsSync(join(dist, name))) problems.push(`${name} is not in dist`);
  if (name.split('/').some((part) => part.startsWith('_'))) problems.push(`${name} starts with an underscore, which Chrome refuses`);
}
if (inZip.has('manifest.json')) {
  const zipped = JSON.parse(run('unzip', ['-p', out, 'manifest.json']));
  if ('key' in zipped) problems.push('the manifest still has a key');
  const { key: _key, ...expected } = built;
  if (!isDeepStrictEqual(zipped, expected)) problems.push('the manifest differs from dist/manifest.json by more than the key');
}
if (problems.length) {
  rmSync(out, { force: true });
  fail(`the zip was wrong, so it was removed:\n  ${problems.join('\n  ')}`);
}

const size = statSync(out).size;
console.log(`${relative(process.cwd(), out) || out}: CreativeVault ${version} for the Chrome Web Store, ${names.length} files, ${(size / 1024).toFixed(0)} KB, no key.`);
