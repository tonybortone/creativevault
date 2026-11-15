// Launch guard. `npm run build` runs this first (prebuild), so a production build fails while the store links are
// placeholders, while the real capture is missing or over budget, and while a slot the page needs is not cleared.
// A build counts as production when NEXT_PUBLIC_SITE_URL is set.
import assert from "node:assert/strict";
import { existsSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const production = Boolean(process.env.NEXT_PUBLIC_SITE_URL);
const skip = !production && "NEXT_PUBLIC_SITE_URL is not set, so this is not a production build";

test("Download and Add to Chrome point to real pages in a production build", { skip }, () => {
  const source = readFileSync(path.join(root, "lib/site.ts"), "utf8");
  for (const key of ["downloadMac", "addToChrome"]) {
    const value = source.match(new RegExp(`${key}:\\s*"([^"]*)"`))?.[1];
    assert.ok(value, `LINKS.${key} not found in lib/site.ts`);
    assert.ok(!value.startsWith("#"), `LINKS.${key} is still the placeholder "${value}"`);
  }
});

/** The real captures and their budgets in kB (specs/landing-bento.md 6.1). Each picture also has a WebP twin. */
const KB = 1024;
const TARGETS = ["hero", "palette", "ticker", "fonts", "contact", "steps"];
const ASSETS = [
  ["images/real/hero-library.avif", 110],
  ["images/real/hero-library-1x.avif", 45],
  ...TARGETS.map((t) => [`images/real/thumb-${t}.avif`, 10]),
  ...TARGETS.map((t) => [`images/real/thumb-${t}-tiny.webp`, 1]),
  ...["hero", "ticker", "spark"].map((t) => [`images/real/receipt-${t}.avif`, 4]),
  ["images/real/receipt-fonts-aa.avif", 3],
  ["images/real/sticker-section.avif", 4],
  ["images/real/sticker-animation.avif", 4],
  ["images/real/folder-pocket.avif", 15],
  ...["animation", "colours", "fonts", "images", "links"].map((k) => [`images/real/kind-${k}.avif`, 80]),
  // The 720 x 450 stills phones get through srcset (Picture with hasHalf in kind-tabs.tsx).
  ...["animation", "colours", "fonts", "images", "links"].map((k) => [`images/real/kind-${k}-1x.avif`, 25]),
  ["media/kind-section.mp4", 1200],
  ["media/kind-section.webm", 900],
  ["media/kind-section-poster.webp", 90],
  ["images/fav/designcheer.webp", 2],
];

test("the real capture exists and every captured file is within its budget", { skip }, () => {
  const captured = JSON.parse(readFileSync(path.join(root, "lib/captured.json"), "utf8"));
  assert.ok(captured.capturedAt, "lib/captured.json is still the stub: run the capture (capture/README.md)");
  const problems = [];
  for (const [file, budget] of ASSETS) {
    const full = path.join(root, "public", file);
    if (!existsSync(full)) {
      problems.push(`${file} is missing`);
      continue;
    }
    if (statSync(full).size > budget * KB) problems.push(`${file} is ${Math.round(statSync(full).size / KB)} kB, over ${budget} kB`);
    if (file.endsWith(".avif") && !existsSync(full.replace(/\.avif$/, ".webp"))) problems.push(`${file} has no WebP twin`);
  }
  // Every path the capture wrote into captured.json exists.
  for (const m of JSON.stringify(captured).matchAll(/"(\/(?:images|media)\/[^"]+)"/g)) {
    const base = path.join(root, "public", m[1]);
    if (!existsSync(base) && !existsSync(`${base}.webp`)) problems.push(`${m[1]} from captured.json is missing`);
  }
  const og = path.join(root, "app/opengraph-image.png");
  if (statSync(og).size > 300 * KB) problems.push("app/opengraph-image.png is over 300 kB");
  assert.deepEqual(problems, []);
});

test("every slot the page needs is cleared", { skip }, () => {
  const content = readFileSync(path.join(root, "lib/content.ts"), "utf8");
  const cleared = ["owned", "permission", "anonymous", "nominative"];
  const blocked = [...content.matchAll(/^ {2}"([A-Za-z0-9.]+)": \{([\s\S]*?)^ {2}\},$/gm)]
    .filter(([, , body]) => /optional: false/.test(body) && !cleared.includes(body.match(/status: "([^"]+)"/)?.[1]))
    .map(([, id]) => id);
  assert.deepEqual(blocked, [], "slots that are not optional and not cleared");
});
