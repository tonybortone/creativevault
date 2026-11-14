// Runs after `next build` (see package.json). Next writes a few inline scripts into the exported pages; this adds
// their sha256 hashes to script-src in out/_headers, so the Content Security Policy allows exactly those scripts
// and nothing else inline. Running it again replaces the hashes, so it is safe to repeat.
import { createHash } from "node:crypto";
import { readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const out = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "out");
const headersFile = path.join(out, "_headers");

function htmlFiles(dir) {
  return readdirSync(dir).flatMap((name) => {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) return htmlFiles(full);
    return name.endsWith(".html") ? [full] : [];
  });
}

const hashes = new Set();
for (const file of htmlFiles(out)) {
  for (const [, attrs, body] of readFileSync(file, "utf8").matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)) {
    if (/\bsrc=/i.test(attrs)) continue;
    // Data blocks such as JSON-LD never run, so the policy does not need them.
    const type = attrs.match(/\btype="([^"]*)"/i)?.[1];
    if (type && !/^(?:module|text\/javascript|application\/javascript)$/i.test(type)) continue;
    hashes.add(`'sha256-${createHash("sha256").update(body, "utf8").digest("base64")}'`);
  }
}

const headers = readFileSync(headersFile, "utf8");
const scriptSrc = /script-src 'self'[^;\n]*/;
if (!scriptSrc.test(headers)) throw new Error("out/_headers has no \"script-src 'self'\" to fill in");
const filled = headers.replace(scriptSrc, ["script-src 'self'", ...[...hashes].sort()].join(" "));

// Cloudflare Pages reads header values up to 2000 characters.
const csp = filled.split("\n").find((line) => line.includes("Content-Security-Policy:")) ?? "";
if (csp.length > 2000) throw new Error(`The CSP line is ${csp.length} characters, over the 2000 Cloudflare Pages reads`);

writeFileSync(headersFile, filled);
console.log(`CSP: ${hashes.size} inline script hashes written to out/_headers`);
