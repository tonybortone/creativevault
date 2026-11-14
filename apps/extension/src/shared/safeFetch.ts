// Fetches of addresses a page chose (images, icons, share pictures,
// stylesheets) are guarded: web addresses only, never another device on the
// user's network unless it is the page itself, no cookies, no referrer,
// redirects only within the page's own origin, a time limit, and a size cap
// checked while the body streams in. Images are refused above a pixel limit
// before they are decoded.

/** Byte caps, checked while reading. */
export const LIMITS = { image: 8 * 1024 * 1024, icon: 512 * 1024, css: 2 * 1024 * 1024 } as const;
/** Largest image we decode: 40 megapixels. */
export const MAX_PIXELS = 40_000_000;
export const FETCH_TIMEOUT_MS = 8000;

const PRIVATE_V4 = [/^127\./, /^10\./, /^192\.168\./, /^172\.(1[6-9]|2\d|3[01])\./, /^169\.254\./, /^0\./, /^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\./];

/** localhost, .local, .internal, and loopback, private or link local addresses. */
export function isPrivateHost(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/^\[|\]$/g, '');
  if (host === 'localhost' || host.endsWith('.localhost') || host.endsWith('.local') || host.endsWith('.internal') || host.endsWith('.lan')) return true;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(host)) return PRIVATE_V4.some((re) => re.test(host));
  if (host.includes(':')) return host === '::1' || host === '::' || /^f[cd]/.test(host) || /^fe[89ab]/.test(host) || host.startsWith('::ffff:');
  return false;
}

/**
 * The address to fetch, or null when it must not be fetched. Web addresses
 * only (and inline data images when allowed); a private network address only
 * when it is the page's own origin, as on a local development server.
 */
export function fetchTarget(href: string, pageUrl?: string, allowData = false): URL | null {
  let url: URL;
  try {
    url = new URL(href);
  } catch {
    return null;
  }
  // Inline images and fonts need no network; nothing else inline is fetched.
  if (url.protocol === 'data:') return allowData && /^data:(image|font)\//i.test(href) ? url : null;
  if (url.protocol !== 'https:' && url.protocol !== 'http:') return null;
  if (url.username || url.password) return null;
  let pageOrigin: string | null = null;
  try {
    pageOrigin = pageUrl ? new URL(pageUrl).origin : null;
  } catch {
    pageOrigin = null;
  }
  if (isPrivateHost(url.hostname) && url.origin !== pageOrigin) return null;
  return url;
}

/** The body, or null when it is larger than `max` bytes. Stops reading as soon as it is. */
export async function readCapped(response: Response, max: number): Promise<Uint8Array<ArrayBuffer> | null> {
  const declared = Number(response.headers.get('content-length'));
  if (Number.isFinite(declared) && declared > max) return null;
  if (!response.body) {
    const buffer = new Uint8Array(await response.arrayBuffer());
    return buffer.length > max ? null : buffer;
  }
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > max) {
      await reader.cancel().catch(() => undefined);
      return null;
    }
    chunks.push(value);
  }
  const out = new Uint8Array(new ArrayBuffer(total));
  let at = 0;
  for (const c of chunks) {
    out.set(c, at);
    at += c.length;
  }
  return out;
}

