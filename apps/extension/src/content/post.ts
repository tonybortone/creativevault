// Posts in a feed: x.com, Threads, Bluesky, Mastodon, LinkedIn. A part saved
// inside one (a video recorded with Motion, most often) is named after the
// post, its author and first words, rather than after the button under the
// pointer (X's video has a Play button over it), and keeps the post's own
// address, the link around its time stamp, rather than the feed's. A Link
// save of a post shows the cover of its video when the page names no
// picture for sharing.
//
// A post is an article (or what these sites use as one) with a time stamp
// link in it: a link around a <time>, or around a time stamp such as "2h",
// whose whole address is a post's on one of these sites. A blog's or a
// Substack's article has dates and links too, but none of them is a post's
// address, so a part saved there keeps the page's address and its usual
// name. Nothing here is invented: no time stamp link on the same site, no
// address.

const POSTS = 'article, [role="article"], [data-testid^="feedItem"], [data-testid^="postThreadItem"], [data-pressable-container], .feed-shared-update-v2';
/** The whole address of a post, on the sites whose feeds have them. */
const POST_PATHS = [
  /^\/\w{1,50}\/status(?:es)?\/\d+\/?$/, // X and Twitter: /kai/status/1
  /^\/@[\w.-]+\/post\/[\w-]+\/?$/, // Threads: /@kai/post/C1
  /^\/profile\/[^/]+\/post\/[\w-]+\/?$/, // Bluesky: /profile/kai.bsky.social/post/3k
  /^\/@[\w.-]+(?:@[\w.-]+)?\/\d+\/?$/, // Mastodon: /@ann/113
  /^\/users\/[\w.-]+\/statuses\/\d+\/?$/, // Mastodon, long form
  /^\/feed\/update\/urn:li:[\w:]+\/?$/, // LinkedIn
];
/** Instagram's /p/<id> is also a Substack's article: only on Instagram. */
const INSTAGRAM_PATH = /^\/(?:[\w.]+\/)?(?:p|reel)\/[\w-]+\/?$/;
/** A time stamp's words: "2h", "15 min", "now", "Nov 27", "27 Nov 2026". */
const STAMP = /^(\d+\s?(s|m|h|d|w|y|mo|sec|secs|min|mins|hr|hrs|hours?|days?|weeks?)( ago)?|now|just now|yesterday|[a-z]{3,9}\.? \d{1,2}(, \d{4})?|\d{1,2} [a-z]{3,9}\.?( \d{4})?)$/i;
/** A post quoted inside another, as X shows it: its own author, time and words, no link of its own. */
const QUOTES = '[role="link"], blockquote, [data-testid="quoteTweet"]';
const TEXTS = '[data-testid="tweetText"], [data-testid="postText"], .status__content, .feed-shared-update-v2__description, [lang]';
/** A post's first words in its title: about this many characters. */
const FIRST_WORDS = 60;
/** The author's name in a title: at most this many characters. */
const AUTHOR_MAX = 40;

const clean = (text: string | null | undefined) => (text ?? '').replace(/\s+/g, ' ').trim();
const host = (h: string) => h.replace(/^(www|m|mobile)\./, '');

/**
 * The labels of a video player's controls, and its times: never a save's
 * name. In English, Italian, German, French, Spanish and Portuguese, the
 * languages people most often run these sites in here.
 */
const CONTROLS = new RegExp(
  '^(' +
    [
      // English
      'play', 'pause', 'mute', 'unmute', 'replay', 'play again', 'volume', 'settings', 'captions', 'subtitles', 'seek', 'skip', 'live',
      '(enter |exit )?full ?screen', '(enter |exit )?picture[ -]in[ -]picture',
      // Italian
      'riproduci', 'pausa', 'metti in pausa', 'disattiva audio', 'attiva audio', 'riattiva audio', 'schermo intero', 'esci da schermo intero', 'impostazioni', 'sottotitoli', 'in diretta',
      // German
      'wiedergabe', 'abspielen', 'wiedergeben', 'stummschalten', 'ton an', 'ton aus', 'stummschaltung aufheben', 'vollbild', 'vollbildmodus', 'einstellungen', 'lautstärke', 'untertitel',
      // French ("lire" alone is also "read": left out)
      'lecture', 'couper le son', 'activer le son', 'réactiver le son', 'plein écran', 'quitter le plein écran', 'paramètres', 'sous-titres', 'en direct',
      // Spanish and Portuguese
      'reproducir', 'silenciar', 'activar sonido', 'pantalla completa', 'configuración', 'subtítulos', 'en vivo', 'en directo',
      'reproduzir', 'pausar', 'ativar som', 'desativar som', 'tela cheia', 'ecrã inteiro', 'configurações', 'legendas', 'ao vivo',
    ].join('|') +
    ')( video| il video| das video| la vidéo| el vídeo| o vídeo)?$',
  'i',
);
/** A time, or what is left of it: 0:05, 00:05 / 00:06, -0:05. */
const TIME = /^-?\d{1,2}(:\d{2}){1,2}(\s*\/\s*-?\d{1,2}(:\d{2}){1,2})?$/;
/** A keyboard shortcut after a label: "Play (k)", "Play keyboard shortcut k", "Pausa (k)". */
const SHORTCUT = /\s*(\([^()]{1,12}\)|\b(keyboard )?shortcut\s+\S{1,6})$/i;

