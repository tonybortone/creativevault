import nextCoreWebVitals from "eslint-config-next/core-web-vitals";
import nextTypescript from "eslint-config-next/typescript";

const config = [
  ...nextCoreWebVitals,
  ...nextTypescript,
  // node_modules may be a link to node_modules.nosync, which keeps iCloud Drive from syncing it.
  { ignores: [".next/**", "out/**", ".vercel/**", "node_modules/**", "*.nosync/**", "next-env.d.ts"] },
  // Static export: pictures are plain <img> inside <picture> with AVIF and WebP files, not next/image.
  { rules: { "@next/next/no-img-element": "off" } },
];

export default config;
