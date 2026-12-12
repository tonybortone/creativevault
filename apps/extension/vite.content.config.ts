// The content script: one classic script (IIFE), no imports at run time.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';
import { buildId } from './scripts/build-id.mjs';

const here = (p: string) => fileURLToPath(new URL(p, import.meta.url));
// The test build (CV_TEST_HOOKS=1) goes to its own folder, so a shipped dist never has test hooks.
const testHooks = process.env.CV_TEST_HOOKS === '1';

export default defineConfig({
  define: { __TEST_HOOKS__: JSON.stringify(testHooks), __BUILD_ID__: JSON.stringify(buildId()) },
  publicDir: false,
  resolve: {
    alias: { '@creativevault/core': here('../../packages/core/src/index.ts') },
  },
  build: {
    outDir: here(testHooks ? './dist-test' : './dist'),
    emptyOutDir: false,
    target: 'chrome120',
    minify: false,
    sourcemap: false,
    lib: {
      entry: here('./src/content/index.ts'),
      formats: ['iife'],
      name: 'CreativeVaultContent',
      fileName: () => 'content.js',
    },
  },
});
