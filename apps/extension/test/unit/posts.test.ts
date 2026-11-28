// @vitest-environment happy-dom
// Parts saved from a post in a feed (x.com/home, Threads, Bluesky, Mastodon):
// a Motion save is named after the post, never after the player's Play or
// Pause button, and links to the post itself, not to the feed. A Link save
// of a post with a video shows the video's own cover. All made-up pages.

import { firstWords, isMediaControlLabel, pageTitleWords, postAround, postCover } from '../../src/content/post';
import { titleFor, type SectionCapture } from '../../src/content/extract/section';
import { buildPartSave } from '../../src/content/saves';

const page = (html: string, url = 'https://x.com/home', title = 'Home / X') => {
  (window as unknown as { happyDOM: { setURL(href: string): void } }).happyDOM.setURL(url);
  document.title = title;
  document.body.innerHTML = html;
};

/** A post in an X like feed, with a video whose player has a Play button over it. */
const xPost = (opts: { text?: string; poster?: string | null; status?: string } = {}) => `
  <article>
    <div class="head">
      <a href="/marapod"><span>Mara Pod</span></a>
      <a href="/marapod">@marapod</a>
      <span>·</span>
      <a href="${opts.status ?? '/marapod/status/1790000000000000001'}"><time datetime="2026-11-28T09:00:00Z">15h</time></a>
    </div>
    <div lang="en" data-testid="tweetText">${opts.text ?? 'shapes.dev hit 418k views, +2200 accounts and +13k saved references in only 3 weeks.'}</div>
    <div class="player" id="player">
      <video id="video" ${opts.poster === null ? '' : `poster="${opts.poster ?? 'https://pbs.example.com/thumb/cover.jpg'}"`}></video>
      <div class="controls"><button id="play" aria-label="Play"></button><span id="time">0:05 / 0:06</span><button aria-label="Mute">x</button></div>
    </div>
  </article>`;

describe('media control labels', () => {
  it('knows a player’s buttons and times, in any letter case', () => {
    for (const label of ['Play', 'PAUSE', 'mute', 'Unmute', 'Replay', 'Volume', 'Settings', 'Full screen', 'Fullscreen', 'Exit full screen', 'Picture in picture', 'Picture-in-picture', 'Play video', '0:05', '00:05 / 00:06', '1:02:03']) {
      expect(isMediaControlLabel(label), label).toBe(true);
    }
    for (const label of ['Playground', 'Pricing plans', 'Paused for thought', 'Hero', '2025 moodboard']) {
      expect(isMediaControlLabel(label), label).toBe(false);
    }
  });
});

describe('the post around a part', () => {
  it('finds the author, the first words and the post’s own address on an X like feed', () => {
    page(xPost());
    const post = postAround(document.getElementById('play')!)!;
    expect(post.author).toBe('Mara Pod');
    expect(post.permalink).toBe('https://x.com/marapod/status/1790000000000000001');
    expect(post.title).toBe('Mara Pod: shapes.dev hit 418k views');
  });

  it('finds Mastodon and Bluesky posts too', () => {
    page(
      `<article><div class="status">
        <a class="status__display-name" href="https://mastodon.example/@ann"><bdi><strong>Ann Lee</strong></bdi> <span>@ann</span></a>
        <a class="status__relative-time" href="https://mastodon.example/@ann/113000000000000001"><time datetime="2026-11-28">2h</time></a>
        <div class="status__content" lang="en"><p>New shader demo! Waves all the way down</p></div>
        <div class="media"><video id="m"></video></div>
      </div></article>`,
      'https://mastodon.example/home',
      'Home - Mastodon',
    );
    const mastodon = postAround(document.getElementById('m')!)!;
    expect(mastodon.title).toBe('Ann Lee: New shader demo');
    expect(mastodon.permalink).toBe('https://mastodon.example/@ann/113000000000000001');

    page(
      `<div data-testid="feedItem-by-kai.bsky.social">
        <a href="/profile/kai.bsky.social">Kai Moreno</a>
        <a href="/profile/kai.bsky.social/post/3kxyzabc" aria-label="November 28, 2026">2h</a>
        <div data-testid="postText">Tiny loader animation I made this weekend</div>
        <div><video id="b"></video></div>
      </div>`,
      'https://bsky.example/',
      'Home — Bluesky',
    );
    const bluesky = postAround(document.getElementById('b')!)!;
    expect(bluesky.title).toBe('Kai Moreno: Tiny loader animation I made this weekend');
    expect(bluesky.permalink).toBe('https://bsky.example/profile/kai.bsky.social/post/3kxyzabc');
  });

  it('never invents an address: a time stamp linking to another site is not the post’s', () => {
    page(xPost({ status: 'https://elsewhere.example/marapod/status/1' }));
    expect(postAround(document.getElementById('play')!)?.permalink ?? null).toBeNull();
  });

  it('is nothing outside a post', () => {
    page('<main><h2>Showreel</h2><div><video id="v"></video></div></main>', 'https://studio.example/work', 'Work | Studio');
    expect(postAround(document.getElementById('v')!)).toBeNull();
  });

  it('cuts the first words sensibly', () => {
    expect(firstWords('shapes.dev hit 418k views, +2200 accounts and more')).toBe('shapes.dev hit 418k views');
    expect(firstWords('Wow. This is the smoothest page transition I have seen in a very long time on the web')).toBe('This is the smoothest page transition I have seen in a very');
    expect(firstWords('One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen', 30)).toBe('One two three four five six');
  });
});

