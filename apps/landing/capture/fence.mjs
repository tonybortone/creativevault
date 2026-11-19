// The fence of env.sh, for the .mjs capture scripts: they are started by their .sh wrappers (which source env.sh)
// and check again on start. Throws unless CV is a cv-landing.* folder right inside the temporary folder and every
// folder variable resolves inside it, and none of them is or holds a real folder.

import { existsSync, realpathSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { basename, dirname, isAbsolute, join, relative } from 'node:path';

export const FOLDERS = ['CREATIVEVAULT_LIBRARY', 'CREATIVEVAULT_SUPPORT_DIR', 'CREATIVEVAULT_HOME', 'CV_LIBRARY_REC', 'CV_SUPPORT_REC'];

/** The real path, also of a path that does not exist yet (its nearest existing parent is resolved). */
export function real(path) {
  let head = path;
  const tail = [];
  while (!existsSync(head)) {
    const up = dirname(head);
    if (up === head) break;
    tail.unshift(basename(head));
    head = up;
  }
  return join(existsSync(head) ? realpathSync(head) : head, ...tail);
}

const inside = (child, parent) => {
  const rel = relative(parent, child);
  return rel !== '' && !rel.startsWith('..') && !isAbsolute(rel);
};

/** Throws with the reason unless the capture folders are fenced. Returns the resolved folders. */
export function assertFenced(env = process.env) {
  const fail = (why) => {
    throw new Error(`capture fence: ${why}`);
  };
  if (!env.CV) fail('CV is not set. Run capture/seed.sh and export the CV it prints.');
  const tmp = real(env.TMPDIR || tmpdir());
  const cv = real(env.CV);
  if (dirname(cv) !== tmp || !basename(cv).startsWith('cv-landing.')) fail(`CV (${cv}) must be a folder named cv-landing.* right inside ${tmp}.`);
  const home = real(env.HOME || homedir());
  const forbidden = ['CreativeVault', 'Library/Mobile Documents', 'Library/Application Support/CreativeVault', 'Library/Application Support/Google', 'Library/Application Support/Chromium'].map((p) => join(home, p));
  const out = { CV: cv };
  for (const name of FOLDERS) {
    if (!env[name]) fail(`${name} is not set or empty.`);
    const path = real(env[name]);
    if (!inside(path, cv)) fail(`${name} (${path}) is not inside ${cv}.`);
    for (const bad of forbidden) if (path === bad || inside(path, bad) || inside(bad, path)) fail(`${name} (${path}) is or holds ${bad}.`);
    out[name] = path;
  }
  return out;
}
