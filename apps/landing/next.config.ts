import path from "node:path";
import type { NextConfig } from "next";
import { resolveSiteUrl } from "./scripts/site-url.mjs";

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
  // The site's address (scripts/site-url.mjs): NEXT_PUBLIC_SITE_URL, else Vercel's own address on Vercel. lib/site.ts
  // reads it on the server and in the browser. Left out when no address is known, so lib/site.ts falls back.
  env: { NEXT_PUBLIC_SITE_URL: resolveSiteUrl(process.env) ?? undefined },
};

export default nextConfig;
