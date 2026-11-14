import nextCoreWebVitals from "eslint-config-next/core-web-vitals";
import nextTypescript from "eslint-config-next/typescript";

const config = [
  ...nextCoreWebVitals,
  ...nextTypescript,
  { ignores: [".next/**", "out/**", "node_modules/**", "next-env.d.ts"] },
  // Static export: pictures are plain <img> inside <picture> with AVIF and WebP files, not next/image.
  { rules: { "@next/next/no-img-element": "off" } },
];

export default config;