describe('a Motion save’s title', () => {
  it('is never the player’s Play button: it names the post', () => {
    page(xPost());
    expect(titleFor(document.getElementById('play')!, 'motion')).toBe('Mara Pod: shapes.dev hit 418k views');
    expect(titleFor(document.getElementById('player')!, 'motion')).toBe('Mara Pod: shapes.dev hit 418k views');
  });

  it('a Section of a video in a post is named the same way', () => {
    page(xPost());
    expect(titleFor(document.getElementById('player')!, 'section')).toBe('Mara Pod: shapes.dev hit 418k views');
  });

  it('outside a post: the nearest heading, else the page title without its site, else “Video from” the site', () => {
    page('<main><section><h2>Showreel 2026</h2><div id="wrap"><video id="v"></video><button id="p" aria-label="Pause"></button></div></section></main>', 'https://studio.example/work', 'Work | Studio');
    expect(titleFor(document.getElementById('p')!, 'motion')).toBe('Showreel 2026');
    page('<div id="wrap"><video id="v"></video><button id="p" aria-label="Unmute"></button><span>00:05 / 00:06</span></div>', 'https://studio.example/work', 'Our work / Studio');
    expect(titleFor(document.getElementById('wrap')!, 'motion')).toBe('Our work');
    page('<div id="wrap"><video id="v"></video><button id="p" aria-label="PLAY"></button></div>', 'https://x.com/home', '(3) Home / X');
    expect(titleFor(document.getElementById('p')!, 'motion')).toBe('Video from x.com');
  });

  it('keeps a part’s own name when it is not a player’s button', () => {
    page('<button id="b" aria-label="Open menu"><span></span></button>', 'https://studio.example/', 'Studio');
    expect(titleFor(document.getElementById('b')!, 'motion')).toBe('Open menu');
  });

  it('cleans page titles', () => {
    expect(pageTitleWords('(1) Home / X')).toBe('');
    expect(pageTitleWords('Our work / Studio')).toBe('Our work');
    expect(pageTitleWords('Pricing | Linear')).toBe('Pricing');
    expect(pageTitleWords('How we built it - The Verge')).toBe('How we built it');
    expect(pageTitleWords('Shapes')).toBe('Shapes');
  });
});

