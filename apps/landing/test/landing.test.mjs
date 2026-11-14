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
  // Exceptions: brand art (app icon gradient) and sample content (the palettes shown in pictures).
  const allowed = ["app-icon.tsx", "hero-sentence.tsx", "your-ai.tsx", "save-previews.tsx", "globals.css", "layout.tsx", "icon.svg"];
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

test("every favicon name has a file", () => {
  const source = readFileSync(path.join(root, "components/ui/favicon.tsx"), "utf8");
  const union = source.slice(source.indexOf("export type FaviconName"), source.indexOf(";", source.indexOf("export type FaviconName")));
  const names = [...union.matchAll(/"([a-z]+)"/g)].map((m) => m[1]);
  assert.ok(names.length >= 18, `found ${names.length} names`);
  const missing = names.filter((n) => !existsSync(path.join(root, "public/images/fav", `${n}.webp`)));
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

test("CSS spring easings match the motion system in lib/motion.ts", () => {
  const css = readFileSync(path.join(root, "app/globals.css"), "utf8");
  const ts = readFileSync(path.join(root, "lib/motion.ts"), "utf8");
  const names = { smooth: "spring", snappy: "snappy", pop: "pop", gentle: "gentle", float: "float" };
  for (const [name, cssName] of Object.entries(names)) {
    const inCss = css.match(new RegExp(`--ease-${cssName}: (linear\\([^)]*\\));`))?.[1];
    const block = ts.slice(ts.indexOf(`  ${name}: {\n    duration:`));
    const inTs = block.match(/easing:\s*"(linear\([^)]*\))"/)?.[1];
    assert.ok(inCss, `--ease-${cssName} in globals.css`);
    assert.equal(inCss, inTs, `${name} differs between globals.css and lib/motion.ts`);
  }
});

test("hero pills loop on one clock, never pause for hover or focus, and have a Pause control", () => {
  const state = readFileSync(path.join(root, "components/hero/hero-state.tsx"), "utf8");
  const sentence = readFileSync(path.join(root, "components/hero/hero-sentence.tsx"), "utf8");
  assert.match(state, /export const HERO_STEP_SECONDS = \d+(\.\d+)?;/, "one named constant for the step");
  assert.match(state, /interval: HERO_STEP_SECONDS \* 1000/, "the clock uses the constant");
  for (const source of [state, sentence]) {
    assert.doesNotMatch(source, /useHoverFocusPause|focusin|onPointerEnter/);
  }
  // The only thing that stops the clock on screen is the visitor's own Pause (WCAG 2.2.2).
  assert.match(state, /paused: userPaused \}\)/);
  assert.match(sentence, /aria-label=\{paused \? "Play the moving words" : "Pause the moving words"\}/);
});
