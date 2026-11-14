// Runs every check in the repository. Parts with no code yet are skipped.
// CI runs the same script, one part per workflow.
//
//   npm run check                    every part
//   npm run check -- extension mac   only these parts
//   npm run check -- --list          list the parts
//
// Uses only Node built ins, so it works before anything is installed.
import { spawnSync } from 'node:child_process';
import { appendFileSync, existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const inActions = process.env.GITHUB_ACTIONS === 'true';
const NODE_SCRIPTS = ['lint', 'typecheck', 'build', 'test'];
const OTHER_LOCKFILES = { 'pnpm-lock.yaml': 'pnpm', 'yarn.lock': 'yarn', 'bun.lock': 'bun', 'bun.lockb': 'bun' };

const parts = [
  { name: 'root', about: 'Every npm workspace in package.json has a package.json', run: checkRoot },
  { name: 'tokens', about: 'packages/tokens/dist matches tokens.json', run: checkTokens },
  { name: 'schema', about: 'schema/save.schema.json is valid', run: checkSchema },
  { name: 'docs', about: 'Markdown links resolve, no em or en dashes', run: checkDocs },
  { name: 'core', dir: 'packages/core', about: 'Shared TypeScript', run: checkNode },
  { name: 'extension', dir: 'apps/extension', about: 'Chrome extension', run: checkNode },
  { name: 'mcp', dir: 'packages/mcp', about: 'MCP server', run: checkNode },
  { name: 'landing', dir: 'apps/landing', about: 'Landing page', run: checkNode },
  { name: 'mac', dir: 'apps/mac', about: 'Mac app (macOS only)', run: checkSwift },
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

  const rootPkg = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));
  const installDir = (rootPkg.workspaces ?? []).includes(part.dir) ? root : dir;
  if (!installed.has(installDir) && !existsSync(join(installDir, 'node_modules'))) {
    const hasLock = existsSync(join(installDir, 'package-lock.json'));
    if (!hasLock) warnings.push(`no package-lock.json in ${relative(root, installDir) || 'the root'}, commit the one npm creates`);
    if (!sh('npm', [hasLock ? 'ci' : 'install', '--no-audit', '--no-fund'], installDir)) return failed('npm install failed', warnings);
  }
  installed.add(installDir);

  for (const script of available) {
    if (!sh('npm', ['run', script], dir)) return failed(`npm run ${script} failed`, warnings);
  }
  return passed(`ran ${available.join(', ')}`, warnings);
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
  for (const p of parts) console.log(`  ${p.name.padEnd(10)} ${p.about}${p.dir ? `   ${p.dir}` : ''}`);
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
  console.log(`  ${mark} ${r.part.name.padEnd(10)} ${r.status.padEnd(8)} ${r.note}${r.warnings.length ? ` (${r.warnings.join('; ')})` : ''}`);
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
