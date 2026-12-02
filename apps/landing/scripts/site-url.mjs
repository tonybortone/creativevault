// The address of the site, for the canonical link, the sitemap and the Open Graph URLs. next.config.ts passes it to
// the page as NEXT_PUBLIC_SITE_URL, and test/launch.test.mjs reads it to know a production build.
//
//   1. NEXT_PUBLIC_SITE_URL, when set: the domain, once one is bought.
//   2. On Vercel: the project's production address (VERCEL_PROJECT_PRODUCTION_URL) for a production deployment,
//      the deployment's own address (VERCEL_URL) for a preview. Vercel gives both without a scheme.
//   3. Otherwise null: a local build, or a host that gives no address.
//
// Plain Node with no dependencies, so the launch guard can import it before anything is built.

/** A host name or address as an origin with a scheme and no trailing slash. */
function origin(value, scheme = "https://") {
  const text = value.trim().replace(/\/+$/, "");
  return /^https?:\/\//.test(text) ? text : `${scheme}${text}`;
}

/** The site's address from an environment such as process.env, or null when none is known. */
export function resolveSiteUrl(env) {
  const explicit = env.NEXT_PUBLIC_SITE_URL?.trim();
  if (explicit) return origin(explicit);
  if (env.VERCEL) {
    const host = env.VERCEL_ENV === "production" ? env.VERCEL_PROJECT_PRODUCTION_URL : env.VERCEL_URL;
    if (host?.trim()) return origin(host);
  }
  return null;
}

/** The static host running this build (Vercel, Cloudflare Pages or Netlify), or null. Plain CI is not a host. */
export function hostBuild(env) {
  if (env.VERCEL) return "Vercel";
  if (env.CF_PAGES) return "Cloudflare Pages";
  if (env.NETLIFY) return "Netlify";
  return null;
}
