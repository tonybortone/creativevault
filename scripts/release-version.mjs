// The release version: the Mac app, the Chrome extension manifest and apps/extension/package.json
// must all carry the same one, and a release tag must be v<version>.
//
//   node scripts/release-version.mjs           prints the version, fails when the parts differ
//   node scripts/release-version.mjs v0.1.0    also fails unless the tag is v<version>
//
// The release workflow runs it before it builds anything, and `npm run check -- root` runs the
// same comparison, so the versions never drift apart between releases.
// Uses only Node built ins.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const defaultRoot = join(dirname(fileURLToPath(import.meta.url)), '..');

/** The version each part declares. The app's lives in the Info.plist that package-app.sh writes. */
export function releaseVersions(root = defaultRoot) {
  const packageApp = readFileSync(join(root, 'apps/mac/scripts/package-app.sh'), 'utf8');
  const plistValue = (key) => packageApp.match(new RegExp(`<key>${key}</key><string>([^<]*)</string>`))?.[1] ?? null;
  const json = (file) => JSON.parse(readFileSync(join(root, file), 'utf8'));
  return {
    app: plistValue('CFBundleShortVersionString'),
    appBuild: plistValue('CFBundleVersion'),
    extension: json('apps/extension/public/manifest.json').version ?? null,
    extensionPackage: json('apps/extension/package.json').version ?? null,
  };
}

/** Problems with the versions, and with the tag when one is given. Empty when all is well. */
export function versionProblems(versions, tag = '') {
  const problems = [];
  const { app, appBuild, extension, extensionPackage } = versions;
  if (!app || !/^\d+\.\d+\.\d+$/.test(app)) problems.push(`the app version in apps/mac/scripts/package-app.sh is "${app ?? 'missing'}", not X.Y.Z`);
  if (!appBuild || !/^\d+$/.test(appBuild)) problems.push(`CFBundleVersion in apps/mac/scripts/package-app.sh is "${appBuild ?? 'missing'}", not a whole number`);
  if (extension !== app) problems.push(`apps/extension/public/manifest.json has ${extension}, the app has ${app}`);
  if (extensionPackage !== app) problems.push(`apps/extension/package.json has ${extensionPackage}, the app has ${app}`);
  if (tag && !/^v\d+\.\d+\.\d+$/.test(tag)) problems.push(`the tag ${tag} is not vX.Y.Z`);
  else if (tag && tag !== `v${app}`) problems.push(`the tag ${tag} does not match the version ${app}`);
  return problems;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const tag = process.argv[2] ?? '';
  const versions = releaseVersions();
  const problems = versionProblems(versions, tag);
  if (problems.length) {
    for (const p of problems) console.error(`error: ${p}`);
    console.error('Bump the app (CFBundleShortVersionString and CFBundleVersion), the manifest and the package together.');
    process.exit(1);
  }
  console.log(versions.app);
}
