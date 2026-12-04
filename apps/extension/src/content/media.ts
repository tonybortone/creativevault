// Images and icons: previews made from the file itself, not from a crop of
// the screen. An image save keeps the original picture at its own size; an
// icon is rendered from its SVG, big and sharp. When the page does not let
// us read the file, the caller falls back to a screenshot of the element.

import { isImg, styleOf } from './frames';
import { bestSrcsetCandidate, iconRenderSize, PREVIEW_MAX_SIDE, PREVIEW_QUALITY, previewSize } from '../shared/crop';
import { pictureCandidates, type MetaTag } from '../shared/pagePicture';
import type { OriginalReply, ShotReply, ToBackground } from '../shared/messages';
import { send as toBackground } from './instance';
import { quietDocument } from './extract/html';

const SVG_NS = 'http://www.w3.org/2000/svg';
/**
 * Presentation properties that page CSS often sets on icons, with their SVG
 * initial values. Only values that differ are inlined, so the SVG stands
 * alone and stays short. currentColor is already resolved in fill and stroke.
 */
const SVG_STYLE: Record<string, string> = {
  fill: 'rgb(0, 0, 0)',
  'fill-opacity': '1',
  'fill-rule': 'nonzero',
  stroke: 'none',
  'stroke-width': '1px',
  'stroke-opacity': '1',
  'stroke-linecap': 'butt',
  'stroke-linejoin': 'miter',
  'stroke-dasharray': 'none',
  'stroke-miterlimit': '4',
  opacity: '1',
  'clip-rule': 'nonzero',
  'stop-color': 'rgb(0, 0, 0)',
  'stop-opacity': '1',
  visibility: 'visible',
};
const TEXT_STYLE = ['font-family', 'font-size', 'font-weight', 'letter-spacing'];

function send<T>(message: ToBackground): Promise<T> {
  return toBackground<T>(message);
}

const absolute = (url: string, base = document.baseURI) => {
  try {
    return new URL(url, base).href;
  } catch {
    return url;
  }
};

/**
 * The original file behind an image element: the best candidate of the
 * srcset the browser chose from (so art direction in <picture> is kept),
 * else the current source, else a CSS background image.
 */
