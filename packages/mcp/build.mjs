// Bundles the server, the core and the MCP SDK into one file, so it runs with
// plain node and nothing else installed.
import { build } from 'esbuild';
import { readFileSync } from 'node:fs';

const { version } = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf8'));

await build({
  entryPoints: ['src/index.ts'],
  outfile: 'dist/creativevault-mcp.js',
  bundle: true,
  platform: 'node',
  format: 'esm',
  target: 'node22',
  tsconfig: 'tsconfig.json',
  define: { __VERSION__: JSON.stringify(version) },
  // Some dependencies are CommonJS and call require; give the ES module one.
  banner: { js: "#!/usr/bin/env node\nimport { createRequire } from 'node:module';\nconst require = createRequire(import.meta.url);" },
  legalComments: 'linked',
  logLevel: 'info',
});
