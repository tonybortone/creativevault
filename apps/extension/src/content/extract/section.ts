// Puts the pieces together for one part of a page: clean HTML document,
// CSS, fonts, colours, motion timing and a title.

import type { Rect } from '../../shared/messages';
import type { FontEntry, PaletteEntry } from '@creativevault/core';
import { collectColours, collectFonts } from './collect';
import { backdropColour, computedCss, cssHeader, loadSheets, rulesCss, type CssStats, type LoadedSheets } from './css';
import { scrubUrl } from '@creativevault/core';
import { ancestorsOf, buildDocument, cleanCopy } from './html';
import { readMotion, type MotionReport } from './motion';
import { isMediaControlLabel, pageTitleWords, postAround } from '../post';

/** Below this share of classed elements with a matching rule, use computed values. */
export const MIN_RULE_COVERAGE = 0.7;

export interface SectionCapture {
  title: string;
  html: string;
  css: string;
  cssStats: CssStats;
  fonts: FontEntry[];
  colours: PaletteEntry[];
  motion: MotionReport;
  box: { width: number; height: number };
  timings: Record<string, number>;
}

const words = (text: string, max: number) => text.replace(/\s+/g, ' ').trim().split(' ').slice(0, max).join(' ');

const NAMED_PARTS: [RegExp, string][] = [
  [/\bhero\b/i, 'Hero'],
  [/\b(nav|navbar|navigation|menu)\b/i, 'Navigation'],
  [/\b(pricing|plans?)\b/i, 'Pricing'],
  [/\bfooter\b/i, 'Footer'],
  [/\bheader\b/i, 'Header'],
  [/\b(testimonials?|reviews?)\b/i, 'Testimonials'],
  [/\b(faq|questions)\b/i, 'Questions'],
  [/\b(features?)\b/i, 'Features'],
  [/\bcard\b/i, 'Card'],
  [/\b(cta|call-to-action)\b/i, 'Call to action'],
];

/**
 * A file name as words, or null when it is not words: "hero-image@2x.png" is
 * "hero image", while "1960x1044sr.jpg" or a hash such as "Eu34w3qmcwIM.jpg" is null.
 */
export function readableFileName(file: string): string | null {
  let name = file;
  try {
    name = decodeURIComponent(file);
  } catch {
    // keep it as it is
  }
  const kept = name
    .replace(/\.[a-z0-9]{2,5}$/i, '')
    .split(/[\s\-_+.@,()]+/)
    .filter((t) => /^[a-z]{3,}$/i.test(t) && /[aeiouy]/i.test(t) && !/^(jpe?g|png|webp|avif|gif|svg|img|image|photo|file|copy|final|retina|large|small|medium|thumb)$/i.test(t));
  return kept.length ? kept.join(' ').toLowerCase().replace(/^./, (c) => c.toUpperCase()) : null;
}

const siteName = () => location.hostname.replace(/^www\./, '') || 'this page';

/**
 * A video, a player around one (a video and little else: no heading, a few
 * words at most beside its buttons), or one of a player's buttons. A hero
 * with a video behind its words is not one: it keeps its own name.
 */
function isVideoPart(el: Element, control: boolean): boolean {
  if ((control && nearVideo(el)) || el.matches('video')) return true;
  if (!el.querySelector('video') || el.querySelector('h1,h2,h3,h4,h5,h6')) return false;
  const said = clean(el.textContent).split(' ').filter((w) => /\p{L}/u.test(w) && !isMediaControlLabel(w));
  return said.length < 4;
}

/**
 * A video is the part, in it, or beside it in the same player (a button
 * over X's video sits a level or two from it). An icon named Settings on an
 * icon set's page has none: it keeps its name.
 */
function nearVideo(el: Element): boolean {
  if (el.matches('video') || el.querySelector('video')) return true;
  const own = el.getBoundingClientRect();
  let up = el.parentElement;
  for (let i = 0; up && up !== el.ownerDocument.body && i < 3; i++, up = up.parentElement) {
    const video = up.querySelector('video');
    if (!video) continue;
    // Where the page is laid out, the button is over the video, not a few screens from it.
    const r = video.getBoundingClientRect();
    const laidOut = own.width > 0 && r.width > 0;
    return !laidOut || (own.left < r.right && own.right > r.left && own.top < r.bottom && own.bottom > r.top);
  }
  return false;
}

/** The heading nearest a part: in it, else the last one before it a few levels up. */
function nearestHeading(el: Element): string | null {
  const inside = clean(el.querySelector('h1,h2,h3,h4,h5,h6')?.textContent);
  if (inside) return inside;
  let up = el.parentElement;
  for (let i = 0; up && up !== el.ownerDocument.documentElement && i < 6; i++, up = up.parentElement) {
    const before = [...up.querySelectorAll('h1,h2,h3,h4,h5,h6')].filter((h) => !el.contains(h) && h.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING);
    const text = clean(before.at(-1)?.textContent);
    if (text) return text;
  }
  return null;
}

const clean = (text: string | null | undefined) => (text ?? '').replace(/\s+/g, ' ').trim();