/** Width and height from an image's header (PNG, GIF, JPEG, WebP), without decoding it. */
export function imageSize(b: Uint8Array): { width: number; height: number } | null {
  const u16be = (i: number) => (b[i]! << 8) | b[i + 1]!;
  const u16le = (i: number) => b[i]! | (b[i + 1]! << 8);
  const u24le = (i: number) => b[i]! | (b[i + 1]! << 8) | (b[i + 2]! << 16);
  const u32be = (i: number) => ((b[i]! << 24) >>> 0) + (b[i + 1]! << 16) + (b[i + 2]! << 8) + b[i + 3]!;
  const ascii = (i: number, n: number) => String.fromCharCode(...b.subarray(i, i + n));
  if (b.length >= 24 && b[0] === 0x89 && ascii(1, 3) === 'PNG') return { width: u32be(16), height: u32be(20) };
  if (b.length >= 10 && ascii(0, 3) === 'GIF') return { width: u16le(6), height: u16le(8) };
  if (b.length >= 30 && ascii(0, 4) === 'RIFF' && ascii(8, 4) === 'WEBP') {
    const chunk = ascii(12, 4);
    if (chunk === 'VP8X') return { width: 1 + u24le(24), height: 1 + u24le(27) };
    if (chunk === 'VP8L') {
      const bits = b[21]! | (b[22]! << 8) | (b[23]! << 16) | (b[24]! << 24);
      return { width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1 };
    }
    if (chunk === 'VP8 ') return { width: u16le(26) & 0x3fff, height: u16le(28) & 0x3fff };
  }
  if (b.length >= 4 && b[0] === 0xff && b[1] === 0xd8) {
    let i = 2;
    while (i + 9 < b.length) {
      if (b[i] !== 0xff) return null;
      const marker = b[i + 1]!;
      const length = u16be(i + 2);
      // Start of frame markers carry the size; DHT, JPG and DAC do not.
      if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) {
        return { width: u16be(i + 7), height: u16be(i + 5) };
      }
      i += 2 + length;
    }
  }
  return null;
}

/** The image type from the first bytes, for servers that send none or a wrong one. */
export function sniffImageType(b: Uint8Array): string | null {
  const ascii = (i: number, n: number) => String.fromCharCode(...b.subarray(i, i + n));
  if (b[0] === 0x89 && ascii(1, 3) === 'PNG') return 'image/png';
  if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
  if (ascii(0, 3) === 'GIF') return 'image/gif';
  if (ascii(0, 4) === 'RIFF' && ascii(8, 4) === 'WEBP') return 'image/webp';
  // An ftyp box listing avif or avis among its brands.
  if (ascii(4, 4) === 'ftyp' && /avif|avis/.test(ascii(8, Math.min(56, b.length - 8)))) return 'image/avif';
  if (b[0] === 0 && b[1] === 0 && b[2] === 1 && b[3] === 0) return 'image/x-icon';
  // SVG: starts as the app requires (<?xml, a comment, a doctype or <svg)
  // and really is SVG, not an HTML page with a doctype.
  const text = new TextDecoder().decode(b.subarray(0, 1024));
  if (/^\s*(<\?xml|<!--|<!doctype|<svg)/i.test(text) && /<svg[\s>/]/i.test(text) && !/<html[\s>]/i.test(text)) return 'image/svg+xml';
  return null;
}

/** Image types files.image may carry (docs/messaging.md). */
export const ORIGINAL_IMAGE_TYPES = new Set(['image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/avif', 'image/svg+xml', 'image/x-icon', 'image/vnd.microsoft.icon']);

/** True when the header says the image is over the pixel limit. Unknown sizes pass to the decoder's own check. */
export function tooManyPixels(bytes: Uint8Array): boolean {
  const size = imageSize(bytes);
  return Boolean(size && size.width * size.height > MAX_PIXELS);
}

export interface Fetched {
  bytes: Uint8Array<ArrayBuffer>;
  type: string;
  url: string;
}

/** A guarded fetch. Null when the address is refused, the server fails, or the body is too large. */
export async function safeFetch(href: string, options: { pageUrl?: string; max: number; allowData?: boolean; mode?: RequestMode }): Promise<Fetched | null> {
  const target = fetchTarget(href, options.pageUrl, options.allowData);
  if (!target) return null;
  let sameOrigin = false;
  try {
    sameOrigin = options.pageUrl ? new URL(options.pageUrl).origin === target.origin : false;
  } catch {
    sameOrigin = false;
  }
  try {
    const response = await fetch(target.href, {
      credentials: 'omit',
      referrerPolicy: 'no-referrer',
      cache: 'force-cache',
      mode: options.mode,
      // A redirect could lead anywhere; follow one only within the page's own site.
      redirect: sameOrigin || target.protocol === 'data:' ? 'follow' : 'error',
      signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
    });
    if (!response.ok) return null;
    if (response.url && response.url !== target.href && !fetchTarget(response.url, options.pageUrl, options.allowData)) return null;
    const bytes = await readCapped(response, options.max);
    if (!bytes) return null;
    return { bytes, type: (response.headers.get('content-type') ?? '').split(';')[0]!.trim().toLowerCase(), url: response.url || target.href };
  } catch {
    return null;
  }
}
