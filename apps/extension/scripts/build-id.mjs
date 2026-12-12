// The build's id: a hash of everything the extension's scripts are made of. Both
// Vite configs write it into them (__BUILD_ID__), so the popup and the content
// script can tell when Chrome still runs the background of an older build
// (src/shared/build.ts). The version is not enough: builds between two releases
// share it. The same source always gives
// the same id, so a release can be built again byte for byte.

import { createHash } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = fileURLToPath(new URL('..', import.meta.url));
/** From apps/extension: our source, the shared core, what Chrome is told, and the packages that get bundled. */
export const SOURCES = ['src', '../../packages/core/src', 'public/manifest.json', 'package-lock.json'];

function files(root, path) {
  let entries;
  try {
    entries = readdirSync(join(root, path), { withFileTypes: true });
  } catch (e) {
    if (e.code === 'ENOTDIR') return [path];
    throw e;
  }
  // .DS_Store and other hidden files are not source.
  return entries.filter((e) => !e.name.startsWith('.')).flatMap((e) => (e.isDirectory() ? files(root, `${path}/${e.name}`) : [`${path}/${e.name}`]));
}

export function buildId(root = here, sources = SOURCES) {
  const hash = createHash('sha256');
  for (const path of sources.flatMap((source) => files(root, source)).sort()) {
    const bytes = readFileSync(join(root, path));
    hash.update(`${path}\0${bytes.length}\0`).update(bytes);
  }
  return hash.digest('hex').slice(0, 16);
}