/**
 * A short, human title for a captured part. A Motion save, or any save of a
 * video, is never named after a player's button or time (Play, 0:05): in a
 * post it is the author and the post's first words; else the nearest
 * heading, the page's title without its site, or "Video from" the site.
 */
export function titleFor(el: Element, kind: string): string {
  const own = el.getAttribute('aria-label') ?? el.getAttribute('title');
  // A player's button names nothing: on a video, or in any Motion save. Elsewhere
  // (an icon named Settings, a button named Play on a page of buttons) it is the name.
  const control = Boolean(own?.trim() && isMediaControlLabel(own)) && (kind === 'motion' || nearVideo(el));
  const video = isVideoPart(el, control);
  if (kind === 'motion' || video) {
    const post = postAround(el);
    if (post?.title) return post.title;
  }
  const label = control ? null : own;
  if (label?.trim()) return words(label, 8);
  if (video) return words(nearestHeading(el) ?? '', 8) || words(pageTitleWords(document.title), 10) || `Video from ${siteName()}`;
  // A Motion save of a button named like a player's (Settings, with no video): named by what is around it.
  if (control) {
    const around = words(nearestHeading(el) ?? '', 8) || words(pageTitleWords(document.title), 10);
    if (around) return around;
  }
  if (kind === 'icon' || el.tagName.toLowerCase() === 'svg') {
    const own = el.querySelector('title')?.textContent?.trim();
    if (own) return words(own, 8);
    // An icon inside a link or button is named by it.
    const control = el.parentElement?.closest('a, button');
    const named = control?.getAttribute('aria-label') ?? control?.getAttribute('title') ?? (control as HTMLElement | null)?.innerText;
    if (named?.trim()) return words(named, 6);
    if (kind === 'icon') return `Icon from ${siteName()}`;
  }
  if (kind === 'image' || el.tagName === 'IMG') {
    const img = el.tagName === 'IMG' ? el : el.querySelector('img');
    const alt = el.getAttribute('alt') ?? img?.getAttribute('alt');
    if (alt?.trim()) return words(alt, 8);
    const src = (img as HTMLImageElement | null)?.currentSrc || img?.getAttribute('src') || '';
    const file = /^data:/i.test(src) ? null : readableFileName(src.split('/').pop()?.split('?')[0] ?? '');
    if (file) return words(file, 8);
    const caption = el.closest('figure')?.querySelector('figcaption')?.textContent?.trim();
    if (caption) return words(caption, 8);
    return `Image from ${siteName()}`;
  }
  const heading = el.matches('h1,h2,h3,h4') ? el : el.querySelector('h1,h2,h3,h4');
  const headingText = heading?.textContent?.trim();
  const hints = `${el.id} ${el.getAttribute('class') ?? ''} ${el.tagName}`.replace(/[-_]/g, ' ');
  const part = NAMED_PARTS.find(([re]) => re.test(hints))?.[1];
  if (headingText) return part && part !== 'Card' ? `${part}: ${words(headingText, 6)}` : words(headingText, 8);
  if (part) return `${part} section`;
  const text = (el as HTMLElement).innerText?.trim();
  if (text && !isMediaControlLabel(text)) return words(text, 6);
  return `${el.tagName.toLowerCase()} section`;
}

/** within: an Area's rectangle in window coordinates: fonts and colours only from what shows inside it. */
export async function captureSection(root: Element, options: { kind?: string; sheets?: LoadedSheets; within?: Rect } = {}): Promise<SectionCapture> {
  const timings: Record<string, number> = {};
  const t0 = performance.now();
  const sheets = options.sheets ?? (await loadSheets());
  timings.sheets = Math.round(performance.now() - t0);

  const ancestors = ancestorsOf(root);
  const t1 = performance.now();
  const copy = cleanCopy(root);
  timings.html = Math.round(performance.now() - t1);

  const t2 = performance.now();
  let css = rulesCss(root, sheets, ancestors);
  if (sheets.unreadable.length > 0 && css.stats.coverage < MIN_RULE_COVERAGE) {
    css = await computedCss(root, copy.pairs, sheets);
  }
  timings.css = Math.round(performance.now() - t2);

  const t3 = performance.now();
  const fonts = collectFonts(root, options.within);
  const colours = collectColours(root, 12, options.within);
  const motion = readMotion(root, sheets);
  timings.collect = Math.round(performance.now() - t3);

  const rect = root.getBoundingClientRect();
  const title = titleFor(root, options.kind ?? 'section');
  // The same scrubbing as source.url: no tokens or OAuth fragments in the code files.
  const source = scrubUrl(location.href);
  const backdrop = `/* The page behind this part */\nbody {\n  margin: 0;\n  background-color: ${backdropColour(root)};\n}`;

  return {
    title,
    html: buildDocument({ clone: copy.clone, ancestors, title, source }),
    css: `${cssHeader(source, css.stats)}\n\n${backdrop}\n\n${css.css}\n`,
    cssStats: css.stats,
    fonts,
    colours,
    motion,
    box: { width: Math.round(rect.width), height: Math.round(rect.height) },
    timings: { ...timings, total: Math.round(performance.now() - t0) },
  };
}
