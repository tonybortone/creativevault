// Builds the popup page and the background service worker as ES modules.
// The content script is built separately (vite.content.config.ts) because
// Chrome injects it as a classic script, so it must be one self contained file.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';
import { buildId } from './scripts/build-id.mjs';

const here = (p: string) => fileURLToPath(new URL(p, import.meta.url));
// The test build (CV_TEST_HOOKS=1) goes to its own folder, so a shipped dist never has test hooks.
const testHooks = process.env.CV_TEST_HOOKS === '1';

export default defineConfig({
  define: { __TEST_HOOKS__: JSON.stringify(testHooks), __BUILD_ID__: JSON.stringify(buildId()) },
  root: here('./src'),
  publicDir: here('./public'),
  base: './',
  resolve: {
    alias: { '@creativevault/core': here('../../packages/core/src/index.ts') },
  },
  build: {
    outDir: here(testHooks ? './dist-test' : './dist'),
    emptyOutDir: true,
    target: 'chrome120',
    minify: false,
    sourcemap: false,
    modulePreload: false,
    rollupOptions: {
      input: {
        popup: here('./src/popup/index.html'),
        // Motion's recorder: MediaRecorder needs a document, which a service worker is not.
        offscreen: here('./src/offscreen/index.html'),
        background: here('./src/background/index.ts'),
      },
      output: {
        entryFileNames: '[name].js',
        chunkFileNames: 'chunks/[name].js',
        assetFileNames: 'assets/[name][extname]',
      },
    },
  },
});
