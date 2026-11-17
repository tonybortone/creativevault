// Runs before every git push once `npm run hooks` has turned the hook on in a clone.
// It finds the files the push changes, picks the parts whose workflow in .github/workflows would run
// for those files (it reads each workflow's push paths and its check.mjs parts), and runs those parts
// with scripts/check.mjs. A failing part stops the push, so a red build never reaches GitHub.
//
// mac-release and audit stay in CI only: the first is a slow universal build, the second depends on
// new advisories, not on what the push changes.
//
//   git push --no-verify   pushes without running the checks
//
// Uses only Node built ins, like check.mjs.
import { spawnSync } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const CI_ONLY = new Set(['mac-release', 'audit']);
const ZERO = /^0+$/;

function git(args) {
  const result = spawnSync('git', args, { cwd: root, encoding: 'utf8' });
  return { ok: result.status === 0, out: (result.stdout ?? '').trim() };
}

// A workflow path filter as a regular expression: ** crosses folders, * stays inside one.
function globToRegExp(glob) {
  let re = '';
  for (let i = 0; i < glob.length; i++) {
    if (glob.startsWith('**/', i)) { re += '(?:.*/)?'; i += 2; }
    else if (glob.startsWith('**', i)) { re += '.*'; i += 1; }
    else if (glob[i] === '*') re += '[^/]*';
    else re += glob[i].replace(/[.+?^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(`^${re}$`);
}

// The push paths and the check.mjs parts of every workflow. A workflow with no push paths runs on
// every push, so its paths stay null.
function workflows() {
  const dir = join(root, '.github/workflows');
  return readdirSync(dir).filter((f) => /\.ya?ml$/.test(f)).map((file) => {
    const lines = readFileSync(join(dir, file), 'utf8').split('\n');
    let paths = null;
    let inPush = false;
    let inPaths = false;
    for (const line of lines) {
      if (/^\s*#/.test(line) || !line.trim()) continue;
      if (inPaths) {
        const item = line.match(/^\s*-\s*['"]?([^'"#]+?)['"]?\s*$/);
        if (item) { paths.push(item[1]); continue; }
        inPaths = false;
      }
      if (/^\S/.test(line)) inPush = false;
      if (/^\s+push:\s*$/.test(line)) inPush = true;
      else if (inPush && /^\s+paths:\s*$/.test(line)) { paths = []; inPaths = true; }
    }
    const parts = [...readFileSync(join(dir, file), 'utf8').matchAll(/node scripts\/check\.mjs ([\w -]+)/g)]
      .flatMap((m) => m[1].trim().split(/\s+/));
    return { file, paths: paths?.map(globToRegExp) ?? null, parts };
  });
}

// The files a pushed ref changes compared with what the remote already has.
function changedFiles(remote, localSha, remoteSha) {
  // Commits the remote already has were checked when they were pushed, so a push made only of them
  // (a branch fast forwarded to integration, say) has nothing new to check.
  if (!git(['rev-list', '-n', '1', localSha, '--not', `--remotes=${remote}`]).out) return [];
  if (!ZERO.test(remoteSha) && git(['cat-file', '-e', `${remoteSha}^{commit}`]).ok) {
    return git(['diff', '--name-only', remoteSha, localSha]).out.split('\n').filter(Boolean);
  }
  // A new branch: every file its new commits touch, a merge compared with its first parent.
  const log = git(['log', '--format=', '--name-only', '--diff-merges=first-parent', localSha, '--not', `--remotes=${remote}`]);
  return [...new Set(log.out.split('\n').filter(Boolean))];
}

const remote = process.argv[2] ?? 'origin';
const head = git(['rev-parse', 'HEAD']).out;
const files = new Set();
const notChecked = [];

for (const line of readFileSync(0, 'utf8').split('\n').filter(Boolean)) {
  const [localRef, localSha, , remoteSha] = line.split(' ');
  if (ZERO.test(localSha) || localRef.startsWith('refs/tags/')) continue;
  if (localSha !== head) {
    notChecked.push(localRef);
    continue;
  }
  for (const f of changedFiles(remote, localSha, remoteSha)) files.add(f);
}

for (const ref of notChecked) {
  console.log(`pre-push: ${ref} is not checked out here, so its checks run only in CI.`);
}

const selected = new Set();
for (const w of workflows()) {
  const runs = w.paths === null ? files.size > 0 : [...files].some((f) => w.paths.some((re) => re.test(f)));
  if (runs) w.parts.forEach((p) => selected.add(p));
}
CI_ONLY.forEach((p) => selected.delete(p));

if (!selected.size) process.exit(0);

const parts = [...selected];
console.log(`pre-push: ${files.size} changed file${files.size === 1 ? '' : 's'}, checking ${parts.join(', ')}`);
if (git(['status', '--porcelain', '--untracked-files=no']).out) {
  console.log('pre-push: there are uncommitted changes, and the checks run on the files as they are now.');
}

const result = spawnSync('node', ['scripts/check.mjs', ...parts], { cwd: root, stdio: ['ignore', 'inherit', 'inherit'] });
if (result.status !== 0) {
  console.log('\npre-push: push stopped because a check failed. Fix it and push again, or skip the checks with git push --no-verify.');
  process.exit(1);
}