describe('a post’s video cover, for a Link save', () => {
  it('is the video’s poster', () => {
    page(xPost(), 'https://x.com/marapod/status/1790000000000000001', 'Mara Pod on X: "shapes.dev hit 418k views" / X');
    expect(postCover(document, location.href)).toEqual(['https://pbs.example.com/thumb/cover.jpg']);
  });

  it('else the post’s first large picture, never the avatar', () => {
    page(
      xPost({ poster: null }).replace('<div class="player" id="player">', '<img src="/avatar.jpg" width="40" height="40"><div class="player" id="player"><img src="https://pbs.example.com/media/frame.jpg" width="518" height="292">'),
      'https://x.com/marapod/status/1790000000000000001',
    );
    expect(postCover(document, location.href)).toEqual(['https://pbs.example.com/media/frame.jpg']);
  });

  it('on a post’s own page, takes that post, not a reply above or below it', () => {
    page(
      xPost({ status: '/someone/status/1', poster: 'https://pbs.example.com/reply.jpg' }) + xPost(),
      'https://x.com/marapod/status/1790000000000000001',
    );
    expect(postCover(document, location.href)).toEqual(['https://pbs.example.com/thumb/cover.jpg']);
  });

  it('is nothing on a page without a post', () => {
    page('<main><video poster="/hero.jpg"></video></main>', 'https://studio.example/', 'Studio');
    expect(postCover(document, location.href)).toEqual([]);
  });
});

describe('a part saved from a post in a feed', () => {
  const capture = { title: 'x', html: '<div></div>', css: '', cssStats: {}, fonts: [], colours: [], motion: {}, box: { width: 518, height: 292 }, timings: {} } as unknown as SectionCapture;

  it('links to the post, and keeps the page’s title and the site', () => {
    page(xPost());
    const { save } = buildPartSave({ kind: 'motion', space: 'refs', capture, shot: null, part: document.getElementById('play') });
    expect(save.source.url).toBe('https://x.com/marapod/status/1790000000000000001');
    expect(save.source.pageTitle).toBe('Home / X');
    expect(save.source.domain).toBe('x.com');
  });

  it('keeps the page’s address outside a post, or when the post links elsewhere', () => {
    page('<main><video id="v"></video></main>', 'https://studio.example/work', 'Work');
    expect(buildPartSave({ kind: 'motion', space: 'refs', capture, shot: null, part: document.getElementById('v') }).save.source.url).toBe('https://studio.example/work');
    page(xPost({ status: 'https://elsewhere.example/marapod/status/1' }));
    expect(buildPartSave({ kind: 'motion', space: 'refs', capture, shot: null, part: document.getElementById('play') }).save.source.url).toBe('https://x.com/home');
  });
});

// Review: the rules for posts reach only posts on a feed. A blog, a news
// site or a Substack post is an <article> too, with links and dates in it;
// none of those is a post's own address, and a part saved there keeps the
// page's address and its usual name.
describe('pages that are not a feed', () => {
  const capture = { title: 'x', html: '<div></div>', css: '', cssStats: {}, fonts: [], colours: [], motion: {}, box: { width: 518, height: 292 }, timings: {} } as unknown as SectionCapture;

  it('a Substack post linking to another post keeps its own address', () => {
    page(
      `<article><h1>My post</h1><p>As I wrote in <a href="/p/older-post">an older post</a>, the editor needed work on every screen.</p>
        <figure id="fig"><img src="/chart.png" width="600" height="400"><figcaption>The chart</figcaption></figure></article>`,
      'https://pub.substack.com/p/my-post',
      'My post - by Ann',
    );
    expect(postAround(document.getElementById('fig')!)).toBeNull();
    expect(buildPartSave({ kind: 'section', space: 'refs', capture, shot: null, part: document.getElementById('fig') }).save.source.url).toBe('https://pub.substack.com/p/my-post');
  });

  it('a blog whose date links to its month keeps its own address, and a video there is named by the heading', () => {
    page(
      `<article><header><h1>A whole new editor</h1><a href="/2024/05/"><time datetime="2024-05-02">May 2, 2024</time></a></header>
        <p>We shipped a whole new editor this week, and here it is moving.</p>
        <div id="player"><video id="v"></video><button id="play" aria-label="Play"></button></div></article>`,
      'https://blog.example.com/2024/05/new-editor',
      'A whole new editor | Blog',
    );
    expect(postAround(document.getElementById('v')!)).toBeNull();
    expect(buildPartSave({ kind: 'motion', space: 'refs', capture, shot: null, part: document.getElementById('player') }).save.source.url).toBe('https://blog.example.com/2024/05/new-editor');
    expect(titleFor(document.getElementById('play')!, 'motion')).toBe('A whole new editor');
  });

  it('a link that only has /p/ or /status/ somewhere in its path is not a post’s address', () => {
    page(
      `<article><a href="/docs/status/overview"><time>2h</time></a><div lang="en">Some words about the status page here</div><video id="v"></video></article>`,
      'https://docs.example/home',
      'Docs',
    );
    expect(postAround(document.getElementById('v')!)).toBeNull();
  });
});

