// Checks that run without a browser: copy rules from CLAUDE.md and, after `npm run build`, the exported page.
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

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
  // Exceptions: the favicon (app/icon.svg), the theme colour in layout.tsx and the token mapping in globals.css.
  // Colours of real saves live in lib/captured.json.
  const allowed = ["globals.css", "layout.tsx", "icon.svg"];
  const offenders = SOURCES.filter((f) => /\.tsx$/.test(f) && !allowed.includes(path.basename(f))).filter((f) =>
    /#[0-9a-fA-F]{6}\b/.test(readFileSync(f, "utf8")),
  );
  assert.deepEqual(offenders.map((f) => path.relative(root, f)), []);
});

test("every image referenced from code exists in public", () => {
  // The real captures (images/real, media) come from the capture (L3); test/launch.test.mjs checks them, and their
  // sizes, in a production build.
  const captured = (ref) => /^\/(?:images\/real|media)\//.test(ref);
  const refs = new Set();
  for (const f of SOURCES.filter((f) => /\.tsx?$/.test(f))) {
    for (const m of readFileSync(f, "utf8").matchAll(/["'`](\/(?:images|media)\/[^"'`$]+)["'`]/g)) {
      for (const ref of m[1].split(",").map((s) => s.trim().split(/\s+/)[0])) if (!captured(ref)) refs.add(ref);
    }
    for (const m of readFileSync(f, "utf8").matchAll(/name="([a-z0-9-]+)"/g)) {
      if (existsSync(path.join(root, "public/images", `${m[1]}.webp`))) refs.add(`/images/${m[1]}.avif`);
    }
  }
  const missing = [...refs].filter((r) => !existsSync(path.join(root, "public", r)));
  assert.deepEqual(missing, []);
});

test("the only other companies' marks are the AI apps' marks in the hero, from Simple Icons", () => {
  // The founder's one exception (30 Nov 2026, CLAUDE.md): the hero shows the marks of the AI apps it works with,
  // from Simple Icons (CC0), in their Simple Icons colours (2 Dec 2026). No favicons of sites, no other logos.
  assert.ok(!existsSync(path.join(root, "public/images/fav")), "public/images/fav is gone");
  assert.ok(!existsSync(path.join(root, "components/ui/favicon.tsx")), "components/ui/favicon.tsx is gone");
  const marks = readFileSync(path.join(root, "lib/ai-marks.ts"), "utf8");
  assert.match(marks, /Simple Icons 16\.37\.0 \(CC0 1\.0/, "the marks name their source and licence");
  assert.deepEqual([...marks.matchAll(/name: "([^"]+)"/g)].map((m) => m[1]), ["Claude", "Gemini", "Cursor"]);
  // Each colour is the one Simple Icons 16.37.0 gives the brand; Cursor's black would vanish, so it takes the text colour.
  assert.deepEqual([...marks.matchAll(/color: (?:"(#[0-9A-F]{6})"|(null))/g)].map((m) => m[1] ?? m[2]), ["#D97757", "#8E75B2", "null"]);
  const notices = readFileSync(path.join(root, "../../THIRD_PARTY_NOTICES.md"), "utf8");
  assert.match(notices, /apps\/landing\/lib\/ai-marks\.ts/, "THIRD_PARTY_NOTICES.md records them");
});

test("the downloads and the source link go to the public GitHub repository", () => {
  const site = readFileSync(path.join(root, "lib/site.ts"), "utf8");
  const repo = "https://github.com/tonybortone/creativevault";
  assert.match(site, new RegExp(`downloadMac: "${repo}/releases/latest"`));
  assert.match(site, new RegExp(`addToChrome: "${repo}#add-the-extension-to-chrome"`));
  assert.match(site, new RegExp(`source: "${repo}"`));
  // The README heading Add to Chrome opens.
  const readme = readFileSync(path.join(root, "../../README.md"), "utf8");
  assert.match(readme, /^### Add the extension to Chrome$/m);
  const footer = readFileSync(path.join(root, "components/sections/site-footer.tsx"), "utf8");
  assert.match(footer, /LINKS\.source/);
  assert.match(footer, /LINKS\.author/);
});

/** The one line installer the founder approved (30 Nov 2026), exactly as scripts/install.sh is run. */
const INSTALL_SCRIPT = "https://raw.githubusercontent.com/tonybortone/creativevault/main/scripts/install.sh";
const INSTALL_COMMAND = `curl -fsSL ${INSTALL_SCRIPT} | sh`;

/** The exported page, when a build is newer than every given source; an older export is left to the next build. */
function freshExport(...sources) {
  const exported = path.join(root, "out/index.html");
  if (!existsSync(exported)) return null;
  const built = statSync(exported).mtimeMs;
  return sources.every((s) => statSync(path.join(root, s)).mtimeMs <= built) ? readFileSync(exported, "utf8") : null;
}

test("the install command is in lib/site.ts exactly as approved", () => {
  const site = readFileSync(path.join(root, "lib/site.ts"), "utf8");
  assert.ok(site.includes(`command: "${INSTALL_COMMAND}",`), "INSTALL.command is the approved command, as a plain string");
  assert.ok(site.includes(`script: "${INSTALL_SCRIPT}",`), "INSTALL.script is the script it runs");
  assert.match(site, /anchor: "install",/, "INSTALL.anchor is the install box's id");
});

test("the open source card holds the install box, and the hero's note links to it", () => {
  const section = readFileSync(path.join(root, "components/sections/open-source.tsx"), "utf8");
  assert.match(section, /import \{ InstallCommand \} from "@\/components\/ui\/install-command";/);
  assert.match(section, /<InstallCommand \/>/, "the box is in the card");
  assert.ok(section.indexOf("<ChromeCta />") < section.indexOf("<InstallCommand />"), "under the two buttons");
  assert.ok(section.indexOf("<InstallCommand />") < section.indexOf("LINKS.source"), "above the link to the code");
  assert.doesNotMatch(section, /InstallNote/, "the card's old note is gone");

  const box = readFileSync(path.join(root, "components/ui/install-command.tsx"), "utf8");
  assert.match(box, /^"use client";/, "a client component");
  assert.match(box, /id=\{INSTALL\.anchor\}/, "the box carries the id the hero links to");
  assert.match(box, /\{INSTALL\.command\}/, "it shows the command from lib/site.ts");
  assert.match(box, /navigator\.clipboard\.writeText\(INSTALL\.command\)/, "Copy uses the Clipboard API");
  assert.match(box, /selection\.addRange\(range\)/, "and selects the command where that is refused");
  assert.match(box, /aria-label=\{label\.name\}/, "the button has a name");
  assert.match(box, /data-needs-js=""/, "Copy is hidden without JavaScript");
  assert.match(box, /min-h-11/, "a 44 px target on phones");
  assert.match(box, /RESET_MS = 2000;/, "Copied shows for 2 s");
  assert.match(box, /whitespace-nowrap|w-max/, "the command stays on one line");
  assert.match(box, /overflow-x-auto/, "and scrolls inside the box, never the page");
  assert.match(box, />Install with one command</);

  const note = readFileSync(path.join(root, "components/ui/cta.tsx"), "utf8");
  assert.match(note, /href=\{`#\$\{INSTALL\.anchor\}`\}/, "the hero's note links to the box");
  assert.match(note, /href=\{LINKS\.installSteps\}/, "and still to the README's steps");

  const html = freshExport("components/ui/install-command.tsx", "components/sections/open-source.tsx", "components/ui/cta.tsx", "lib/site.ts");
  if (!html) return;
  const card = html.slice(html.indexOf('aria-labelledby="open-source-title"'), html.indexOf('aria-labelledby="questions-title"'));
  assert.match(card, /id="install"/, "the exported open source section holds the box");
  assert.ok(card.includes(INSTALL_COMMAND), "with the command");
  assert.match(html, /href="#install"/, "the exported hero links to it");
});

test("the FAQ answers whether an AI can install it, near the top", () => {
  const faq = readFileSync(path.join(root, "lib/faq.ts"), "utf8");
  const questions = [...faq.matchAll(/^ {4}q: "([^"]+)",$/gm)].map((m) => m[1]);
  const at = questions.indexOf("Can my AI install it for me?");
  assert.ok(at > -1, "the question is in lib/faq.ts");
  assert.ok(at < 3, `it is near the top of the list (position ${at + 1})`);
  const answer = faq.slice(faq.indexOf('q: "Can my AI install it for me?"')).match(/a: "([^"]+)",\n {4}shown: true,/)?.[1] ?? "";
  for (const part of ["Claude Code, Codex or Cursor", "Terminal", "checksums", "Applications", "Chrome extension still needs one step"]) {
    assert.ok(answer.includes(part), `the answer says ${part}`);
  }
  const html = freshExport("lib/faq.ts");
  if (html) assert.ok(html.includes("Can my AI install it for me?"), "the exported page asks it");
});

test("Privacy and Terms are real pages of the site, linked from the footer and listed in the sitemap", () => {
  const site = readFileSync(path.join(root, "lib/site.ts"), "utf8");
  assert.match(site, /privacy: "\/privacy"/);
  assert.match(site, /terms: "\/terms"/);
  const footer = readFileSync(path.join(root, "components/sections/site-footer.tsx"), "utf8");
  assert.match(footer, /LINKS\.privacy/);
  assert.match(footer, /LINKS\.terms/);
  for (const name of ["privacy", "terms"]) {
    assert.ok(existsSync(path.join(root, `app/${name}/page.tsx`)), `app/${name}/page.tsx`);
    assert.match(readFileSync(path.join(root, "app/sitemap.ts"), "utf8"), new RegExp(`SITE_URL\\}/${name}\``));
  }
  const legal = readFileSync(path.join(root, "lib/legal.ts"), "utf8");
  assert.match(legal, /updated: UPDATED/);
  assert.match(legal, /const contact: Inline = \{ text: "hello@designcheer\.com", href: LINKS\.contact \}/);
});

const legalPage = (name) => path.join(root, `out/${name}.html`);
test("exported Privacy and Terms: one h1 each, their own canonical link, nothing from other origins", { skip: !existsSync(legalPage("privacy")) && "run npm run build first" }, () => {
  for (const name of ["privacy", "terms"]) {
    const html = readFileSync(legalPage(name), "utf8");
    assert.equal((html.match(/<h1[\s>]/g) ?? []).length, 1, `${name}: one h1`);
    assert.match(html, new RegExp(`<link rel="canonical" href="[^"]*/${name}"`), `${name}: canonical`);
    assert.match(html, /<title>[^<]+ \| CreativeVault<\/title>/, `${name}: title`);
    assert.match(html, /<meta property="og:locale" content="en_GB"\/>/, `${name}: og:locale`);
    const isExternal = (u) => /^(?:https?:)?\/\//.test(u);
    const urls = [...html.matchAll(/\s(?:src|srcset|imagesrcset|poster)="([^"]+)"/gi)].flatMap((m) => m[1].split(",").map((s) => s.trim().split(/\s+/)[0]));
    const links = [...html.matchAll(/<link\b[^>]*>/g)]
      .map((m) => m[0])
      .filter((tag) => !/rel="(?:canonical|alternate)"/.test(tag))
      .map((tag) => tag.match(/href="([^"]+)"/)?.[1] ?? "");
    assert.deepEqual([...urls, ...links].filter(isExternal), [], `${name}: loads nothing from other origins`);
  }
});

// The page every unknown address gets (scripts/vercel-output.mjs, scripts/preview.mjs). An export older than
// app/not-found.tsx still holds Next's default page, so it waits for a build.
const notFound = path.join(root, "out/404.html");
const notFoundSkip = !existsSync(notFound)
  ? "run npm run build first"
  : statSync(notFound).mtimeMs < statSync(path.join(root, "app/not-found.tsx")).mtimeMs && "out/404.html is older than app/not-found.tsx: run npm run build";
test("exported 404: a main with one h1, its own title, only Next's noindex, no canonical, a link home", { skip: notFoundSkip }, () => {
  const html = readFileSync(notFound, "utf8");
  assert.equal((html.match(/<main[\s>]/g) ?? []).length, 1, "one main landmark");
  assert.equal((html.match(/<h1[\s>]/g) ?? []).length, 1, "one h1");
  assert.deepEqual(html.match(/<title>[^<]*<\/title>/g), ["<title>Page not found | CreativeVault</title>"], "one title, its own");
  assert.deepEqual(html.match(/<meta name="robots"[^>]*>/g), ['<meta name="robots" content="noindex"/>'], "one robots tag, noindex");
  assert.doesNotMatch(html, /<link rel="canonical"/, "no canonical link to the home page");
  assert.match(html, /<a [^>]*href="\/"/, "a link home");
  assert.doesNotMatch(html, /background:#fff/, "not Next's default white page");
  // Its own head: no share picture of the home page, and its own description.
  assert.doesNotMatch(html, /property="og:image"|name="twitter:image"|summary_large_image/, "no share card with the home picture");
  assert.match(html, /<meta name="description" content="There is nothing at this address\."\/>/, "its own description");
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

test("the Pause controls are out of sight and out of the pointer's way until they have keyboard focus", () => {
  const only = readFileSync(path.join(root, "lib/keyboard-only.ts"), "utf8");
  assert.match(only, /export const KEYBOARD_ONLY = "pointer-events-none opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100";/);
  for (const file of ["components/hero/hero-sentence.tsx", "components/motion/loops-pause.tsx", "components/ui/loop-video.tsx"]) {
    assert.match(readFileSync(path.join(root, file), "utf8"), /KEYBOARD_ONLY,/, `${file} uses KEYBOARD_ONLY`);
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
  // The still has no pointer picker; the AI pill shows the apps' marks from lib/ai-marks.ts, and the clock counts them.
  assert.doesNotMatch(state, /setPointed/);
  assert.doesNotMatch(sentence, /\/images\/fav\/|<Favicon/);
  assert.match(sentence, /AI_MARKS\[index\]/);
  assert.match(state, /export const AI_APP_COUNT = AI_MARKS\.length;/);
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
    const tagged = new RegExp(`feature(?::|=) ?"${id}"`).test(tsx);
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

/** The source of each top level `export function` in a file, up to its closing brace at the start of a line. */
function exportedFunctions(source) {
  return [...source.matchAll(/^export function (\w+)\(/gm)].map((m) => {
    const body = source.slice(m.index, source.indexOf("\n}\n", m.index) + 2);
    return { name: m[1], body };
  });
}

test("bento loops stay calm: two builders per moving card, at most 14 s, no overshoot, the reduced ones opacity only", () => {
  const loops = readFileSync(path.join(root, "components/bento/loops.ts"), "utf8");
  const fns = exportedFunctions(loops);
  assert.deepEqual(fns.map((f) => f.name).sort(), ["arrivalsLoop", "arrivalsLoopReduced", "searchLoop", "searchLoopReduced"]);
  for (const { name, body } of fns) {
    const lengths = [...body.matchAll(/length: (\d+),/g)].map((m) => Number(m[1]));
    assert.equal(lengths.length, 1, `${name} has one length`);
    assert.ok(lengths[0] <= 14000, `${name} loops in ${lengths[0]} ms`);
    assert.match(body, /rest: \d+/, `${name} has a rest frame`);
    assert.doesNotMatch(body, /reset:/, `${name} has no reset`);
    if (name.endsWith("Reduced")) assert.doesNotMatch(body, /transform/, `${name} moves opacity only`);
    if (name !== "searchLoop") assert.doesNotMatch(body, /\btext\b/, `${name} has no text tracks`);
  }
  assert.doesNotMatch(loops, /\bpop\b/, "no overshooting spring");
  assert.doesNotMatch(loops, /\b(?:width|height|top|left|margin|filter|zIndex|z-index)\s*:/, "transform and opacity only");
  // Card B's stack: a preserve-3d context, and every position is a translate3d.
  const arrivals = readFileSync(path.join(root, "components/bento/arrivals.tsx"), "utf8");
  assert.match(arrivals, /\[transform-style:preserve-3d\]/);
  const transforms = [...loops.matchAll(/transform: "([^"]+)"/g)].map((m) => m[1]).filter((t) => /scale\(0\.(?:98|95|9|88)\)|scale\(1\)/.test(t));
  assert.ok(transforms.length >= 5 && transforms.every((t) => t.includes("translate3d")), "every stack position has a translate3d");

  const engine = readFileSync(path.join(root, "components/motion/use-loop.ts"), "utf8");
  assert.match(engine, /const START_GAP = \d+;/, "cards start one after another");
  assert.match(engine, /amount = 0\.6/, "a card plays only when mostly on screen");
  assert.match(engine, /useReducedMotionLive\(\)/, "reduced motion, read live, picks the reduced builder");
  assert.match(engine, /pointerType !== "mouse"/, "only a mouse holds a card");
  for (const state of ["running", "held", "paused"]) assert.match(engine, new RegExp(`"${state}"`), `data-loop ${state}`);
  assert.doesNotMatch(engine, /focusin/, "no focus handling: cards have no tab stops");

  const css = readFileSync(path.join(root, "app/globals.css"), "utf8");
  assert.match(css, /\.demo-caret \{\s*opacity: 0;/, "the caret is hidden by default");
  assert.match(css, /\[data-loop="running"\] \.demo-caret \{[^}]*animation:/, "it blinks while the loop runs");
  assert.match(css, /\[data-loop="held"\] \.demo-caret \{[^}]*animation: none/, "it is solid while held");

  const pause = readFileSync(path.join(root, "components/motion/loops-pause.tsx"), "utf8");
  assert.match(pause, /"Play the card animations" : "Pause the card animations"/);
});

const captured = JSON.parse(readFileSync(path.join(root, "lib/captured.json"), "utf8"));
const notCaptured = !captured.capturedAt && "lib/captured.json is the stub until the capture (L3)";

test("card A lights exactly the real hits among its thumbnails", { skip: notCaptured }, () => {
  const { grid, phone, steps } = captured.search;
  for (const step of steps) {
    const expected = step.hits.filter((h) => grid.includes(h.id)).map((h) => h.id);
    assert.deepEqual(step.lit, expected, `${step.query}: lit is every hit in the grid, in hit order`);
    assert.ok(step.lit.some((id) => phone.includes(id)), `${step.query}: at least one phone thumbnail lights`);
  }
  const words = steps.find((s) => s.kind === "text");
  assert.ok(words?.lit.every((id) => words.hits.find((h) => h.id === id)?.reason === "text in image"), "the words step lights by text in image");
  // Every lit save has a reason, so every lit thumbnail carries a chip with the app's own label.
  for (const step of steps) {
    for (const id of step.lit) assert.ok(step.hits.find((h) => h.id === id)?.reason, `${step.query}: ${id} has a reason label`);
  }
  const loops = readFileSync(path.join(root, "components/bento/loops.ts"), "utf8");
  assert.match(loops, /length: 10800, rest: 2000/, "the rest frame is step 1, lit");

  // The server HTML is that rest frame: step 1's query in the field, step 1's chips the visible ones, each label the
  // hit's reason.
  if (!existsSync(page)) return;
  const html = readFileSync(page, "utf8");
  assert.equal(html.match(/data-demo-part="query"[^>]*>([^<]*)</)?.[1], steps[0].query, "the field holds step 1's query");
  const chips = [...html.matchAll(/<span data-demo-part="chip" data-step="(\d+)"[^>]*style="opacity:([\d.]+)"[^>]*>/g)].map((m) => ({
    step: Number(m[1]),
    opacity: Number(m[2]),
    label: html.slice(m.index).match(/tabular-nums[^"]*">([^<]*)</)?.[1],
  }));
  steps.forEach((step, s) => {
    const shown = chips.filter((c) => c.step === s);
    assert.ok(shown.every((c) => c.opacity === (s === 0 ? 1 : 0)), `step ${s + 1} chips are ${s === 0 ? "visible" : "hidden"} at rest`);
    const expected = grid.filter((id) => step.lit.includes(id)).map((id) => step.hits.find((h) => h.id === id)?.reason);
    assert.deepEqual(shown.map((c) => c.label).sort(), expected.sort(), `step ${s + 1}: every chip label is its hit's reason`);
  });
});

test("card B's receipts follow the extension's rules", { skip: notCaptured }, async () => {
  const rules = await import(path.join(root, "capture/receipt-rules.mjs"));
  for (const receipt of captured.receipts) {
    assert.deepEqual(rules.receiptParts(receipt.inputs), receipt.parts, `${receipt.target}: parts`);
    assert.deepEqual(rules.receiptSwatches(receipt.inputs), receipt.swatches, `${receipt.target}: dots`);
  }
});

test("card D says what the app says about its default library", () => {
  const card = readFileSync(path.join(root, "components/bento/your-macs.tsx"), "utf8");
  const text = card.match(/DEFAULT_LIBRARY = "([^"]+)"/)?.[1];
  assert.ok(text, "the chip text in your-macs.tsx");
  const mac = readFileSync(path.join(root, "../mac/Tests/CreativeVaultCoreTests/ModelTests.swift"), "utf8");
  assert.ok(mac.includes(`shortDisplayName(for: AppPaths.defaultLibrary) == "${text}"`), "the same text as ModelTests.swift");
});

test("videos are silent, inline, looping, lazy and have a poster; WebM comes before MP4", () => {
  const files = SOURCES.filter((f) => f.endsWith(".tsx") && f.includes(`${path.sep}components${path.sep}`));
  for (const file of files) {
    const source = readFileSync(file, "utf8");
    for (const m of source.matchAll(/<video\b([^>]*)>/g)) {
      for (const attr of ["muted", "playsInline", "loop", 'preload="none"', "poster="]) {
        assert.ok(m[1].includes(attr), `${path.relative(root, file)}: <video> has ${attr}`);
      }
    }
  }
  const video = readFileSync(path.join(root, "components/ui/loop-video.tsx"), "utf8");
  assert.ok(video.indexOf("video/webm") > -1 && video.indexOf("video/webm") < video.indexOf("video/mp4"), "WebM before MP4");
});

/** Code without its comments, so notes about sources (marked.dev, the Swift files) are not read as page content. */
const withoutComments = (code) => code.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'`])\/\/.*$/gm, "$1");

/** Common English words: a string holding one of them as a whole word reads as a sentence, not as a class list. */
const PROSE_WORDS = new Set(
  "a an and any are as at be by can each every for from has have in into is it its no not of on one only or so than that the then this to with without you your".split(" "),
);

/**
 * The words of a string that reads as prose, or [] for code. JSX text is always prose. A string literal is prose when
 * it has a space, none of the marks of code (braces, brackets, an equals sign, a Tailwind variant such as md:flex, a
 * call such as cubic-bezier(, a CSS unit such as 12px or 100vw), and something only sentences have: a capital first
 * word, a common English word, or a comma or full stop before a space. Paths, addresses and file names are left out.
 */
function proseWords(text, jsx) {
  if (!jsx && (!/\S\s+\S/.test(text) || /[{}[\]<>=]|\b[a-z]+:[a-z[!-]|[A-Za-z]\(|\d(?:px|vw|vh|ms|em|rem|fr|w|x)\b/.test(text))) return [];
  const words = text
    .split(/\s+/)
    .filter((w) => w && !/[/@#.:]\w/.test(w))
    .map((w) => w.replace(/^[("'‘“]+|[)"'’”,.;:!?]+$/g, ""));
  const sentence = /^\s*[A-Z][a-z]/.test(text) || /[.,;!?]\s/.test(text) || words.some((w) => PROSE_WORDS.has(w.toLowerCase()));
  return jsx || sentence ? words : [];
}

/** Words joined by a hyphen (open-source, real-time) among the prose words of a string. */
const compoundsIn = (text, jsx = false) => proseWords(text, jsx).filter((w) => /^[A-Za-z]+(?:-[A-Za-z]+)+$/.test(w));

test("prose detection: sentences are prose; class lists, CSS values, media queries and paths are not", () => {
  for (const text of ["Free and open-source", "a real-time search", "Drag-and-drop any card.", "Save it, then copy-paste it"]) {
    assert.notDeepEqual(compoundsIn(text), [], `${text} is prose with a compound`);
  }
  assert.deepEqual(compoundsIn("save in real-time", true), ["real-time"], "JSX text is always prose");
  for (const text of [
    "flex items-center justify-between gap-4",
    "inline-flex shrink-0 items-center rounded-pill whitespace-nowrap select-none",
    "h-full md:col-span-2 lg:col-span-3",
    "transition-[opacity,scale] duration-[380ms] ease-in-out",
    "cubic-bezier(0.22, 1, 0.36, 1)",
    "(prefers-reduced-motion: reduce)",
    "(min-width: 1080px) 1000px, 100vw",
    "/images/real/hero-library-1x.avif 1000w, /images/real/hero-library.avif 2000w",
    "[data-reveal],[data-reveal] [style]{opacity:1!important}",
    "translate3d(0, 0, 0) scale(0.98)",
  ]) {
    assert.deepEqual(compoundsIn(text), [], `${text} is code`);
  }
  assert.deepEqual(compoundsIn("Your library is a folder at ~/CreativeVault/my-saves, every save in it"), [], "paths are left out");
  assert.deepEqual(compoundsIn("The legal basis is a well-known rule (GDPR, article 6(1)(f))."), ["well-known"], "a cited article is not a call");
});

test("copy rules in every string: no we, our or us, no spaced hyphen, no hyphenated compounds", () => {
  const skipCalls = new Set(["cn", "matchMedia", "querySelector", "querySelectorAll", "closest", "getAttribute", "setAttribute"]);
  const rules = [
    [/\b(?:we|our|us)\b/i, "we, our or us"],
    [/ - /, "a spaced hyphen"],
    [/\b(?:set-up|one-time|built-in|sign-up|e-mail)\b/i, "a hyphenated compound"],
  ];
  const found = [];
  const files = ["app", "components", "lib"].flatMap((p) => sourceFiles(path.join(root, p))).filter((f) => /\.tsx?$/.test(f));
  for (const file of files) {
    const source = ts.createSourceFile(file, readFileSync(file, "utf8"), ts.ScriptTarget.Latest, true, file.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS);
    const check = (text, node, jsx = false) => {
      const where = `${path.relative(root, file)}:${source.getLineAndCharacterOfPosition(node.getStart()).line + 1}`;
      const before = found.length;
      for (const [rule, what] of rules) if (rule.test(text)) found.push(`${where} has ${what}: ${text.trim().slice(0, 60)}`);
      // Any other words joined by a hyphen, in prose only: class lists and CSS values keep theirs.
      const compounds = compoundsIn(text, jsx);
      if (found.length === before && compounds.length) found.push(`${where} has a hyphenated compound (${compounds.join(", ")}): ${text.trim().slice(0, 60)}`);
    };
    const visit = (node) => {
      if (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) return;
      if (ts.isJsxAttribute(node) && ["className", "style"].includes(node.name.getText(source))) return;
      if (ts.isCallExpression(node)) {
        const callee = node.expression;
        const name = ts.isIdentifier(callee) ? callee.text : ts.isPropertyAccessExpression(callee) ? callee.name.text : "";
        if (skipCalls.has(name)) return;
      }
      if (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node) || ts.isTemplateHead(node) || ts.isTemplateMiddle(node) || ts.isTemplateTail(node)) check(node.text, node);
      if (ts.isJsxText(node)) check(node.getText(source), node, true);
      ts.forEachChild(node, visit);
    };
    visit(source);
  }
  assert.deepEqual(found, []);
});

test("CreativeVault is free and open source: no price, trial, save limit or licence key on the page", () => {
  const files = ["app", "components", "lib"].flatMap((p) => sourceFiles(path.join(root, p)));
  const paywall = /€|\bfree saves?\b|\btrial\b|licen[cs]e key|\bunlock\b|\bpay once\b|\bpricing\b|\bpurchase\b|\bup to 3 Macs\b/i;
  assert.deepEqual(files.filter((f) => paywall.test(readFileSync(f, "utf8"))).map((f) => path.relative(root, f)), []);
  const page = readFileSync(path.join(root, "app/page.tsx"), "utf8");
  assert.match(page, /price: "0"/, "the structured data offer is free");
});

test("connecting AI apps: the page never says MCP, never promises ChatGPT, and ships only with the app's helper", () => {
  const files = ["components", "lib"].flatMap((p) => sourceFiles(path.join(root, p))).filter((f) => path.relative(root, f) !== path.join("lib", "features.ts"));
  assert.deepEqual(files.filter((f) => /\bMCP\b/.test(readFileSync(f, "utf8"))).map((f) => path.relative(root, f)), []);
  const list = readFileSync(path.join(root, "lib/features.ts"), "utf8");
  const current = list.match(/export const CURRENT_RELEASE = "([^"]+)";/)?.[1];
  const connect = list.match(/^ {2}connectAi: \{ name: "([^"]+)", release: "([^"]+)" \},$/m);
  assert.ok(connect, "connectAi in lib/features.ts");
  // ChatGPT's desktop app cannot start a helper on this Mac, so no line about connecting names it.
  const faq = readFileSync(path.join(root, "lib/faq.ts"), "utf8");
  for (const text of [connect[1], faq]) assert.doesNotMatch(text, /\bconnect\w*\b[^."]*\bChatGPT\b/i);
  // AI apps connect through the MCP helper inside the Mac app (Settings, AI apps), so the feature can be in the
  // current release only when the app packages that helper.
  const packaging = readFileSync(path.join(root, "../../apps/mac/scripts/package-app.sh"), "utf8");
  if (connect[2] === current) assert.match(packaging, /Contents\/MacOS\/creativevault-mcp/, "the app carries its MCP helper");
});

test("exported page: five sections in order, five bento cards, the kinds tabs, the Pause controls, sized images", { skip: !existsSync(page) && "run npm run build first" }, () => {
  const html = readFileSync(page, "utf8");
  const sections = [...html.matchAll(/<section\b[^>]*aria-labelledby="([^"]+)"/g)].map((m) => m[1]);
  assert.deepEqual(sections, ["hero-title", "how-title", "save-title", "open-source-title", "questions-title"]);
  assert.equal((html.match(/<article\b/g) ?? []).length, 5, "five bento cards");
  // The tabs semantics come with scripts (kind-tabs.tsx useLive): the HTML has the labelled list and one button per
  // kind, with no tab roles, so a page without JavaScript announces no tabs that do nothing.
  assert.equal((html.match(/aria-label="Kinds of saves"/g) ?? []).length, 1, "one kinds list");
  assert.doesNotMatch(html, /role="tab(?:list|panel)?"/, "no tab roles before scripts run");
  const tabs = (readFileSync(path.join(root, "lib/kinds.ts"), "utf8").match(/^ {4}id: "/gm) ?? []).length;
  assert.equal((html.match(/id="[^"]*-tab-\d+"/g) ?? []).length, tabs, `${tabs} kinds tabs`);
  assert.equal((html.match(/aria-label="Pause the card animations"/g) ?? []).length, 1, "one Pause for the bento");
  assert.equal((html.match(/aria-label="Pause the moving words"/g) ?? []).length, 1, "the hero Pause");
  const unsized = [...html.matchAll(/<img\b[^>]*>/g)].map((m) => m[0]).filter((tag) => !/\swidth="/.test(tag) || !/\sheight="/.test(tag));
  assert.deepEqual(unsized, [], "every image has a width and a height");
  assert.match(html, /<meta property="og:image"/);
});

test("the app icon and favicon carry no gradient", () => {
  for (const file of ["app/icon.svg", "components/ui/app-icon.tsx"]) {
    assert.doesNotMatch(readFileSync(path.join(root, file), "utf8"), /Gradient|gradient\(/, file);
  }
});

test("favicon.ico holds the icon at 16 and 32 px, for clients that ask for /favicon.ico", () => {
  const ico = readFileSync(path.join(root, "app/favicon.ico"));
  assert.equal(ico.readUInt16LE(0), 0, "reserved");
  assert.equal(ico.readUInt16LE(2), 1, "an icon file");
  const sizes = Array.from({ length: ico.readUInt16LE(4) }, (_, i) => [ico[6 + i * 16] || 256, ico[7 + i * 16] || 256]);
  assert.deepEqual(sizes.sort((a, b) => a[0] - b[0]), [[16, 16], [32, 32]]);
});

test("apple-icon.png is 180 by 180", () => {
  const png = readFileSync(path.join(root, "app/apple-icon.png"));
  assert.equal(png.subarray(1, 4).toString("ascii"), "PNG", "a PNG file");
  assert.equal(png.readUInt32BE(16), 180, "width");
  assert.equal(png.readUInt32BE(20), 180, "height");
});

test("the app icon uses only colours that tokens.css defines", () => {
  // Code only: the doc comment shows var(--u) as an example of a CSS length for `size`.
  const icon = withoutComments(readFileSync(path.join(root, "components/ui/app-icon.tsx"), "utf8"));
  const tokens = readFileSync(path.join(root, "../../packages/tokens/dist/tokens.css"), "utf8");
  const names = [...icon.matchAll(/var\((--[\w-]+)\)/g)].map((m) => m[1]);
  assert.ok(names.length > 0, "the icon reads its colours from tokens");
  assert.deepEqual(names.filter((n) => !tokens.includes(`${n}:`)), []);
});

test("the app icon draws the shapes of icon-compact.svg, from geometry.json", () => {
  const shapes = (source) => ({
    rects: [...source.matchAll(/<rect\b([^>]*?)\/?>/g)].map((m) =>
      Object.fromEntries([...m[1].matchAll(/([\w-]+)="([^"]*)"/g)].map(([, k, v]) => [k === "strokeWidth" ? "stroke-width" : k, v])),
    ),
    d: source.match(/<path\b[^>]*?\sd="([^"]+)"/)?.[1],
  });
  const component = shapes(readFileSync(path.join(root, "components/ui/app-icon.tsx"), "utf8"));
  const compact = shapes(readFileSync(path.join(root, "../../packages/tokens/assets/icon/icon-compact.svg"), "utf8"));
  const g = JSON.parse(readFileSync(path.join(root, "../../packages/tokens/assets/icon/geometry.json"), "utf8"));
  const u = (v) => v * 824;
  const near = (actual, expected, what) => assert.ok(Math.abs(Number(actual ?? 0) - expected) <= 0.5, `${what}: ${actual} against ${expected}`);

  const keys = ["x", "y", "width", "height", "rx", "stroke-width"];
  for (let i = 0; i < 3; i++) for (const k of keys) near(component.rects[i][k], Number(compact.rects[i][k] ?? 0), `rect ${i} ${k}`);
  assert.equal(component.d, compact.d, "the ribbon is the same path");

  const [tile, back, front] = component.rects;
  near(tile.rx, u(g.tileCornerRadius), "tile corner");
  near(back.x, u(g.card.x + g.backOffset.width), "back card x");
  near(back.y, u(g.card.y + g.backOffset.height), "back card y");
  near(back.width, u(g.card.width), "back card width");
  near(back.height, u(g.card.height), "back card height");
  near(back.rx, u(g.cardCornerRadius), "back card corner");
  near(front.x, u(g.card.x + g.stroke / 2), "front card x");
  near(front.y, u(g.card.y + g.stroke / 2), "front card y");
  near(front.width, u(g.card.width - g.stroke), "front card width");
  near(front.height, u(g.card.height - g.stroke), "front card height");
  near(front.rx, u(g.cardCornerRadius - g.stroke / 2), "front card corner");
  near(front["stroke-width"], u(g.stroke), "stroke");

  const [, mx, my, lx] = component.d.match(/^M([\d.]+) ([\d.]+)L([\d.]+)/) ?? [];
  near(mx, u(g.ribbonCentreX - g.ribbonWidth / 2), "ribbon left");
  near(my, u(g.card.y), "ribbon top");
  near(lx, u(g.ribbonCentreX + g.ribbonWidth / 2), "ribbon right");
  const radii = [...component.d.matchAll(/A([\d.]+)/g)].map((m) => Number(m[1]));
  assert.equal(radii.length, 3, "three arcs");
  near(radii[0], u(g.ribbonCornerRadius), "ribbon corner");
  near(radii[1], u(g.ribbonNotchRadius), "ribbon notch");
  near(radii[2], u(g.ribbonCornerRadius), "ribbon corner");
});
