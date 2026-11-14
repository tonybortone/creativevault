// Launch guard. `npm run build` runs this first (prebuild), so a production build fails while the
// store links are still placeholders. A build counts as production when NEXT_PUBLIC_SITE_URL is set.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const production = Boolean(process.env.NEXT_PUBLIC_SITE_URL);

test(
  "Download and Add to Chrome point to real pages in a production build",
  { skip: !production && "NEXT_PUBLIC_SITE_URL is not set, so this is not a production build" },
  () => {
    const source = readFileSync(path.join(root, "lib/site.ts"), "utf8");
    for (const key of ["downloadMac", "addToChrome"]) {
      const value = source.match(new RegExp(`${key}:\\s*"([^"]*)"`))?.[1];
      assert.ok(value, `LINKS.${key} not found in lib/site.ts`);
      assert.ok(!value.startsWith("#"), `LINKS.${key} is still the placeholder "${value}"`);
    }
  },
);
