// The site icon a save shows in the app, like the avatar on a social post.
// The extension picks the best icon the page offers, renders it to a 128 px
// PNG and sends it as files.favicon; the app writes favicon.png and fills
// source.favicon.

/** Side of the favicon file, in pixels. */
export const FAVICON_SIZE = 128;

export interface IconLink {
  rel: string;
  href: string;
  sizes?: string | null;
  type?: string | null;
}

/** The largest side in a sizes attribute ("32x32 180x180"), 0 when none, Infinity for "any". */
export function largestSize(sizes: string | null | undefined): number {
  let best = 0;
  for (const token of (sizes ?? '').toLowerCase().split(/\s+/)) {
    if (token === 'any') return Number.POSITIVE_INFINITY;
    const m = token.match(/^(\d+)x(\d+)$/);
    if (m) best = Math.max(best, Number(m[1]), Number(m[2]));
  }
  return best;
}

const isSvg = (link: IconLink) => /svg/i.test(link.type ?? '') || /\.svg(?:[?#]|$)/i.test(link.href) || /^data:image\/svg/i.test(link.href);

/**
 * URLs to try, best first: apple-touch-icon (largest first), then icons with
 * sizes of 64 px or more (largest first), then SVG icons, then smaller sized
 * icons, then other icons, then /favicon.ico. A 16 px icon would be blurry in
 * the 128 px file, an SVG never is.
 * Relative links resolve against `base`; duplicates are dropped.
 */
export function faviconCandidates(links: IconLink[], base: string): string[] {
  const resolve = (href: string) => {
    try {
      return new URL(href, base).href;
    } catch {
      return null;
    }
  };
  const rels = (link: IconLink) => link.rel.toLowerCase().split(/\s+/);
  const touch = links.filter((l) => rels(l).some((r) => r === 'apple-touch-icon' || r === 'apple-touch-icon-precomposed'));
  const icons = links.filter((l) => rels(l).includes('icon') && !touch.includes(l));
  const bySize = (a: IconLink, b: IconLink) => largestSize(b.sizes) - largestSize(a.sizes);
  const sized = icons.filter((l) => !isSvg(l) && largestSize(l.sizes) > 0).sort(bySize);
  const large = sized.filter((l) => largestSize(l.sizes) >= 64);
  const small = sized.filter((l) => !large.includes(l));
  const svg = icons.filter(isSvg);
  const rest = icons.filter((l) => !sized.includes(l) && !svg.includes(l));
  const ordered = [...touch.sort(bySize), ...large, ...svg, ...small, ...rest].map((l) => resolve(l.href));
  let origin: string | null = null;
  try {
    const u = new URL(base);
    if (u.protocol === 'http:' || u.protocol === 'https:') origin = u.origin;
  } catch {
    // no origin: a file or an odd page
  }
  if (origin) ordered.push(`${origin}/favicon.ico`);
  return [...new Set(ordered.filter((u): u is string => Boolean(u) && /^(https?|data):/i.test(u!)))];
}

/** Where to draw an image of this size in the square file: whole, centred, scaled to fit. */
export function fitSquare(width: number, height: number, side: number = FAVICON_SIZE): { x: number; y: number; width: number; height: number } {
  const scale = side / Math.max(1, width, height);
  const w = Math.max(1, Math.round(width * scale));
  const h = Math.max(1, Math.round(height * scale));
  return { x: Math.round((side - w) / 2), y: Math.round((side - h) / 2), width: w, height: h };
}
