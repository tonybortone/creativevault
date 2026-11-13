// Builds the popup page and the background service worker as ES modules.
// The content script is built separately (vite.content.config.ts) because
// Chrome injects it as a classic script, so it must be one self contained file.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';

const here = (p: string) => fileURLToPath(new URL(p, import.meta.url));

export default defineConfig({
  root: here('./src'),
  publicDir: here('./public'),
  base: './',
  resolve: {
    alias: { '@creativevault/core': here('../../packages/core/src/index.ts') },
  },
  build: {
    outDir: here('./dist'),
    emptyOutDir: true,
    target: 'chrome120',
    minify: false,
    sourcemap: false,
    modulePreload: false,
    rollupOptions: {
      input: {
        popup: here('./src/popup/index.html'),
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
