// Fails the production build when a test hook got into dist: an open shadow
// root, the popup's ?tab= parameter or the cv:extract capture. Those live
// only in dist-test (npm run build:test).
// Also fails when dist lacks its licence (the repository's GNU GPL, unchanged)
// or the third party notices (Phosphor and Lucide), which every copy carries,
// or holds a file or folder name that starts with an underscore, which Chrome
// refuses in an unpacked extension.
// Also fails when its scripts are not all from the source as it is now: the two
// Vite builds each work out the build's id, and with different ones no capture
// would ever start (src/shared/build.ts).

import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildId } from './build-id.mjs';

const dist = fileURLToPath(new URL('../dist/', import.meta.url));
const read = (f) => readFileSync(join(dist, f), 'utf8');
const content = read('content.js');
const popup = read('popup.js');
const problems = [];
if (!/attachShadow\(\{\s*mode:\s*["']closed["']\s*\}\)/.test(content)) problems.push('content.js: the shadow root is not closed');
if (/No element for that selector/.test(content)) problems.push('content.js: the cv:extract hook is there');
if (/get\(["']tab["']\)/.test(popup)) problems.push('popup.js: the ?tab= hook is there');
if (problems.length) {
  console.error(`dist has test hooks:\n  ${problems.join('\n  ')}`);
  process.exit(1);
}
console.log('dist: no test hooks.');

const notices = [];
const id = buildId();
for (const f of ['background.js', 'popup.js', 'content.js']) if (!read(f).includes(`"${id}"`)) notices.push(`${f} is not from this source: build again`);
const repoLicence = fileURLToPath(new URL('../../../LICENSE', import.meta.url));
if (!existsSync(join(dist, 'LICENSE'))) notices.push('LICENSE is missing (public/LICENSE)');
else if (existsSync(repoLicence) && read('LICENSE') !== readFileSync(repoLicence, 'utf8')) notices.push('LICENSE differs from the repository LICENSE: copy it to public/LICENSE again');
if (!existsSync(join(dist, 'THIRD_PARTY_NOTICES.txt'))) notices.push('THIRD_PARTY_NOTICES.txt is missing (public/THIRD_PARTY_NOTICES.txt)');
else {
  const text = read('THIRD_PARTY_NOTICES.txt');
  for (const name of ['Phosphor Icons', 'Lucide Icons and Contributors', 'Cole Bemis']) if (!text.includes(name)) notices.push(`THIRD_PARTY_NOTICES.txt does not name ${name}`);
}
const underscored = (dir, rel = '') =>
  readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const path = rel ? `${rel}/${e.name}` : e.name;
    const own = e.name.startsWith('_') ? [path] : [];
    return e.isDirectory() ? [...own, ...underscored(join(dir, e.name), path)] : own;
  });
for (const path of underscored(dist)) notices.push(`${path} starts with an underscore, which Chrome refuses`);
if (notices.length) {
  console.error(`dist is not fit to ship:\n  ${notices.join('\n  ')}`);
  process.exit(1);
}
console.log('dist: one build, licence and third party notices inside.');
