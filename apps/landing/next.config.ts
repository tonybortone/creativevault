import path from "node:path";
import type { NextConfig } from "next";

// The repository root, so the build can read the shared design tokens in packages/tokens.
const repoRoot = path.join(__dirname, "..", "..");

const nextConfig: NextConfig = {
  // Static export: `next build` writes plain HTML, CSS, JS and assets to ./out.
  output: "export",
  reactStrictMode: true,
  // Pictures are served as AVIF with a WebP fallback through <picture>, so the Next image optimiser is not needed.
  images: { unoptimized: true },
  turbopack: { root: repoRoot },
  outputFileTracingRoot: repoRoot,
};

export default nextConfig;