export function originalImageUrl(el: Element): string | null {
  const img = isImg(el) ? el : el.querySelector('img');
  // Relative addresses are the image's own page's: a frame may have another base than the top page.
  const base = el.ownerDocument.baseURI;
  if (img) {
    const current = img.currentSrc || img.src;
    const sets = [img.getAttribute('srcset'), ...[...(img.closest('picture')?.querySelectorAll('source') ?? [])].map((s) => s.getAttribute('srcset'))];
    // The set that holds what the browser shows, else the image's own.
    const set = sets.find((s) => s && current && s.split(/\s|,/).some((u) => u && absolute(u, base) === current)) ?? img.getAttribute('srcset');
    const best = bestSrcsetCandidate(set);
    return best ? absolute(best, base) : current || null;
  }
  const bg = styleOf(el).backgroundImage.match(/url\(\s*(['"]?)([^'")]+)\1\s*\)/);
  return bg?.[2] ? absolute(bg[2], base) : null;
}

/** The original image, as screenshot.png at its own size and a preview made from it. */
/** The original image file for files.image (data URL), or null when the page does not let us read it. */
export async function originalImageFile(el: Element): Promise<string | null> {
  const url = originalImageUrl(el);
  if (!url) return null;
  const reply = await send<OriginalReply>({ type: 'image:original', url }).catch(() => null);
  return reply?.ok ? reply.data : null;
}

export async function originalImageShot(el: Element): Promise<ShotReply | null> {
  const url = originalImageUrl(el);
  if (!url) return null;
  const reply = await send<ShotReply>({ type: 'image:fetch', url }).catch(() => null);
  if (reply?.ok) return reply;
  // The worker cannot decode SVG; draw a vector <img> here, big and sharp.
  const img = isImg(el) ? el : el.querySelector('img');
  if (img && /\.svg(?:[?#]|$)|^data:image\/svg\+xml/i.test(img.currentSrc || img.src)) return vectorImageShot(img);
  return null;
}

/**
 * An SVG file shown in an <img>, rendered at vector size. Null when the canvas is tainted.
 * It draws the page's own image, already loaded, so it makes no request (a copy would load
 * again with the page's cookies).
 */
async function vectorImageShot(img: HTMLImageElement): Promise<ShotReply | null> {
  try {
    const box = img.getBoundingClientRect();
    const size = iconRenderSize(box.width || img.naturalWidth, box.height || img.naturalHeight);
    await img.decode();
    return await renderToShot(img, size);
  } catch {
    return null;
  }
}

/** Draws an image onto a canvas of this size and encodes the preview. screenshot.png is the page around it, taken apart. */
async function renderToShot(source: CanvasImageSource, size: { width: number; height: number }): Promise<ShotReply | null> {
  const canvas = document.createElement('canvas');
  canvas.width = size.width;
  canvas.height = size.height;
  const ctx = canvas.getContext('2d')!;
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(source, 0, 0, size.width, size.height);
  if (blank(ctx, size.width, size.height)) return null;
  const fit = previewSize(size.width, size.height, PREVIEW_MAX_SIDE);
  const webp = await canvasToDataUrl(canvas, 'image/webp', PREVIEW_QUALITY);
  return { ok: true, preview: webp.url, bytes: webp.size, width: fit.width, height: fit.height };
}

/** Copies the defs a <use> points to from elsewhere in the page (source), as icon sprites do. */
function inlineReferences(clone: SVGSVGElement, source: Document) {
  const defs = clone.ownerDocument.createElementNS(SVG_NS, 'defs');
  const seen = new Set<string>();
  for (const use of clone.querySelectorAll('use')) {
    const ref = use.getAttribute('href') ?? use.getAttribute('xlink:href') ?? '';
    if (!ref.startsWith('#')) continue;
    const id = ref.slice(1);
    if (seen.has(id) || clone.querySelector(`[id="${CSS.escape(id)}"]`)) continue;
    const target = source.getElementById(id);
    if (!target) continue;
    seen.add(id);
    defs.append(clone.ownerDocument.importNode(target, true));
  }
  if (defs.childNodes.length) clone.prepend(defs);
}

/** A standalone copy of an inline SVG: computed colours and strokes inlined, sprites resolved. */
export function standaloneSvg(svg: SVGSVGElement): { markup: string; width: number; height: number } {
  const box = svg.getBoundingClientRect();
  // Copied into a document of its own, so an <image> inside is not fetched again by the page.
  const clone = quietDocument().importNode(svg, true);
  const originals = [svg, ...svg.querySelectorAll('*')];
  const copies = [clone, ...clone.querySelectorAll('*')];
  originals.forEach((original, i) => {
    const copy = copies[i] as Element | undefined;
    if (!copy) return;
    const cs = styleOf(original);
    const isText = original.tagName === 'text' || original.tagName === 'tspan';
    const style = [...Object.keys(SVG_STYLE), ...(isText ? TEXT_STYLE : [])]
      .map((p) => [p, cs.getPropertyValue(p).trim()] as const)
      .filter(([p, v]) => v && v !== 'normal' && v !== SVG_STYLE[p])
      .map(([p, v]) => `${p}: ${v}`)
      .join('; ');
    if (style) copy.setAttribute('style', style);
    else copy.removeAttribute('style');
  });
  inlineReferences(clone, svg.ownerDocument);
  clone.setAttribute('xmlns', SVG_NS);
  if (!clone.getAttribute('viewBox')) clone.setAttribute('viewBox', `0 0 ${box.width} ${box.height}`);
  clone.setAttribute('width', String(Math.round(box.width)));
  clone.setAttribute('height', String(Math.round(box.height)));
  return { markup: new XMLSerializer().serializeToString(clone), width: box.width, height: box.height };
}

function canvasToDataUrl(canvas: HTMLCanvasElement, type: string, quality?: number): Promise<{ url: string; size: number }> {
  return new Promise((resolve, reject) =>
    canvas.toBlob(
      (blob) => {
        if (!blob) return reject(new Error('Could not encode'));
        const reader = new FileReader();
        reader.onload = () => resolve({ url: String(reader.result), size: blob.size });
        reader.onerror = () => reject(reader.error);
        reader.readAsDataURL(blob);
      },
      type,
      quality,
    ),
  );
}

/** True when every pixel is transparent: a render that silently failed. */
function blank(ctx: CanvasRenderingContext2D, width: number, height: number): boolean {
  const data = ctx.getImageData(0, 0, width, height).data;
  for (let i = 3; i < data.length; i += 16) if (data[i] !== 0) return false;
  return true;
}

/**
 * An icon rendered from its SVG at twice its size or more, so its card is
 * sharp. Null when the page blocks it (a strict CSP, external references)
 * or the render comes out empty.
 */
export async function svgIconShot(svg: SVGSVGElement): Promise<{ shot: ShotReply; markup: string } | null> {
  try {
    const { markup, width, height } = standaloneSvg(svg);
    if (width < 1 || height < 1) return null;
    const size = iconRenderSize(width, height);
    const img = new Image();
    img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(markup)}`;
    await img.decode();
    const shot = await renderToShot(img, size);
    return shot ? { shot, markup } : null;
  } catch {
    return null;
  }
}

/** The page's meta tags, keys in lower case: og:image, og:title, twitter:image. */
export function pageMetas(doc: Document = document): MetaTag[] {
  return [...doc.querySelectorAll<HTMLMetaElement>('meta[content]')]
    .map((m) => ({ key: (m.getAttribute('property') ?? m.getAttribute('name') ?? '').trim().toLowerCase(), content: m.content.trim() }))
    .filter((m) => m.key && m.content);
}

/**
 * The picture the site chose for sharing this page, the first that loads:
 * a YouTube thumbnail, og:image, twitter:image, then the cover of a post's
 * video (`covers`). Null when none loads. A video itself is never fetched.
 */
export async function pagePictureShot(href: string, metas: MetaTag[], covers: string[] = []): Promise<ShotReply | null> {
  for (const url of pictureCandidates(href, metas, covers).slice(0, 7)) {
    const reply = await send<ShotReply>({ type: 'image:fetch', url }).catch(() => null);
    // A tiny picture is a tracking pixel or a placeholder, not a preview.
    if (reply?.ok && reply.width >= 120 && reply.height >= 60) return reply;
  }
  return null;
}
