import { fileURLToPath } from 'node:url';
import { defineConfig } from 'vitest/config';

const here = (p: string) => fileURLToPath(new URL(p, import.meta.url));

export default defineConfig({
  define: { __TEST_HOOKS__: 'true', __BUILD_ID__: JSON.stringify('unit-test') },
  resolve: {
    alias: { '@creativevault/core': here('../../packages/core/src/index.ts') },
  },
  test: {
    // Core tests live next to the core package and use globals, so they do
    // not need their own node_modules.
    globals: true,
    dir: here('../..'),
    include: ['apps/extension/test/unit/**/*.test.ts', 'packages/core/test/**/*.test.ts'],
    environment: 'node',
  },
});