/** True for a player's button or time: Play, Pause (k), Mute, Riproduci, Full screen, 0:05, -0:05, LIVE, in any letter case. */
export function isMediaControlLabel(label: string): boolean {
  const text = clean(label).replace(SHORTCUT, '').trim();
  return CONTROLS.test(text) || TIME.test(text);
}

/** Words that name a feed, not what is in it: a page title of only these says nothing. */
const FEEDS = /^(home|feed|for you|following|explore|notifications|search|timeline|latest|top)$/i;

/**
 * A page title without its site: "Our work / Studio" is "Our work",
 * "(3) Home / X" is "" (a feed's name says nothing of a post in it).
 */
export function pageTitleWords(title: string): string {
  let t = clean(title).replace(/^\(\d+\+?\)\s*/, '');
  for (;;) {
    const m = t.match(/^(.+)\s+(?:\/|\||-|–|—|·|•)\s+([^/|–—·•]+)$/);
    if (!m || m[2]!.split(' ').length > 3) break;
    t = m[1]!.trim();
  }
  return FEEDS.test(t) ? '' : t;
}

/**
 * The first words of a post: its first sentence or clause when that has a
 * few words, else as many words as fit. A greeting of one or two words
 * before the first full stop is left out ("Wow. This is...").
 */
export function firstWords(text: string, max = FIRST_WORDS): string {
  let t = clean(text);
  const opening = t.match(/^([^.!?]+)[.!?]+\s+(?=\S)/);
  if (opening && opening[1]!.split(' ').length < 3) t = t.slice(opening[0].length);
  // A full stop counts only before a space: "shapes.dev" is one word.
  const clause = t.match(/^(.+?)[.!?;:,](?=\s|$)/);
  let cut = clause && clause[1]!.split(' ').length >= 3 ? clause[1]! : t;
  if (cut.length > max) {
    const room = cut.slice(0, max + 1);
    const space = room.lastIndexOf(' ');
    cut = space > max / 3 ? room.slice(0, space) : cut.slice(0, max);
  }
  return cut.replace(/[\s,;:.–—-]+$/, '');
}

export interface Post {
  /** The post's own element. */
  el: Element;
  author: string | null;
  text: string | null;
  /** The post's own address, on the same site as the page; null when the page links none. */
  permalink: string | null;
  /** "Author: first words", or the first words alone. Null without words. */
  title: string | null;
}

/** True when a link's whole address is a post's, on a site whose feed has posts. */
function isPostAddress(a: HTMLAnchorElement): boolean {
  const path = pathOf(a);
  if (POST_PATHS.some((re) => re.test(path))) return true;
  try {
    return /(^|\.)instagram\.com$/.test(new URL(a.href).hostname) && INSTAGRAM_PATH.test(path);
  } catch {
    return false;
  }
}

/** The link around a post's time stamp: around a <time> or a time stamp's words, to a post's address. */
function timeLink(post: Element): HTMLAnchorElement | null {
  for (const a of post.querySelectorAll<HTMLAnchorElement>('a[href]')) {
    if (insideQuote(a, post) || !isPostAddress(a)) continue;
    if (a.querySelector('time') || STAMP.test(clean(a.textContent))) return a;
  }
  return null;
}

/** The quoted post `el` sits in, inside `post`: one with its own author or time. */
function quoteAround(el: Element, post: Element): Element | null {
  for (let q = el.closest(QUOTES); q && q !== post && post.contains(q); q = q.parentElement?.closest(QUOTES) ?? null) {
    if (q.querySelector('time, [data-testid="User-Name"]')) return q;
  }
  return null;
}

const insideQuote = (el: Element, post: Element) => quoteAround(el, post) !== null;

function pathOf(a: HTMLAnchorElement): string {
  try {
    return new URL(a.getAttribute('href') ?? '', a.ownerDocument.baseURI).pathname;
  } catch {
    return '';
  }
}

function sameSite(href: string, doc: Document): boolean {
  try {
    return host(new URL(href).hostname) === host(new URL(doc.baseURI).hostname);
  } catch {
    return false;
  }
}

