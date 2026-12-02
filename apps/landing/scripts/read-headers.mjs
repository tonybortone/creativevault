// Reads the headers of the "/*" block in out/_headers, the only block the site uses, as { name: value }.
// Shared by the local preview (preview.mjs) and the Vercel output (vercel-output.mjs), so both serve the same
// headers the build wrote, with the Content Security Policy hashes that scripts/csp-hashes.mjs filled in.
import { readFileSync } from "node:fs";

export function readHeaders(file) {
  const found = {};
  let inBlock = false;
  for (const line of readFileSync(file, "utf8").split("\n")) {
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
