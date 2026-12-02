// Types for scripts/site-url.mjs, which next.config.ts imports (the project does not type check plain JavaScript).
type Env = Readonly<Record<string, string | undefined>>;

/** The site's address from an environment such as process.env, or null when none is known. */
export function resolveSiteUrl(env: Env): string | null;

/** The static host running this build (Vercel, Cloudflare Pages or Netlify), or null. Plain CI is not a host. */
export function hostBuild(env: Env): "Vercel" | "Cloudflare Pages" | "Netlify" | null;
