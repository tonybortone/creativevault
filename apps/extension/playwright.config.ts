// End to end tests: the built extension in Chrome for Testing, with the mock
// native host. Run `npm run build` first (npm run test:all does both).

import { defineConfig } from '@playwright/test';

export default defineConfig({
  testDir: './test/e2e',
  outputDir: './test-results',
  timeout: 60_000,
  expect: { timeout: 10_000 },
  fullyParallel: false,
  // Each test starts its own Chrome profile; two at a time keeps the Mac responsive.
  workers: process.env.CI ? 1 : 2,
  retries: process.env.CI ? 1 : 0,
  reporter: [['list']],
  use: {
    // Traces are large and the tests run their own browser; screenshots are enough.
    trace: 'off',
    screenshot: 'only-on-failure',
  },
});
