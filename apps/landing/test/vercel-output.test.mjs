// scripts/vercel-output.mjs: the Vercel Build Output carries the build's own headers, pages without .html and the 404.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "scripts", "vercel-output.mjs");
const POLICY = "default-src 'self'; script-src 'self' 'sha256-AAAA' 'sha256-BBBB'; frame-ancestors 'none'";

function fakeExport(policy = POLICY) {
  const dir = mkdtempSync(path.join(tmpdir(), "cv-vercel-test-"));
  const out = path.join(dir, "out");
  mkdirSync(path.join(out, "_next", "static", "chunks"), { recursive: true });
  mkdirSync(path.join(out, "guides"), { recursive: true });
  for (const file of ["index.html", "404.html", "_not-found.html", "privacy.html", "terms.html", "guides/install.html", "robots.txt"]) {
    writeFileSync(path.join(out, file), file);
  }
  writeFileSync(path.join(out, "_next", "static", "chunks", "app.js"), "js");
  writeFileSync(
    path.join(out, "_headers"),
    `# comment\n/*\n  Content-Security-Policy: ${policy}\n  X-Frame-Options: DENY\n\n/other\n  X-Other: no\n`,
  );
  return { dir, out, dest: path.join(dir, "output") };
}

const run = ({ out, dest }) => execFileSync(process.execPath, [script, "--out", out, "--dest", dest], { encoding: "utf8", stdio: "pipe" });

test("writes the build's headers on every response, with the script hashes", () => {
  const paths = fakeExport();
  try {
    run(paths);
    const config = JSON.parse(readFileSync(path.join(paths.dest, "config.json"), "utf8"));
    assert.equal(config.version, 3);
    const all = config.routes.find((r) => r.src === "^/(.*)$" && r.headers);
    assert.deepEqual(all.headers, { "Content-Security-Policy": POLICY, "X-Frame-Options": "DENY" });
    assert.equal(all.continue, true);
    // Headers come before the filesystem, so files and the 404 page get them too.
    const order = config.routes.map((r) => r.handle ?? r.src);
    assert.ok(order.indexOf("^/(.*)$") < order.indexOf("filesystem"));
    assert.deepEqual(config.routes.at(-1), { src: "^/(.*)$", status: 404, dest: "/404.html" });
    const cache = config.routes.find((r) => r.src === "^/_next/static/(.*)$");
    assert.equal(cache.headers["Cache-Control"], "public, max-age=31536000, immutable");
  } finally {
    rmSync(paths.dir, { recursive: true, force: true });
  }
});

test("serves pages without .html and copies every file but _headers", () => {
  const paths = fakeExport();
  try {
    run(paths);
    const config = JSON.parse(readFileSync(path.join(paths.dest, "config.json"), "utf8"));
    assert.deepEqual(config.overrides, {
      "guides/install.html": { path: "guides/install" },
      "privacy.html": { path: "privacy" },
      "terms.html": { path: "terms" },
    });
    const statics = path.join(paths.dest, "static");
    for (const file of ["index.html", "404.html", "privacy.html", "robots.txt", "_next/static/chunks/app.js"]) {
      assert.ok(existsSync(path.join(statics, file)), `${file} was not copied`);
    }
    assert.ok(!existsSync(path.join(statics, "_headers")), "_headers must not be served as a file");
  } finally {
    rmSync(paths.dir, { recursive: true, force: true });
  }
});

test("refuses an export whose policy has no script hashes", () => {
  const paths = fakeExport("default-src 'self'; script-src 'self'; frame-ancestors 'none'");
  try {
    assert.throws(() => run(paths), /no script hashes/);
    assert.ok(!existsSync(path.join(paths.dest, "config.json")));
  } finally {
    rmSync(paths.dir, { recursive: true, force: true });
  }
});
