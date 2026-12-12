// Set at build time. True only in the test build (npm run build:test, into
// dist-test), which keeps hooks the tests need: an open shadow root, the
// popup's ?tab= parameter and the cv:extract message. Never in dist.
declare const __TEST_HOOKS__: boolean;

// Set at build time, in every script: which build it is from
// (scripts/build-id.mjs).
declare const __BUILD_ID__: string;
