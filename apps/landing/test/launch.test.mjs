// Launch guard. `npm run build` runs this first (prebuild), so a production build fails while the store links are
// placeholders, while the real capture is missing or over budget, and when a host builds without the site's address.
// A build counts as production when the site's address resolves (scripts/site-url.mjs: NEXT_PUBLIC_SITE_URL, or
// Vercel's own address on Vercel) or when a static host runs it (VERCEL, CF_PAGES or NETLIFY set). Plain CI, as on
// GitHub, is neither, so its builds stay green until the capture exists.
import assert from "node:assert/strict";
import { existsSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { hostBuild, resolveSiteUrl } from "../scripts/site-url.mjs";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const siteUrl = resolveSiteUrl(process.env);
const host = hostBuild(process.env);
const production = Boolean(siteUrl || host);
const skip = !production && "no site address and no static host (NEXT_PUBLIC_SITE_URL, VERCEL, CF_PAGES or NETLIFY), so this is not a production build";

test("resolveSiteUrl: NEXT_PUBLIC_SITE_URL first, then Vercel's own address on Vercel, else null", () => {
  assert.equal(resolveSiteUrl({}), null);
  assert.equal(resolveSiteUrl({ NEXT_PUBLIC_SITE_URL: "https://example.com/" }), "https://example.com", "no trailing slash");
  assert.equal(resolveSiteUrl({ NEXT_PUBLIC_SITE_URL: "example.com" }), "https://example.com", "https when no scheme is given");
  assert.equal(resolveSiteUrl({ NEXT_PUBLIC_SITE_URL: " " }), null, "a blank value counts as unset");
  const vercel = { VERCEL: "1", VERCEL_URL: "cv-git-branch-team.vercel.app", VERCEL_PROJECT_PRODUCTION_URL: "cv.vercel.app" };
  assert.equal(resolveSiteUrl({ ...vercel, VERCEL_ENV: "production" }), "https://cv.vercel.app", "production: the project's address");
  assert.equal(resolveSiteUrl({ ...vercel, VERCEL_ENV: "preview" }), "https://cv-git-branch-team.vercel.app", "preview: the deployment's own address");
  assert.equal(resolveSiteUrl({ ...vercel, VERCEL_ENV: "production", NEXT_PUBLIC_SITE_URL: "https://example.com" }), "https://example.com", "the domain wins");
  assert.equal(resolveSiteUrl({ VERCEL: "1", VERCEL_ENV: "production", VERCEL_URL: "cv-abc.vercel.app" }), null, "production needs the project's address");
  assert.equal(resolveSiteUrl({ VERCEL_URL: "cv.vercel.app" }), null, "Vercel's addresses count only on Vercel");
  assert.equal(resolveSiteUrl({ CI: "true", GITHUB_ACTIONS: "true", CF_PAGES: "1", NETLIFY: "true" }), null);
});

test("hostBuild: Vercel, Cloudflare Pages and Netlify are hosts; plain CI is not", () => {
  assert.equal(hostBuild({ VERCEL: "1" }), "Vercel");
  assert.equal(hostBuild({ CF_PAGES: "1" }), "Cloudflare Pages");
  assert.equal(hostBuild({ NETLIFY: "true" }), "Netlify");
  assert.equal(hostBuild({ CI: "true", GITHUB_ACTIONS: "true" }), null);
  assert.equal(hostBuild({}), null);
});

test("next.config.ts hands the resolved address to the page as NEXT_PUBLIC_SITE_URL", () => {
  const config = readFileSync(path.join(root, "next.config.ts"), "utf8");
  assert.match(config, /import \{ resolveSiteUrl \} from "\.\/scripts\/site-url\.mjs";/);
  assert.match(config, /NEXT_PUBLIC_SITE_URL: resolveSiteUrl\(process\.env\)/);
  assert.match(readFileSync(path.join(root, "lib/site.ts"), "utf8"), /process\.env\.NEXT_PUBLIC_SITE_URL/, "lib/site.ts reads it");
});

test("a production build knows the site's address, as an origin", { skip }, () => {
  assert.ok(
    siteUrl,
    `This is a ${host} build, but the site's address is unknown. Set NEXT_PUBLIC_SITE_URL in the host's environment variables to the site's origin, such as https://example.com (scripts/site-url.mjs).`,
  );
  assert.equal(new URL(siteUrl).origin, siteUrl, `NEXT_PUBLIC_SITE_URL is ${siteUrl}: give the origin only, with no path`);
});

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
const TARGETS = ["hero", "palette", "photo", "fonts", "contact", "steps"];
const ASSETS = [
  ["images/real/hero-library.avif", 110],
  ["images/real/hero-library-1x.avif", 45],
  ...TARGETS.map((t) => [`images/real/thumb-${t}.avif`, 10]),
  ...TARGETS.map((t) => [`images/real/thumb-${t}-tiny.webp`, 1]),
  ...["hero", "start", "spark"].map((t) => [`images/real/receipt-${t}.avif`, 4]),
  ["images/real/receipt-fonts-aa.avif", 3],
  ["images/real/sticker-section.avif", 4],
  ["images/real/sticker-animation.avif", 4],
  ["images/real/sticker-font.avif", 4],
  ["images/real/sticker-image.avif", 4],
  ["images/real/sticker-link.avif", 4],
  ["images/real/folder-pocket.avif", 15],
  ...["colours", "fonts", "images", "links"].map((k) => [`images/real/kind-${k}.avif`, 80]),
  // The 720 x 450 stills phones get through srcset (Picture with hasHalf in kind-tabs.tsx).
  ...["colours", "fonts", "images", "links"].map((k) => [`images/real/kind-${k}-1x.avif`, 25]),
  ["media/kind-section.mp4", 1200],
  ["media/kind-section.webm", 900],
  ["media/kind-section-poster.webp", 90],
  // The Animations loop: a band that moves in every frame compresses less than the Sections loop.
  ["media/kind-animation.mp4", 1200],
  ["media/kind-animation.webm", 1100],
  ["media/kind-animation-poster.webp", 90],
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
