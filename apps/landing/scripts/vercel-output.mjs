// `npm run build:vercel` runs this after `npm run build`. It turns the static export in out/ into Vercel's Build
// Output API (version 3) in .vercel/output, which Vercel deploys as is:
//   static/       every file of out/ except _headers
//   config.json   the headers of out/_headers on every response (so the Content Security Policy keeps the hashes
//                 of this build's inline scripts), a year of caching for the hashed files in /_next/static, pages
//                 served without .html (/privacy for privacy.html), and 404.html for any other path.
// A plain vercel.json cannot carry the policy, because its script hashes change with every build.
//
//   node scripts/vercel-output.mjs [--out <export folder>] [--dest <output folder>]   (defaults: out, .vercel/output)
import { cpSync, existsSync, mkdirSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { readHeaders } from "./read-headers.mjs";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const arg = (name, fallback) => {
  const i = process.argv.indexOf(name);
  return i > 0 && process.argv[i + 1] ? path.resolve(process.argv[i + 1]) : fallback;
};
const out = arg("--out", path.join(root, "out"));
const dest = arg("--dest", path.join(root, ".vercel", "output"));

const headersFile = path.join(out, "_headers");
if (!existsSync(headersFile)) {
  console.error(`No ${headersFile}. Run npm run build first.`);
  process.exit(1);
}
const headers = readHeaders(headersFile);
const policy = headers["Content-Security-Policy"] ?? "";
// csp-hashes.mjs fills these in after next build; without them the policy would block the page's own scripts.
if (!/script-src 'self'( 'sha256-[A-Za-z0-9+/=]+')+/.test(policy)) {
  console.error("out/_headers has no script hashes in its Content Security Policy. Run npm run build, which adds them.");
  process.exit(1);
}

/** Every .html file under dir, as paths relative to it with forward slashes. */
function htmlFiles(dir, base = dir) {
  return readdirSync(dir).flatMap((name) => {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) return htmlFiles(full, base);
    return name.endsWith(".html") ? [path.relative(base, full).split(path.sep).join("/")] : [];
  });
}

rmSync(dest, { recursive: true, force: true });
const staticDir = path.join(dest, "static");
mkdirSync(staticDir, { recursive: true });
cpSync(out, staticDir, { recursive: true, filter: (source) => source !== headersFile });

// index.html is served at / already; 404.html and Next's own _not-found page are only reached through the last route.
const KEEP = new Set(["index.html", "404.html", "_not-found.html"]);
const overrides = Object.fromEntries(
  htmlFiles(staticDir)
    .filter((file) => !KEEP.has(file))
    .map((file) => [file, { path: file.replace(/\.html$/, "") }]),
);

const config = {
  version: 3,
  routes: [
    { src: "^/_next/static/(.*)$", headers: { "Cache-Control": "public, max-age=31536000, immutable" }, continue: true },
    { src: "^/(.*)$", headers, continue: true },
    { handle: "filesystem" },
    { src: "^/(.*)$", status: 404, dest: "/404.html" },
  ],
  overrides,
};
writeFileSync(path.join(dest, "config.json"), `${JSON.stringify(config, null, 2)}\n`);
const shown = path.relative(root, dest).startsWith("..") ? dest : path.relative(root, dest);
console.log(`Wrote ${shown}: ${Object.keys(overrides).length} clean page paths, ${Object.keys(headers).length} headers`);
