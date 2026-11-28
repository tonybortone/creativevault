// Link, post and video saves show the page's own picture, the one the site
// chose for sharing: a YouTube thumbnail, the post image, og:image. Never a
// placeholder; a screenshot of the page only when no picture loads.

export type LinkKind = 'video' | 'post' | 'link';

export interface MetaTag {
  /** property or name, lower case: og:image, twitter:image, og:type */
  key: string;
  content: string;
}

const host = (url: URL) => url.hostname.replace(/^(www|m|mobile)\./, '');

/** The YouTube video id in a watch, short, embed or shorts URL. */
export function youTubeId(href: string): string | null {
  let url: URL;
  try {
    url = new URL(href);
  } catch {
    return null;
  }
  const h = host(url);
  let id: string | null = null;
  if (h === 'youtu.be') id = url.pathname.slice(1).split('/')[0] ?? null;
  else if (h === 'youtube.com' || h === 'music.youtube.com') {
    if (url.pathname === '/watch') id = url.searchParams.get('v');
    else id = url.pathname.match(/^\/(?:shorts|embed|live)\/([^/?#]+)/)?.[1] ?? null;
  }
  return id && /^[\w-]{6,20}$/.test(id) ? id : null;
}

/** Video, post or plain link, from the address and og:type. */
export function linkKind(href: string, metas: MetaTag[] = []): LinkKind {
  let url: URL;
  try {
    url = new URL(href);
  } catch {
    return 'link';
  }
  const h = host(url);
  const p = url.pathname;
  if (youTubeId(href) || (h === 'vimeo.com' && /^\/\d+/.test(p)) || (h === 'tiktok.com' && /\/video\//.test(p))) return 'video';
  if (
    (h === 'instagram.com' && /^\/(p|reel|tv)\//.test(p)) ||
    ((h === 'x.com' || h === 'twitter.com') && /\/status\/\d+/.test(p)) ||
    (h === 'threads.net' && /\/post\//.test(p)) ||
    (h.endsWith('pinterest.com') && /^\/pin\//.test(p)) ||
    (h === 'dribbble.com' && /^\/shots\/\d+/.test(p)) ||
    (h === 'behance.net' && /^\/gallery\//.test(p)) ||
    (h === 'linkedin.com' && /^\/(posts|feed\/update)\//.test(p))
  ) {
    return 'post';
  }
  const ogType = metas.find((m) => m.key === 'og:type')?.content.toLowerCase() ?? '';
  if (ogType.startsWith('video')) return 'video';
  return 'link';
}

/**
 * Pictures to try, best first. YouTube: maxresdefault, then hqdefault.
 * Then og:image (largest first when the page gives sizes), then
 * twitter:image, then `covers`: the cover of a post's video, read from the
 * page (postCover), for a post whose page names no picture (x.com). Relative
 * URLs resolve against the page; only http and https addresses are kept.
 */
export function pictureCandidates(href: string, metas: MetaTag[], covers: string[] = []): string[] {
  const out: string[] = [];
  const id = youTubeId(href);
  if (id) out.push(`https://i.ytimg.com/vi/${id}/maxresdefault.jpg`, `https://i.ytimg.com/vi/${id}/hqdefault.jpg`);

  // og:image may repeat, each followed by its own width and height.
  const og: { url: string; area: number }[] = [];
  for (const m of metas) {
    if (m.key === 'og:image' || m.key === 'og:image:url' || m.key === 'og:image:secure_url') {
      if (m.key !== 'og:image' && og.length && og[og.length - 1]!.url === m.content) continue;
      og.push({ url: m.content, area: 0 });
    } else if ((m.key === 'og:image:width' || m.key === 'og:image:height') && og.length) {
      const last = og[og.length - 1]!;
      const n = Number(m.content);
      if (Number.isFinite(n) && n > 0) last.area = last.area ? last.area * n : n;
    }
  }
  // Largest known first; pictures without sizes keep their order after them.
  const known = og.filter((o) => o.area > 0).sort((a, b) => b.area - a.area);
  const unknown = og.filter((o) => o.area === 0);
  out.push(...known.map((o) => o.url), ...unknown.map((o) => o.url));
  for (const key of ['twitter:image', 'twitter:image:src']) out.push(...metas.filter((m) => m.key === key).map((m) => m.content));
  out.push(...covers);

  const resolved = out
    .map((u) => {
      try {
        return new URL(u.trim(), href).href;
      } catch {
        return null;
      }
    })
    .filter((u): u is string => Boolean(u) && /^https?:/i.test(u!));
  return [...new Set(resolved)];
}
