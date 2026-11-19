// The page's best icon as a 128 px PNG for files.favicon, once per page.

import { FAVICON_SIZE, faviconCandidates, fitSquare, type IconLink } from '../shared/favicon';
import type { FaviconReply, ToBackground } from '../shared/messages';
import { send as toBackground } from './instance';

let cached: { url: string; png: Promise<string | null> } | null = null;

function send<T>(message: ToBackground): Promise<T> {
  return toBackground<T>(message);
}

/** The icon links the page declares, in document order. */
export function iconLinks(doc: Document = document): IconLink[] {
  return [...doc.querySelectorAll<HTMLLinkElement>('link[rel][href]')]
    .filter((l) => /icon/i.test(l.rel))
    .map((l) => ({ rel: l.rel, href: l.getAttribute('href') ?? '', sizes: l.getAttribute('sizes'), type: l.getAttribute('type') }));
}

/** Renders SVG text on a 128 px square. Null when the page blocks it or it is empty. */
async function renderSvg(svg: string): Promise<string | null> {
  try {
    const img = new Image();
    img.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    await img.decode();
    const canvas = document.createElement('canvas');
    canvas.width = FAVICON_SIZE;
    canvas.height = FAVICON_SIZE;
    const ctx = canvas.getContext('2d')!;
    const at = fitSquare(img.naturalWidth || FAVICON_SIZE, img.naturalHeight || FAVICON_SIZE);
    ctx.drawImage(img, at.x, at.y, at.width, at.height);
    const data = ctx.getImageData(0, 0, FAVICON_SIZE, FAVICON_SIZE).data;
    let painted = false;
    for (let i = 3; i < data.length && !painted; i += 16) painted = data[i] !== 0;
    return painted ? canvas.toDataURL('image/png') : null;
  } catch {
    return null;
  }
}

async function load(): Promise<string | null> {
  const urls = faviconCandidates(iconLinks(), document.baseURI);
  if (!urls.length) return null;
  const reply = await send<FaviconReply>({ type: 'favicon:fetch', urls }).catch(() => ({ ok: false }) as FaviconReply);
  if (!reply.ok) return null;
  return 'png' in reply ? reply.png : renderSvg(reply.svg);
}

/** The best icon this page offers, as a PNG data URL, or null when nothing loads. */
export function pageFavicon(): Promise<string | null> {
  if (cached?.url !== location.href) cached = { url: location.href, png: load() };
  return cached.png;
}
