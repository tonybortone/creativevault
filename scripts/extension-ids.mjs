// The Chrome extension ids the Mac app lets in, as each part of the repository writes them. They must agree:
// the unpacked id comes from the key in the extension's manifest, and the Chrome Web Store id is set in core
// and in the app together once the item exists (docs/chrome-web-store.md).
//
//   node scripts/extension-ids.mjs           prints the ids, or the problems and exits 1
//   node scripts/extension-ids.mjs --store   prints only the Chrome Web Store id, or nothing while there is none
//                                            (the release workflow passes it to the Store job)
//
// npm run check -- root runs the same comparison.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ID = '[a-p]{32}';

/** Chrome's id for a manifest key: the SHA 256 of the decoded key, first 32 hex digits, each 0 to f written a to p. */
export function idFromKey(key) {
  const hex = createHash('sha256').update(Buffer.from(key, 'base64')).digest('hex').slice(0, 32);
  return [...hex].map((c) => String.fromCharCode(97 + parseInt(c, 16))).join('');
}

/** The first group of the first match of each pattern in a file, or undefined when nothing matches. */
function read(root, file, pattern) {
  const match = readFileSync(join(root, file), 'utf8').match(pattern);
  return match ? match[1] : undefined;
}

/**
 * Each place that names an id, with what it says. A store id of null means the place says there is none yet;
 * undefined means the line was not found.
 */
export function extensionIds(root) {
  const key = JSON.parse(readFileSync(join(root, 'apps/extension/public/manifest.json'), 'utf8')).key;
  const optional = (value) => (value === 'null' || value === 'nil' ? null : value);
  return {
    unpacked: {
      'apps/extension/public/manifest.json (key)': key ? idFromKey(key) : undefined,
      'packages/core/src/messages.ts': read(root, 'packages/core/src/messages.ts', new RegExp(`export const EXTENSION_ID = '(${ID})';`)),
      'apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift': read(
        root,
        'apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift',
        new RegExp(`public static let unpackedExtensionID = "(${ID})"`),
      ),
      'apps/mac/scripts/check-distribution.sh': read(root, 'apps/mac/scripts/check-distribution.sh', new RegExp(`^EXTENSION_ID="(${ID})"$`, 'm')),
      'apps/extension/test/mock-host/install.mjs': read(root, 'apps/extension/test/mock-host/install.mjs', new RegExp(`export const EXTENSION_ID = '(${ID})';`)),
    },
    store: {
      'packages/core/src/messages.ts': optional(
        read(root, 'packages/core/src/messages.ts', new RegExp(`export const STORE_EXTENSION_ID: string \\| null = (null|'${ID}');`))?.replaceAll("'", ''),
      ),
      'apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift': optional(
        read(
          root,
          'apps/mac/Sources/CreativeVaultCore/NativeMessaging/HostManifest.swift',
          new RegExp(`public static let storeExtensionID: String\\? = (nil|"${ID}")`),
        )?.replaceAll('"', ''),
      ),
    },
  };
}

/** What is wrong, as sentences; empty when every place agrees. */
export function extensionIdProblems(ids) {
  const problems = [];
  for (const [group, places] of Object.entries(ids)) {
    for (const [place, value] of Object.entries(places)) {
      if (value === undefined) problems.push(`${place}: no ${group} extension id found where it is expected`);
    }
    const values = new Set(Object.values(places).filter((v) => v !== undefined));
    if (values.size > 1) {
      problems.push(`the ${group} extension id differs: ${Object.entries(places).map(([place, value]) => `${place} says ${value}`).join(', ')}`);
    }
  }
  const unpacked = Object.values(ids.unpacked)[0];
  if (unpacked && Object.values(ids.store).includes(unpacked)) problems.push('the Chrome Web Store id is the unpacked id: the Store copy is built without the key, so its id must differ');
  return problems;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const root = join(dirname(fileURLToPath(import.meta.url)), '..');
  const ids = extensionIds(root);
  const problems = extensionIdProblems(ids);
  if (problems.length) {
    for (const problem of problems) console.error(problem);
    process.exit(1);
  }
  const store = Object.values(ids.store)[0];
  if (process.argv.includes('--store')) {
    if (store) console.log(store);
  } else {
    console.log(`unpacked ${Object.values(ids.unpacked)[0]}, Chrome Web Store ${store ?? 'none yet'}`);
  }
}
