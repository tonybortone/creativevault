// `npm start`: serves the static export in out/ on http://127.0.0.1:4311 with the headers from out/_headers,
// the way Cloudflare Pages and Netlify serve them, so the local preview runs under the real Content Security Policy.
// Plain Node, no dependencies. For local checks only; the host serves the site in production.
import { readFileSync, statSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";

const out = path.join(path.dirname(fileURLToPath(import.meta.url)), "..", "out");
const port = Number(process.env.PORT ?? 4311);

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".txt": "text/plain; charset=utf-8",
  ".xml": "application/xml",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".avif": "image/avif",
  ".webp": "image/webp",
  ".woff2": "font/woff2",
  ".vtt": "text/vtt",
};

/** The headers of the "/*" block in out/_headers (the only block the site uses). */
function headers() {
  const found = {};
  let inBlock = false;
  for (const line of readFileSync(path.join(out, "_headers"), "utf8").split("\n")) {
    if (!line.trim() || line.startsWith("#")) continue;
    if (!/^\s/.test(line)) {
      inBlock = line.trim() === "/*";
      continue;
    }
    const colon = line.indexOf(":");
    if (inBlock && colon > 0) found[line.slice(0, colon).trim()] = line.slice(colon + 1).trim();
  }
  return found;
}

const isFile = (file) => statSync(file, { throwIfNoEntry: false })?.isFile() ?? false;

/** The file for a request path, the way static hosts resolve it, or null. Never leaves out/. */
function resolve(pathname) {
  const file = path.join(out, path.normalize(pathname));
  if (file !== out && !file.startsWith(out + path.sep)) return null;
  for (const candidate of [file, path.join(file, "index.html"), `${file}.html`]) if (isFile(candidate)) return candidate;
  return null;
}

if (!isFile(path.join(out, "_headers"))) {
  console.error("No build in out/. Run npm run build first.");
  process.exit(1);
}

createServer((req, res) => {
  try {
    const pathname = decodeURIComponent(new URL(req.url ?? "/", "http://localhost").pathname);
    const file = resolve(pathname) ?? path.join(out, "404.html");
    const body = readFileSync(file);
    res.writeHead(file.endsWith("404.html") && !pathname.endsWith("404.html") ? 404 : 200, {
      ...headers(),
      "Content-Type": TYPES[path.extname(file)] ?? "application/octet-stream",
    });
    res.end(body);
  } catch {
    // A bad address or a build removed while serving: answer, never crash.
    if (!res.headersSent) res.writeHead(500);
    res.end();
  }
}).listen(port, "127.0.0.1", () => console.log(`Serving out/ with its _headers on http://127.0.0.1:${port}`));
