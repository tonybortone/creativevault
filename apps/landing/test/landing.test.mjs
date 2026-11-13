// Checks that run without a browser: copy rules from CLAUDE.md and, after `npm run build`, the exported page.
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");

function sourceFiles(dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) out.push(...sourceFiles(full));
    else if (/\.(tsx?|css|vtt|md)$/.test(name)) out.push(full);
  }
  return out;
}

const SOURCES = ["app", "components", "lib", "public/media", "README.md"].flatMap((p) => {
  const full = path.join(root, p);
  if (!existsSync(full)) return [];
  return statSync(full).isDirectory() ? sourceFiles(full) : [full];
});

test("no em or en dashes anywhere in the copy or comments", () => {
  const offenders = SOURCES.filter((f) => /[–—]/.test(readFileSync(f, "utf8")));
  assert.deepEqual(offenders.map((f) => path.relative(root, f)), []);
});

test("UI code uses tokens, not raw hex colours, outside the documented exceptions", () => {
  // Exceptions: brand art (app icon gradient), sample content (palettes), the OG image renderer.
  const allowed = ["app-icon.tsx", "hero-sentence.tsx", "your-ai.tsx", "opengraph-image.tsx", "apple-icon.tsx", "globals.css", "layout.tsx", "icon.svg"];
  const offenders = SOURCES.filter((f) => /\.tsx$/.test(f) && !allowed.includes(path.basename(f))).filter((f) =>
    /#[0-9a-fA-F]{6}\b/.test(readFileSync(f, "utf8")),
  );
  assert.deepEqual(offenders.map((f) => path.relative(root, f)), []);
});

test("every image referenced from code exists in public", () => {
  const refs = new Set();
  for (const f of SOURCES.filter((f) => /\.tsx?$/.test(f))) {
    for (const m of readFileSync(f, "utf8").matchAll(/["'`](\/(?:images|media)\/[^"'`$]+)["'`]/g)) refs.add(m[1]);
    for (const m of readFileSync(f, "utf8").matchAll(/name="([a-z0-9-]+)"/g)) {
      if (existsSync(path.join(root, "public/images", `${m[1]}.webp`))) refs.add(`/images/${m[1]}.avif`);
    }
  }
  const missing = [...refs].filter((r) => !existsSync(path.join(root, "public", r)));
  assert.deepEqual(missing, []);
});

const page = path.join(root, "out/index.html");

test("exported page: language, one h1, metadata and structured data", { skip: !existsSync(page) && "run npm run build first" }, () => {
  const html = readFileSync(page, "utf8");
  assert.match(html, /<html lang="en"/);
  assert.equal((html.match(/<h1[\s>]/g) ?? []).length, 1);
  assert.match(html, /<title>[^<]+<\/title>/);
  assert.match(html, /<meta name="description"/);
  assert.match(html, /<link rel="canonical"/);
  assert.match(html, /<meta property="og:image"/);
  assert.match(html, /"@type":"FAQPage"/);
  assert.doesNotMatch(html, /localhost/);
  assert.ok(existsSync(path.join(root, "out/sitemap.xml")), "sitemap.xml");
  assert.ok(existsSync(path.join(root, "out/robots.txt")), "robots.txt");
});