/** The author: the first link to a profile whose address the post's own starts with ("/kai" for "/kai/status/1"). */
function authorOf(post: Element, stamp: HTMLAnchorElement | null, quoted = false): string | null {
  const own = stamp ? pathOf(stamp).split('/').filter(Boolean) : [];
  const mine = (el: Element) => quoted || !insideQuote(el, post);
  for (const a of post.querySelectorAll<HTMLAnchorElement>('a[href]')) {
    if (a === stamp || a.contains(stamp) || !mine(a)) continue;
    const parts = pathOf(a).split('/').filter(Boolean);
    const profile = own.length > parts.length && parts.length > 0 && parts.every((p, i) => p === own[i]);
    if (!profile) continue;
    // "Ann Lee @ann": the name, without the handle.
    const name = clean(clean(a.textContent).replace(/(^|\s)@[\w.-]+/g, ' '));
    if (name) return name.slice(0, AUTHOR_MAX).trim();
  }
  const named = [...post.querySelectorAll('[rel~="author"], [itemprop="author"], [data-testid="User-Name"], .update-components-actor__name')].find(mine);
  const name = clean(clean(named?.textContent).replace(/(^|\s)@[\w.-]+.*$/, ''));
  return name ? name.slice(0, AUTHOR_MAX).trim() : null;
}

/** A post's own words, never those of a post it quotes. `quoted`: the post is itself a quote. */
function textOf(post: Element, quoted = false): string | null {
  const own = (el: Element) => quoted || !insideQuote(el, post);
  const block = [...post.querySelectorAll(TEXTS)].find((el) => !el.closest('a') && own(el) && clean(el.textContent));
  const text = clean(block?.textContent);
  if (text) return text;
  const paragraph = [...post.querySelectorAll('p, div[dir="auto"], span[dir="auto"]')]
    .filter(own)
    .map((p) => clean(p.textContent))
    .find((t) => t.split(' ').length >= 3);
  return paragraph ?? null;
}

function postFrom(el: Element, stamp: HTMLAnchorElement | null, quoted = false): Post {
  const author = authorOf(el, stamp, quoted);
  const text = textOf(el, quoted);
  const href = stamp?.href ?? null;
  const permalink = href && sameSite(href, el.ownerDocument) ? href : null;
  const first = text ? firstWords(text) : '';
  return { el, author, text, permalink, title: first ? (author ? `${author}: ${first}` : first) : null };
}

/**
 * The post a part sits in: the nearest article with a time stamp link. A
 * part in a post quoted inside it belongs to the quoted post: its author and
 * words, and no address (the quote links none of its own, and the quoting
 * post's is not its). Null outside a post.
 */
export function postAround(part: Element): Post | null {
  for (let el = part.closest(POSTS); el; el = el.parentElement?.closest(POSTS) ?? null) {
    const stamp = timeLink(el);
    if (!stamp) continue;
    const quote = quoteAround(part, el);
    return quote ? postFrom(quote, null, true) : postFrom(el, stamp);
  }
  return null;
}

/** Every post on the page, outermost first. */
function posts(doc: Document): Post[] {
  return [...doc.querySelectorAll(POSTS)].filter((el) => !el.parentElement?.closest(POSTS)).flatMap((el) => {
    const stamp = timeLink(el);
    return stamp ? [postFrom(el, stamp)] : [];
  });
}

/** An image's size: its own, else its attributes, else as laid out. */
function sizeOf(img: HTMLImageElement): { width: number; height: number } {
  const r = img.getBoundingClientRect();
  return { width: Math.max(img.naturalWidth || 0, img.width || 0, r.width), height: Math.max(img.naturalHeight || 0, img.height || 0, r.height) };
}

/**
 * The cover of a post's video, for a Link save of the post: its <video
 * poster>, else its first large picture (never the avatar). On a post's own
 * page the post is the one whose address is the page's, else the first.
 * Empty on a page with no post. Never the video itself.
 */
export function postCover(doc: Document, href: string): string[] {
  const all = posts(doc);
  let path = '';
  try {
    path = new URL(href).pathname.replace(/\/+$/, '');
  } catch {
    // keep it empty
  }
  const post = all.find((p) => p.permalink && new URL(p.permalink).pathname.replace(/\/+$/, '') === path) ?? all[0];
  if (!post) return [];
  const absolute = (url: string) => {
    try {
      const u = new URL(url, doc.baseURI);
      return /^https?:$/.test(u.protocol) ? u.href : null;
    } catch {
      return null;
    }
  };
  for (const video of post.el.querySelectorAll('video[poster]')) {
    const poster = absolute(video.getAttribute('poster') ?? '');
    if (poster) return [poster];
  }
  for (const img of post.el.querySelectorAll('img')) {
    const size = sizeOf(img);
    if (size.width < 200 || size.height < 100) continue;
    const src = absolute(img.currentSrc || img.getAttribute('src') || '');
    if (src) return [src];
  }
  return [];
}
