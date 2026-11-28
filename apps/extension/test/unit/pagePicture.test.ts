// Which picture a link, post or video save shows, and which kind it is.

import { linkKind, pictureCandidates, youTubeId } from '../../src/shared/pagePicture';

describe('page picture', () => {
  it('finds YouTube ids in every kind of address', () => {
    expect(youTubeId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10')).toBe('dQw4w9WgXcQ');
    expect(youTubeId('https://youtu.be/dQw4w9WgXcQ')).toBe('dQw4w9WgXcQ');
    expect(youTubeId('https://m.youtube.com/shorts/abcDEF12345')).toBe('abcDEF12345');
    expect(youTubeId('https://www.youtube.com/feed/trending')).toBeNull();
  });

  it('tells videos and posts from plain links', () => {
    expect(linkKind('https://www.youtube.com/watch?v=dQw4w9WgXcQ')).toBe('video');
    expect(linkKind('https://vimeo.com/76979871')).toBe('video');
    expect(linkKind('https://www.tiktok.com/@a/video/123')).toBe('video');
    expect(linkKind('https://www.instagram.com/p/Cx1/')).toBe('post');
    expect(linkKind('https://x.com/someone/status/1790000000000000000')).toBe('post');
    expect(linkKind('https://www.pinterest.com/pin/123/')).toBe('post');
    expect(linkKind('https://dribbble.com/shots/123456-Hero')).toBe('post');
    expect(linkKind('https://www.behance.net/gallery/123/Brand')).toBe('post');
    expect(linkKind('https://example.com/watch', [{ key: 'og:type', content: 'video.other' }])).toBe('video');
    expect(linkKind('https://linear.app/')).toBe('link');
    expect(linkKind('https://dribbble.com/shots/popular')).toBe('link');
  });

  it('tries the YouTube thumbnails first, maxres then hq', () => {
    expect(pictureCandidates('https://www.youtube.com/watch?v=dQw4w9WgXcQ', [{ key: 'og:image', content: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg' }])).toEqual([
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg',
    ]);
  });

  it('puts the largest og:image first, then the others, then twitter:image', () => {
    const metas = [
      { key: 'og:image', content: '/small.png' },
      { key: 'og:image:width', content: '600' },
      { key: 'og:image:height', content: '315' },
      { key: 'og:image', content: 'https://cdn.example.com/large.png' },
      { key: 'og:image:secure_url', content: 'https://cdn.example.com/large.png' },
      { key: 'og:image:width', content: '2400' },
      { key: 'og:image:height', content: '1260' },
      { key: 'og:image', content: '/no-size.png' },
      { key: 'twitter:image', content: '/twitter.png' },
      { key: 'twitter:image', content: 'javascript:alert(1)' },
    ];
    expect(pictureCandidates('https://example.com/post', metas)).toEqual([
      'https://cdn.example.com/large.png',
      'https://example.com/small.png',
      'https://example.com/no-size.png',
      'https://example.com/twitter.png',
    ]);
    expect(pictureCandidates('https://example.com/', [])).toEqual([]);
  });
});

describe('a post’s video cover', () => {
  it('comes after the pictures the page names for sharing, and is enough when it names none', () => {
    const cover = 'https://pbs.example.com/thumb/cover.jpg';
    expect(pictureCandidates('https://x.com/a/status/1', [], [cover])).toEqual([cover]);
    expect(pictureCandidates('https://x.com/a/status/1', [{ key: 'og:image', content: 'https://x.example/og.png' }], [cover])).toEqual(['https://x.example/og.png', cover]);
    expect(pictureCandidates('https://x.com/a/status/1', [], ['blob:https://x.com/123', 'data:image/png;base64,AA'])).toEqual([]);
  });
});
