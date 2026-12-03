// Runs every check in the repository. Parts with no code yet are skipped.
// CI runs the same script, one part per workflow.
//
//   npm run check                    every part except mac-release, e2e and audit
//   npm run check -- extension mac   only these parts
//   npm run check -- mac-release     the Mac app distribution build and its guard
//   npm run check -- e2e             the slow end to end tests
//   npm run check -- audit           npm audit of the shipped dependencies
//   npm run check -- --list          list the parts
//
// Uses only Node built ins (and the repository's own scripts), so it works before anything is installed.
import { spawnSync } from 'node:child_process';
import { appendFileSync, existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { extensionIdProblems, extensionIds } from './extension-ids.mjs';
import { releaseVersions, versionProblems } from './release-version.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const inActions = process.env.GITHUB_ACTIONS === 'true';
const NODE_SCRIPTS = ['lint', 'typecheck', 'build', 'test'];
const OTHER_LOCKFILES = { 'pnpm-lock.yaml': 'pnpm', 'yarn.lock': 'yarn', 'bun.lock': 'bun', 'bun.lockb': 'bun' };

const parts = [
  { name: 'root', about: 'Every npm workspace in package.json has a package.json, the app and the extension share one version, and every place names the same extension ids', run: checkRoot },
  { name: 'tokens', about: 'packages/tokens/dist matches tokens.json', run: checkTokens },
  { name: 'schema', about: 'schema/save.schema.json is valid', run: checkSchema },
  { name: 'docs', about: 'Markdown links resolve, no em or en dashes', run: checkDocs },
  { name: 'core', dir: 'packages/core', about: 'Shared TypeScript', run: checkNode },
  { name: 'extension', dir: 'apps/extension', about: 'Chrome extension', run: checkNode },
  { name: 'mcp', dir: 'packages/mcp', about: 'MCP server', run: checkNode },
  { name: 'landing', dir: 'apps/landing', about: 'Landing page', run: checkNode },
  { name: 'mac', dir: 'apps/mac', about: 'Mac app (macOS only)', run: checkSwift },
  { name: 'mac-release', dir: 'apps/mac', about: 'Mac app distribution build: release, universal, the host inside (macOS only, only when named)', run: checkMacRelease, onlyNamed: 'slow' },
  { name: 'e2e', dir: 'apps/extension', about: 'Extension end to end tests in Chrome for Testing (only when named)', run: checkE2E, onlyNamed: 'slow' },
  { name: 'audit', about: 'npm audit of production dependencies, fails on high or critical (only when named)', run: checkAudit, onlyNamed: 'online, the result changes as advisories appear' },
];

const passed = (note = '', warnings = []) => ({ status: 'passed', note, warnings });
const skipped = (note) => ({ status: 'skipped', note, warnings: [] });
const failed = (note, warnings = []) => ({ status: 'failed', note, warnings });

// Runs a command with its output shown. stdin is closed so test runners do not start in watch mode.
function sh(cmd, args, cwd = root) {
  console.log(`  $ ${[cmd, ...args].join(' ')}${cwd === root ? '' : `   (in ${relative(root, cwd)})`}`);
  const result = spawnSync(cmd, args, {
    cwd,
    stdio: ['ignore', 'inherit', 'inherit'],
    env: { ...process.env, CI: process.env.CI ?? 'true' },
  });
  return result.status === 0;
}

function checkRoot() {
  const workspaces = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8')).workspaces ?? [];
  const missing = workspaces.filter((w) => !existsSync(join(root, w, 'package.json')));
  if (missing.length) return failed(`workspaces without a package.json: ${missing.join(', ')}`);
  console.log(`  ${workspaces.length} workspace${workspaces.length === 1 ? '' : 's'}`);
  // A release ships the app and the extension together, so they always carry the same version.
  const versions = releaseVersions(root);
  const problems = versionProblems(versions);
  if (problems.length) return failed(problems.join('; '));
  console.log(`  version ${versions.app} (build ${versions.appBuild}) in the app, the extension manifest and its package.json`);
  // The app lets in the ids the extension has: the unpacked one from the manifest key, and the Store one.
  const ids = extensionIds(root);
  const idProblems = extensionIdProblems(ids);
  if (idProblems.length) return failed(idProblems.join('; '));
  console.log(`  extension ids: unpacked ${Object.values(ids.unpacked)[0]}, Chrome Web Store ${Object.values(ids.store)[0] ?? 'none yet'}`);
  return passed();
}

function checkTokens() {
  return sh('node', ['scripts/build-tokens.mjs', '--check']) ? passed() : failed('tokens out of date, run npm run tokens');
}

function checkSchema() {
  const file = join(root, 'schema/save.schema.json');
  let schema;
  try {
    schema = JSON.parse(readFileSync(file, 'utf8'));
  } catch (error) {
    return failed(`schema/save.schema.json is not valid JSON: ${error.message}`);
  }
  const problems = [];
  if (!schema.$schema) problems.push('no $schema');
  if (schema.type !== 'object') problems.push('type is not object');
  for (const field of schema.required ?? []) {
    if (!schema.properties?.[field]) problems.push(`required field "${field}" is not in properties`);
  }
  if (problems.length) return failed(problems.join(', '));
  console.log(`  ${Object.keys(schema.properties).length} fields, ${schema.required.length} required`);
  return passed();
}

function markdownFiles() {
  const listed = spawnSync('git', ['ls-files', '--cached', '--others', '--exclude-standard', '*.md'], { cwd: root, encoding: 'utf8' });
  if (listed.status !== 0) return ['README.md', 'CLAUDE.md', ...readdirSync(join(root, 'docs')).map((f) => `docs/${f}`)].filter((f) => f.endsWith('.md'));
  return listed.stdout.split('\n').filter((f) => f && existsSync(join(root, f)));
}

function checkDocs() {
  const problems = [];
  const files = markdownFiles();
  for (const file of files) {
    let inFence = false;
    readFileSync(join(root, file), 'utf8').split('\n').forEach((line, index) => {
      if (/^\s*(```|~~~)/.test(line)) inFence = !inFence;
      if (inFence) return;
      const prose = line.replace(/`[^`]*`/g, '');
      const where = `${file}:${index + 1}`;
      if (/[–—]/.test(prose)) problems.push(`${where} has an em or en dash`);
      for (const [, target] of prose.matchAll(/\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g)) {
        if (/^(https?:|mailto:|#)/.test(target)) continue;
        const path = decodeURIComponent(target.split('#')[0]);
        if (!existsSync(join(root, dirname(file), path))) problems.push(`${where} links to ${target}, which does not exist`);
      }
    });
  }
  problems.forEach((p) => console.log(`  ${p}`));
  if (problems.length) return failed(`${problems.length} problem${problems.length > 1 ? 's' : ''} in Markdown files`);
  console.log(`  ${files.length} Markdown files`);
  return passed();
}

const installed = new Set();

// Installs a Node part's dependencies once per run, at the root when the part is an npm workspace.
function install(part, warnings) {
  const rootPkg = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
  const installDir = (rootPkg.workspaces ?? []).includes(part.dir) ? root : join(root, part.dir);
  if (!installed.has(installDir) && !existsSync(join(installDir, 'node_modules'))) {
    const hasLock = existsSync(join(installDir, 'package-lock.json'));
    if (!hasLock) warnings.push(`no package-lock.json in ${relative(root, installDir) || 'the root'}, commit the one npm creates`);
    if (!sh('npm', [hasLock ? 'ci' : 'install', '--no-audit', '--no-fund'], installDir)) return false;
  }
  installed.add(installDir);
  return true;
}

function checkNode(part) {
  const dir = join(root, part.dir);
  if (!existsSync(join(dir, 'package.json'))) return skipped('no package.json yet');

  const pkg = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'));
  for (const [file, tool] of Object.entries(OTHER_LOCKFILES)) {
    if (existsSync(join(dir, file))) return failed(`uses ${tool} (${file}), this repository uses npm`);
  }

  // A source only package (like packages/core today) has no scripts. The parts that import it check it.
  const isPlaceholder = (script) => /no test specified/.test(script);
  const available = NODE_SCRIPTS.filter((s) => pkg.scripts?.[s] && !isPlaceholder(pkg.scripts[s]));
  if (!available.length) return skipped('no lint, typecheck, build or test script, checked by the parts that import it');
  const warnings = [];
  for (const s of ['build', 'test']) if (!available.includes(s)) warnings.push(`no ${s} script`);

  if (!install(part, warnings)) return failed('npm install failed', warnings);
  for (const script of available) {
    if (!sh('npm', ['run', script], dir)) return failed(`npm run ${script} failed`, warnings);
  }
  return passed(`ran ${available.join(', ')}`, warnings);
}

// Builds the extension, installs Chrome for Testing and runs its Playwright suite.
// The tests install their own mock native host inside each test's Chrome profile.
function checkE2E(part) {
  const dir = join(root, part.dir);
  if (!existsSync(join(dir, 'package.json'))) return skipped('no package.json yet');
  const pkg = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'));
  if (!pkg.scripts?.['test:e2e']) return skipped('no test:e2e script');
  const warnings = [];
  if (!install(part, warnings)) return failed('npm install failed', warnings);
  if (!sh('npm', ['run', 'build'], dir)) return failed('npm run build failed', warnings);
  // On a Linux CI runner the browser also needs its system libraries.
  const browserArgs = process.platform === 'linux' && process.env.CI ? ['--with-deps', 'chromium'] : ['chromium'];
  if (!sh('npx', ['playwright', 'install', ...browserArgs], dir)) return failed('could not install Chrome for Testing', warnings);
  if (!sh('npm', ['run', 'test:e2e'], dir)) return failed('npm run test:e2e failed, screenshots in apps/extension/test-results', warnings);
  return passed('ran build, test:e2e', warnings);
}

// Builds the app as it is distributed, the same way the Release workflow does: the Chrome extension first,
// then apps/mac/scripts/make-app.sh release (universal, the host and the extension inside, signed ad hoc),
// then the distribution guard on it again, so the guard runs even if make-app.sh stops calling it.
// The guard fails when the app or the host does not answer with its version, on a binary that is not universal,
// on a broken signature, or when the licence, the notices or the extension with its fixed id are missing.
function checkMacRelease(part) {
  const dir = join(root, part.dir);
  if (!existsSync(join(dir, 'Package.swift'))) return skipped('no Package.swift yet');
  if (process.platform !== 'darwin') return skipped('needs macOS');
  const missing = ['scripts/make-app.sh', 'scripts/check-distribution.sh'].filter((s) => !existsSync(join(dir, s)));
  if (missing.length) return failed(`${missing.map((s) => `${part.dir}/${s}`).join(' and ')} missing, the distribution guard cannot run`);
  const extension = parts.find((p) => p.name === 'extension');
  const warnings = [];
  if (!install(extension, warnings)) return failed('npm install failed in apps/extension', warnings);
  if (!sh('npm', ['run', 'build'], join(root, extension.dir))) return failed('npm run build failed in apps/extension', warnings);
  process.env.REQUIRE_EXTENSION = '1';
  if (!sh('scripts/make-app.sh', ['release'], dir)) return failed('scripts/make-app.sh release failed', warnings);
  if (!sh('scripts/check-distribution.sh', ['build/CreativeVault.app'], dir)) return failed('build/CreativeVault.app is not fit to distribute', warnings);
  return passed('built build/CreativeVault.app: release, universal, signed ad hoc, the extension inside, fit to distribute', warnings);
}

// Audits what ships, not dev tools: every folder with a package-lock.json, from the lockfile alone,
// so nothing needs to be installed. Fails on a high or critical advisory.
function checkAudit() {
  const dirs = [...new Set(['', ...parts.filter((p) => p.dir).map((p) => p.dir)])]
    .filter((d) => existsSync(join(root, d, 'package-lock.json')));
  if (!dirs.length) return skipped('no package-lock.json yet');
  const bad = dirs.filter((d) => !sh('npm', ['audit', '--omit=dev', '--audit-level=high'], join(root, d)));
  const names = dirs.map((d) => d || 'root');
  if (bad.length) return failed(`high or critical advisory, or the registry could not be reached, in ${bad.map((d) => d || 'root').join(', ')}. Run npm audit fix there`);
  return passed(`no high or critical advisory in ${names.join(', ')}`);
}

function checkSwift(part) {
  const dir = join(root, part.dir);
  const manifest = join(dir, 'Package.swift');
  if (!existsSync(manifest)) return skipped('no Package.swift yet');
  if (process.platform !== 'darwin') return skipped('needs macOS');
  if (!sh('swift', ['--version'], dir)) return failed('swift not found, install Xcode or the Command Line Tools');
  if (!sh('swift', ['build'], dir)) return failed('swift build failed');
  if (!readFileSync(manifest, 'utf8').includes('.testTarget(')) return passed('ran swift build', ['no test target in Package.swift']);
  if (!sh('swift', ['test'], dir)) {
    // With only the Command Line Tools, Swift Testing finds its macro plugin only if Package.swift adds its path.
    const developerDir = spawnSync('xcode-select', ['-p'], { encoding: 'utf8' }).stdout ?? '';
    const hint = developerDir.includes('CommandLineTools') ? ['only the Command Line Tools are active, see apps/mac/Package.swift for the Swift Testing plugin path'] : [];
    return failed('swift test failed', hint);
  }
  return passed('ran swift build, swift test');
}

// Command line
const args = process.argv.slice(2);
if (args.includes('--list') || args.includes('--help')) {
  console.log('Parts (npm run check -- <part> ...):\n');
  for (const p of parts) console.log(`  ${p.name.padEnd(12)} ${p.about}${p.dir ? `   ${p.dir}` : ''}`);
  const named = parts.filter((p) => p.onlyNamed).map((p) => p.name);
  console.log(`\nWith no part named, every part runs except ${named.slice(0, -1).join(', ')} and ${named.at(-1)}.`);
  process.exit(0);
}
const unknown = args.filter((a) => !parts.some((p) => p.name === a));
if (unknown.length) {
  console.error(`Unknown part: ${unknown.join(', ')}. Parts: ${parts.map((p) => p.name).join(', ')}`);
  process.exit(2);
}
const selected = args.length ? parts.filter((p) => args.includes(p.name)) : parts;

const results = [];
for (const part of selected) {
  if (part.onlyNamed && !args.includes(part.name)) {
    results.push({ part, ...skipped(`${part.onlyNamed}, run npm run check -- ${part.name}`), seconds: '0.0' });
    continue;
  }
  console.log(`\n▸ ${part.name}${part.dir ? ` (${part.dir})` : ''}`);
  const started = Date.now();
  let result;
  try {
    result = part.run(part);
  } catch (error) {
    result = failed(error.message);
  }
  result.seconds = ((Date.now() - started) / 1000).toFixed(1);
  results.push({ part, ...result });
  const mark = { passed: '✓', skipped: '○', failed: '✗' }[result.status];
  console.log(`  ${mark} ${result.status}${result.note ? `: ${result.note}` : ''}`);
  for (const w of result.warnings) console.log(`  ! ${w}`);
  if (inActions) {
    if (result.status === 'skipped') console.log(`::notice title=${part.name} skipped::${result.note}`);
    if (result.status === 'failed') console.log(`::error title=${part.name} failed::${result.note}`);
    for (const w of result.warnings) console.log(`::warning title=${part.name}::${w}`);
  }
}

console.log('\nSummary');
for (const r of results) {
  const mark = { passed: '✓', skipped: '○', failed: '✗' }[r.status];
  console.log(`  ${mark} ${r.part.name.padEnd(12)} ${r.status.padEnd(8)} ${r.note}${r.warnings.length ? ` (${r.warnings.join('; ')})` : ''}`);
}

if (process.env.GITHUB_STEP_SUMMARY) {
  const rows = results.map((r) => `| ${r.part.name} | ${r.status} | ${[r.note, ...r.warnings].filter(Boolean).join('; ')} | ${r.seconds} s |`);
  appendFileSync(process.env.GITHUB_STEP_SUMMARY, ['| Part | Result | Notes | Time |', '| --- | --- | --- | --- |', ...rows, ''].join('\n'));
}

const failures = results.filter((r) => r.status === 'failed');
if (failures.length) {
  console.log(`\n${failures.length} failed: ${failures.map((r) => r.part.name).join(', ')}`);
  process.exit(1);
}
console.log('\nAll checks passed.');
