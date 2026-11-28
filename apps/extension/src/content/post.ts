// Posts in a feed: x.com, Threads, Bluesky, Mastodon, LinkedIn. A part saved
// inside one (a video recorded with Motion, most often) is named after the
// post, its author and first words, rather than after the button under the
// pointer (X's video has a Play button over it), and keeps the post's own
// address, the link around its time stamp, rather than the feed's. A Link
// save of a post shows the cover of its video when the page names no
// picture for sharing.
//
// A post is an article (or what these sites use as one) with a time stamp
// link in it. Nothing here is invented: no time stamp link on the same site,
// no address.

const POSTS = 'article, [role="article"], [data-testid^="feedItem"], [data-testid^="postThreadItem"], [data-pressable-container], .feed-shared-update-v2';
/** Addresses of a post: /status/<id> (X), /post/<id> (Threads, Bluesky), /@user/<id> (Mastodon). */
const POST_PATH = /\/(status|statuses|post|posts|p|reel)\/[\w-]+|\/@[\w.-]+\/\d+/;
const TEXTS = '[data-testid="tweetText"], [data-testid="postText"], .status__content, .feed-shared-update-v2__description, [lang]';
/** A post's first words in its title: about this many characters. */
const FIRST_WORDS = 60;
/** The author's name in a title: at most this many characters. */
const AUTHOR_MAX = 40;

const clean = (text: string | null | undefined) => (text ?? '').replace(/\s+/g, ' ').trim();
const host = (h: string) => h.replace(/^(www|m|mobile)\./, '');

/** The labels of a video player's controls, and its times: never a save's name. */
const CONTROLS =
  /^(play|pause|mute|unmute|replay|play again|volume|settings|captions|subtitles|seek|skip|(enter |exit )?full ?screen|picture[ -]in[ -]picture|(enter |exit )?picture[ -]in[ -]picture)( video)?$/i;
const TIME = /^\d{1,2}(:\d{2}){1,2}(\s*\/\s*\d{1,2}(:\d{2}){1,2})?$/;

/** True for a player's button or time: Play, Pause, Mute, Full screen, 0:05, 00:05 / 00:06, in any letter case. */
export function isMediaControlLabel(label: string): boolean {
  const text = clean(label);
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

/** The link around a post's time stamp. */
function timeLink(post: Element): HTMLAnchorElement | null {
  for (const time of post.querySelectorAll('time')) {
    const a = time.closest('a[href]');
    if (a && post.contains(a)) return a as HTMLAnchorElement;
  }
  for (const a of post.querySelectorAll<HTMLAnchorElement>('a[href]')) {
    if (POST_PATH.test(pathOf(a))) return a;
  }
  return null;
}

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
function authorOf(post: Element, stamp: HTMLAnchorElement | null): string | null {
  const own = stamp ? pathOf(stamp).split('/').filter(Boolean) : [];
  for (const a of post.querySelectorAll<HTMLAnchorElement>('a[href]')) {
    if (a === stamp || a.contains(stamp)) continue;
    const parts = pathOf(a).split('/').filter(Boolean);
    const profile = own.length > parts.length && parts.length > 0 && parts.every((p, i) => p === own[i]);
    if (!profile) continue;
    // "Ann Lee @ann": the name, without the handle.
    const name = clean(clean(a.textContent).replace(/(^|\s)@[\w.-]+/g, ' '));
    if (name) return name.slice(0, AUTHOR_MAX).trim();
  }
  const named = post.querySelector('[rel~="author"], [itemprop="author"], [data-testid="User-Name"], .update-components-actor__name');
  const name = clean(clean(named?.textContent).replace(/(^|\s)@[\w.-]+.*$/, ''));
  return name ? name.slice(0, AUTHOR_MAX).trim() : null;
}

function textOf(post: Element): string | null {
  const block = [...post.querySelectorAll(TEXTS)].find((el) => !el.closest('a') && clean(el.textContent));
  const text = clean(block?.textContent);
  if (text) return text;
  const paragraph = [...post.querySelectorAll('p, div[dir="auto"], span[dir="auto"]')].map((p) => clean(p.textContent)).find((t) => t.split(' ').length >= 3);
  return paragraph ?? null;
}

function postFrom(el: Element, stamp: HTMLAnchorElement | null): Post {
  const author = authorOf(el, stamp);
  const text = textOf(el);
  const href = stamp?.href ?? null;
  const permalink = href && sameSite(href, el.ownerDocument) ? href : null;
  const first = text ? firstWords(text) : '';
  return { el, author, text, permalink, title: first ? (author ? `${author}: ${first}` : first) : null };
}

/** The post a part sits in: the nearest article with a time stamp link. Null outside a post. */
export function postAround(part: Element): Post | null {
  for (let el = part.closest(POSTS); el; el = el.parentElement?.closest(POSTS) ?? null) {
    const stamp = timeLink(el);
    if (stamp) return postFrom(el, stamp);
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
