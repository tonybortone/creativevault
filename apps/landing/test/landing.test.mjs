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

test("every favicon has a file and passes the clearance gate", () => {
  const source = readFileSync(path.join(root, "components/ui/favicon.tsx"), "utf8");
  const union = source.slice(source.indexOf("export type FaviconName"), source.indexOf(";", source.indexOf("export type FaviconName")));
  const names = [...union.matchAll(/"([a-z]+)"/g)].map((m) => m[1]);
  assert.ok(names.length >= 1, `found ${names.length} names`);
  const missing = names.filter((n) => !existsSync(path.join(root, "public/images/fav", `${n}.webp`)));
  assert.deepEqual(missing, []);
  const content = readFileSync(path.join(root, "lib/content.ts"), "utf8");
  const slots = content.slice(content.indexOf("export const FAVICON_SLOT"));
  const unmapped = names.filter((n) => !new RegExp(`^\\s+${n}: "[A-Za-z0-9.]+",$`, "m").test(slots));
  assert.deepEqual(unmapped, [], "every favicon has a slot in FAVICON_SLOT");
  assert.match(source, /isCleared\(FAVICON_SLOT\[name\]\)/, "Favicon renders only cleared favicons");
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

test("one feature status list: versions come only from lib/features.ts, and every coming feature is tagged", () => {
  const list = readFileSync(path.join(root, "lib/features.ts"), "utf8");
  const current = list.match(/export const CURRENT_RELEASE = "(\d+\.\d+)";/)?.[1];
  assert.ok(current, "CURRENT_RELEASE in lib/features.ts");
  const features = [...list.matchAll(/^ {2}(\w+): \{ name: "[^"]+", release: "(\d+\.\d+|later)" \},$/gm)].map(([, id, release]) => ({ id, release }));
  assert.ok(features.length >= 5, `found ${features.length} features in lib/features.ts`);

  // No copy writes a version number by hand: the FAQ and the tags read it from the list.
  const code = SOURCES.filter((f) => /\.tsx?$/.test(f) && path.relative(root, f) !== path.join("lib", "features.ts"));
  const handWritten = code.filter((f) => /\b(?:version|coming in|comes in) \d+\.\d+/i.test(readFileSync(f, "utf8")));
  assert.deepEqual(handWritten.map((f) => path.relative(root, f)), []);

  // Features that ship together share one release.
  const groups = [["prompts", "code", "boards"]];
  for (const group of groups) {
    const releases = new Set(features.filter((f) => group.includes(f.id)).map((f) => f.release));
    assert.ok(releases.size <= 1, `${group.join(", ")} share one release`);
  }

  // Every coming feature is named as coming: in the FAQ, or by a Coming tag on the page. And the page says it.
  const faq = readFileSync(path.join(root, "lib/faq.ts"), "utf8");
  const tsx = code.filter((f) => f.endsWith(".tsx")).map((f) => readFileSync(f, "utf8")).join("\n");
  const html = existsSync(page) ? readFileSync(page, "utf8").toLowerCase() : null;
  for (const { id, release } of features.filter((f) => f.release !== current)) {
    const inFaq = new RegExp(`isComing\\("${id}"\\)`).test(faq);
    const tagged = new RegExp(`feature(?::|=) ?"${id}"`).test(tsx) || new RegExp(`features=\\{\\[[^\\]]*"${id}"`).test(tsx);
    assert.ok(inFaq || tagged, `${id} (${release}) is named as coming in the FAQ or by a Coming tag`);
    const label = release === "later" ? "Coming soon" : `Coming in ${release}`;
    if (html) assert.ok(html.includes(label.toLowerCase()), `the exported page says ${label}`);
  }

  // Search: its question is left out and the description says nothing about it while it is coming.
  assert.match(faq, /shown: !isComing\("search"\)/, "the search question shows only once search ships");
  const site = readFileSync(path.join(root, "lib/site.ts"), "utf8");
  assert.match(site, /SITE_DESCRIPTION = isComing\("search"\)\s*\?/, "two descriptions, chosen by the search feature");
});

test("security headers for the static host: strict CSP, no framing, no sniffing", () => {
  const headers = readFileSync(path.join(root, "public/_headers"), "utf8");
  const csp = headers.match(/Content-Security-Policy: (.+)/)?.[1] ?? "";
  for (const directive of ["default-src 'self'", "object-src 'none'", "base-uri 'self'", "form-action 'none'", "frame-ancestors 'none'"]) {
    assert.ok(csp.includes(directive), `CSP has ${directive}`);
  }
  assert.doesNotMatch(csp, /\*|https?:|unsafe-eval/, "CSP allows no other origin and no eval");
  assert.match(headers, /X-Content-Type-Options: nosniff/);
  assert.match(headers, /Referrer-Policy: strict-origin-when-cross-origin/);
  assert.match(headers, /Permissions-Policy: .*camera=\(\)/);
});

test("exported page loads nothing from other origins, so the CSP fits it", { skip: !existsSync(page) && "run npm run build first" }, () => {
  const html = readFileSync(page, "utf8");
  const isExternal = (u) => /^(?:https?:)?\/\//.test(u);
  const urls = [...html.matchAll(/\s(?:src|srcset|imagesrcset|poster)="([^"]+)"/gi)].flatMap((m) =>
    m[1].split(",").map((s) => s.trim().split(/\s+/)[0]),
  );
  const links = [...html.matchAll(/<link\b[^>]*>/g)]
    .map((m) => m[0])
    .filter((tag) => !/rel="(?:canonical|alternate)"/.test(tag))
    .map((tag) => tag.match(/href="([^"]+)"/)?.[1] ?? "");
  assert.deepEqual([...urls, ...links].filter(isExternal), []);
  // Inline scripts must be covered by the hashes written into out/_headers after the build.
  const built = readFileSync(path.join(root, "out/_headers"), "utf8");
  assert.match(built, /script-src 'self' 'sha256-/, "out/_headers carries the inline script hashes (npm run build)");
});

test("save card loops stay calm: 4 to 6 s, a rest before the reset, no bouncy springs, a page wide Pause", () => {
  const loops = readFileSync(path.join(root, "components/motion/save-loops.ts"), "utf8");
  const engine = readFileSync(path.join(root, "components/motion/use-loop.ts"), "utf8");
  const lengths = [...loops.matchAll(/length: (\d+),/g)].map((m) => Number(m[1]));
  assert.equal(lengths.length, 7, "one loop per save card");
  for (const length of lengths) assert.ok(length >= 4000 && length <= 6000, `loop of ${length} ms`);
  assert.doesNotMatch(loops, /\.pop\b|cssSprings\.pop|S\.pop/, "no overshooting springs in the loops");
  assert.doesNotMatch(loops, /\b(?:width|height|top|left|margin)\s*:\s*["`\d]/, "loops animate transform and opacity only");
  assert.match(engine, /const START_GAP = \d+;/, "cards start one after another");
  assert.match(engine, /amount = 0\.6/, "a card plays only when mostly on screen");
  const pause = readFileSync(path.join(root, "components/motion/loops-pause.tsx"), "utf8");
  assert.match(pause, /"Play the card animations" : "Pause the card animations"/);
});
