// The content script: one classic script (IIFE), no imports at run time.
import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vite';

const here = (p: string) => fileURLToPath(new URL(p, import.meta.url));

export default defineConfig({
  publicDir: false,
  resolve: {
    alias: { '@creativevault/core': here('../../packages/core/src/index.ts') },
  },
  build: {
    outDir: here('./dist'),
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