describe('a part named like a player’s button, with no video', () => {
  it('keeps its name: an icon or a button is not a video', () => {
    page(
      `<h2>Media icons</h2><ul><li><svg id="gear" aria-label="Settings"></svg></li><li><button id="play" aria-label="Play"><svg></svg></button></li></ul>`,
      'https://lucide.example/icons',
      'Lucide Icons | Lucide',
    );
    expect(titleFor(document.getElementById('gear')!, 'icon')).toBe('Settings');
    expect(titleFor(document.getElementById('play')!, 'section')).toBe('Play');
    expect(titleFor(document.getElementById('play')!, 'icon')).toBe('Play');
    page('<svg id="gear" aria-label="Settings"></svg>', 'https://lucide.example/icons/gear', 'Gear | Lucide');
    expect(titleFor(document.getElementById('gear')!, 'icon')).toBe('Settings');
  });

  it('a Motion save of a button named like a control and no video is never called a video', () => {
    page('<main><h2>Toolbar</h2><button id="gear" aria-label="Settings" class="spin"></button></main>', 'https://ui.example/', 'UI');
    expect(titleFor(document.getElementById('gear')!, 'motion')).toBe('Toolbar');
    page('<button id="gear" aria-label="Settings" class="spin"></button>', 'https://ui.example/', 'UI');
    expect(titleFor(document.getElementById('gear')!, 'motion')).not.toMatch(/^Video from/);
  });
});

describe('more player labels', () => {
  it('knows shortcuts in labels, other languages, remaining time and live', () => {
    for (const label of ['Play (k)', 'Pause (k)', 'Mute (m)', 'Full screen (f)', 'Play keyboard shortcut k', 'Riproduci', 'Pausa', 'Wiedergabe', 'Stummschalten', 'Plein écran', 'Reproducir', 'Schermo intero', '-0:05', 'LIVE']) {
      expect(isMediaControlLabel(label), label).toBe(true);
    }
    for (const label of ['Live music tonight', 'Playground (beta)', 'Pause and think']) {
      expect(isMediaControlLabel(label), label).toBe(false);
    }
  });
});

describe('a video inside a quoted post', () => {
  const quoting = (ownText: string) => `
    <article>
      <a href="/quoter"><span>Quoter Q</span></a>
      <a href="/quoter/status/2"><time datetime="2026-11-28T10:00:00Z">1h</time></a>
      ${ownText ? `<div lang="en" data-testid="tweetText">${ownText}</div>` : ''}
      <div role="link" tabindex="0" id="quote">
        <div data-testid="User-Name"><span>Orig Author</span> <span>@orig</span></div>
        <time datetime="2026-11-27T10:00:00Z">Nov 27</time>
        <div lang="en" data-testid="tweetText">Morphing blob loader in pure CSS</div>
        <div id="player"><video id="v"></video><button id="play" aria-label="Play"></button></div>
      </div>
    </article>`;

  it('is named after the quoted post and never gets the quoting post’s address', () => {
    page(quoting('Look at this one'));
    const post = postAround(document.getElementById('play')!)!;
    expect(post.title).toBe('Orig Author: Morphing blob loader in pure CSS');
    expect(post.permalink).toBeNull();
    expect(titleFor(document.getElementById('play')!, 'motion')).toBe('Orig Author: Morphing blob loader in pure CSS');
  });

  it('a quoting post without words of its own does not take the quoted post’s', () => {
    page(quoting('') + '<div id="other"></div>');
    const outer = postAround(document.querySelector('article > a')!)!;
    expect(outer.text).toBeNull();
    expect(outer.title).toBeNull();
  });
});
