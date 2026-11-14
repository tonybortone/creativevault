// Fails the production build when a test hook got into dist: an open shadow
// root, the popup's ?tab= parameter or the cv:extract capture. Those live
// only in dist-test (npm run build:test).

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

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
