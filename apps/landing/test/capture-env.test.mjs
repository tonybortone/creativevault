// The capture fence (capture/env.sh and capture/fence.mjs), with a fake home and temporary folder: nothing real is
// read or written. env.sh must exit 64 for every folder that is unset, empty, outside $CV, or inside a real folder,
// and 0 for a clean temporary set; fence.mjs must agree.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import { assertFenced, FOLDERS } from "../capture/fence.mjs";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const envSh = path.join(root, "capture/env.sh");
const made = [];
after(() => made.forEach((dir) => rmSync(dir, { recursive: true, force: true })));

/** A fake home with every real folder the fence guards, a fake temporary folder and a clean $CV in it. */
function world({ tmpInside } = {}) {
  const home = mkdtempSync(path.join(tmpdir(), "cv-fence-home-"));
  made.push(home);
  const guarded = ["CreativeVault", "Library/Mobile Documents", "Library/Application Support/CreativeVault", "Library/Application Support/Google"];
  for (const dir of guarded) mkdirSync(path.join(home, dir), { recursive: true });
  const tmp = tmpInside ? path.join(home, tmpInside) : mkdtempSync(path.join(tmpdir(), "cv-fence-tmp-"));
  if (!tmpInside) made.push(tmp);
  mkdirSync(tmp, { recursive: true });
  const cv = path.join(tmp, "cv-landing.test");
  const folders = Object.fromEntries(FOLDERS.map((name, i) => [name, path.join(cv, `f${i}`)]));
  for (const dir of Object.values(folders)) mkdirSync(dir, { recursive: true });
  return { home, tmp, cv, folders };
}

/** Runs env.sh with $CV/env holding `folders`; returns its exit code and message. */
function runEnv({ home, tmp, cv, folders }, { unsetCV = false } = {}) {
  mkdirSync(cv, { recursive: true });
  const lines = Object.entries(folders).map(([name, value]) => `${name}='${value}'`);
  writeFileSync(path.join(cv, "env"), `${lines.join("\n")}\nCV_SEEN_HOST_MANIFEST=absent\nCV_SEEN_CONFIG=absent\n`);
  const env = { PATH: process.env.PATH, HOME: home, TMPDIR: tmp };
  if (!unsetCV) env.CV = cv;
  const result = spawnSync("bash", [envSh], { env, encoding: "utf8" });
  return { code: result.status, message: result.stderr.trim() };
}

const fenced = ({ home, tmp, cv, folders }) => {
  try {
    assertFenced({ HOME: home, TMPDIR: tmp, CV: cv, ...folders });
    return true;
  } catch {
    return false;
  }
};

test("a clean temporary set passes", () => {
  const w = world();
  assert.deepEqual(runEnv(w), { code: 0, message: "" });
  assert.equal(fenced(w), true);
});

test("CV must be set and be a cv-landing folder right inside the temporary folder", () => {
  const w = world();
  assert.equal(runEnv(w, { unsetCV: true }).code, 64, "CV unset");
  const elsewhere = mkdtempSync(path.join(tmpdir(), "cv-landing."));
  made.push(elsewhere);
  assert.equal(runEnv({ ...w, cv: elsewhere }).code, 64, "CV outside the temporary folder");
  const deeper = path.join(w.tmp, "nested", "cv-landing.x");
  assert.equal(runEnv({ ...w, cv: deeper }).code, 64, "CV deeper than the temporary folder");
  assert.equal(fenced({ ...w, cv: deeper }), false);
});

for (const name of FOLDERS) {
  test(`${name}: unset, empty, outside CV or a link out of CV stops the run`, () => {
    const w = world();
    const without = { ...w.folders };
    delete without[name];
    assert.equal(runEnv({ ...w, folders: without }).code, 64, "unset");
    assert.equal(fenced({ ...w, folders: without }), false);
    assert.equal(runEnv({ ...w, folders: { ...w.folders, [name]: "" } }).code, 64, "empty");
    const outside = { ...w.folders, [name]: path.join(w.tmp, "elsewhere") };
    assert.equal(runEnv({ ...w, folders: outside }).code, 64, "outside CV");
    assert.equal(fenced({ ...w, folders: outside }), false);
    assert.equal(runEnv({ ...w, folders: { ...w.folders, [name]: w.cv } }).code, 64, "CV itself");
    const link = path.join(w.cv, `link-${name}`);
    symlinkSync(path.join(w.home, "CreativeVault"), link);
    assert.equal(runEnv({ ...w, folders: { ...w.folders, [name]: link } }).code, 64, "a link to the real library");
    assert.equal(fenced({ ...w, folders: { ...w.folders, [name]: link } }), false);
  });
}

test("a temporary folder inside a real folder stops the run", () => {
  const w = world({ tmpInside: "Library/Application Support/CreativeVault/tmp" });
  assert.equal(runEnv(w).code, 64);
  assert.equal(fenced(w), false);
});
