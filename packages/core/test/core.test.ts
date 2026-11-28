// Unit tests for the shared core. They run from apps/extension (npm test)
// with Vitest globals, so this package needs no node_modules of its own.

import {
  aggregateFonts,
  appLink,
  createSpaceRequest,
  isAppLink,
  parseCreateSpaceReply,
  parseOpenReply,
  validSpaceName,
  buildPalette,
  cleanTitle,
  sourceDomain,
  scrubUrl,
  secretValue,
  colourDistance,
  copyForAI,
  createSave,
  decodeTime,
  describeUsage,
  domainOf,
  isUlid,
  isValidSave,
  luminance,
  nameColour,
  parseColour,
  parseListSpacesReply,
  parsePingReply,
  fitFiles,
  validFontName,
  decodedBytes,
  versionMismatch,
  parseSaveReply,
  parseWeight,
  primaryFamily,
  requestBytes,
  saveFolderName,
  saveRequest,
  slugify,
  spaceFolderName,
  splitFontFamily,
  toHex,
  ulid,
  validateSave,
  describeHostError,
  HOST_ERROR_CODES,
} from '../src/index';

describe('ulid', () => {
  it('makes 26 character ids that sort by time', () => {
    const a = ulid(1_700_000_000_000);
    const b = ulid(1_700_000_000_001);
    expect(a).toHaveLength(26);
    expect(isUlid(a)).toBe(true);
    expect(a < b).toBe(true);
    expect(decodeTime(a)).toBe(1_700_000_000_000);
  });

  it('uses the random source it is given', () => {
    const zeros = (n: number) => new Uint8Array(n);
    expect(ulid(0, zeros)).toBe('0'.repeat(26));
  });

  it('rejects times out of range', () => {
    expect(() => ulid(-1)).toThrow(RangeError);
    expect(() => ulid(2 ** 48)).toThrow(RangeError);
  });

  it('never repeats in a burst', () => {
    const ids = new Set(Array.from({ length: 2000 }, () => ulid(5)));
    expect(ids.size).toBe(2000);
  });
});

describe('folders', () => {
  // The same names as FolderNames.swift in the Mac app.
  it('slugifies titles like the Mac app', () => {
    expect(slugify('Linear hero: Plan & build')).toBe('linear-hero-plan-build');
    expect(slugify('Brand, DesignCheer')).toBe('brand-designcheer');
    expect(slugify('Café Über')).toBe('cafe-uber');
    expect(slugify('Café Crème Brûlée')).toBe('cafe-creme-brulee');
    expect(slugify('   ---   ')).toBe('');
  });

  it('cuts long slugs at the limit with no hyphen at the end', () => {
    const slug = slugify('one two three four five six seven eight nine ten eleven twelve');
    expect(slug).toBe('one-two-three-four-five-six-seven-eight-nine-ten');
    expect(slugify('abcdefghij '.repeat(6))).toBe('abcdefghij-abcdefghij-abcdefghij-abcdefghij-abcd');
  });

  it('names save folders by date, slug and the whole id in upper case', () => {
    const name = saveFolderName({ title: 'Linear hero', id: '01JD8ZQ4X8ABCDEFGHJKMNPQRS', createdAt: new Date(2026, 10, 13, 9) });
    expect(name).toBe('2026-11-13-linear-hero-01JD8ZQ4X8ABCDEFGHJKMNPQRS');
  });

  it('falls back when the title has no letters', () => {
    expect(saveFolderName({ title: '✨', id: '01JD8ZQ4X8ABCDEFGHJKMNPQRS', createdAt: new Date(2026, 0, 2) })).toBe('2026-01-02-save-01JD8ZQ4X8ABCDEFGHJKMNPQRS');
    expect(spaceFolderName('Brand moodboard')).toBe('brand-moodboard');
    expect(spaceFolderName('!!!')).toBe('space');
  });
});

describe('colour', () => {
  it('parses the forms getComputedStyle returns', () => {
    expect(toHex(parseColour('rgb(10, 20, 30)')!)).toBe('#0A141E');
    expect(parseColour('rgba(0, 0, 0, 0.5)')!.a).toBe(0.5);
    expect(toHex(parseColour('rgb(255 128 0 / 50%)')!)).toBe('#FF8000');
    expect(toHex(parseColour('#abc')!)).toBe('#AABBCC');
    expect(toHex(parseColour('color(srgb 1 0 0)')!)).toBe('#FF0000');
    expect(toHex(parseColour('hsl(240 100% 50%)')!)).toBe('#0000FF');
    expect(parseColour('transparent')!.a).toBe(0);
    expect(parseColour('currentcolor')).toBeUndefined();
    expect(parseColour('nonsense')).toBeUndefined();
  });

  it('converts oklch and lab close to the sRGB value', () => {
    // oklch(62.8% 0.2577 29.23) is pure red in the CSS spec examples.
    const red = parseColour('oklch(62.8% 0.2577 29.23)')!;
    expect(colourDistance(red, { r: 255, g: 0, b: 0 })).toBeLessThan(8);
    const white = parseColour('lab(100 0 0)')!;
    expect(toHex(white)).toBe('#FFFFFF');
  });

  it('measures luminance like WCAG', () => {
    expect(luminance({ r: 255, g: 255, b: 255 })).toBeCloseTo(1, 5);
    expect(luminance({ r: 0, g: 0, b: 0 })).toBe(0);
  });

  it('names colours in plain words', () => {
    expect(nameColour('#000000')).toBe('Black');
    expect(nameColour('#FFFFFF')).toBe('White');
    expect(nameColour('#5E6AD2')).toBe('Blue');
    expect(nameColour('#0A3D1A')).toBe('Dark green');
  });

  it('builds a palette that merges near colours and ranks by area', () => {
    const palette = buildPalette([
      { value: 'rgb(255, 255, 255)', role: 'background', weight: 1000 },
      { value: 'rgb(254, 254, 254)', role: 'background', weight: 500 },
      { value: 'rgb(10, 10, 10)', role: 'text', weight: 300 },
      { value: 'rgba(0, 0, 0, 0)', role: 'background', weight: 9999 },
      { value: 'rgb(94, 106, 210)', role: 'accent', weight: 200 },
    ]);
    expect(palette.map((p) => p.hex)).toEqual(['#FFFFFF', '#0A0A0A', '#5E6AD2']);
    expect(palette[0]!.role).toBe('background');
    expect(palette.reduce((s, p) => s + p.coverage, 0)).toBeCloseTo(1, 2);
  });
});

describe('fonts', () => {
  it('splits a font stack and finds the real family', () => {
    expect(splitFontFamily('"Inter Display", Inter, system-ui, sans-serif')).toEqual(['Inter Display', 'Inter', 'system-ui', 'sans-serif']);
    expect(primaryFamily('-apple-system, "SF Pro Text", sans-serif')).toBe('SF Pro Text');
    expect(primaryFamily('monospace')).toBe('monospace');
  });

  it('reads weights', () => {
    expect(parseWeight('normal')).toBe(400);
    expect(parseWeight('bold')).toBe(700);
    expect(parseWeight('650')).toBe(650);
  });

  it('describes usage in words', () => {
    expect(describeUsage(['body', 'headings'])).toBe('Headings and body');
    expect(describeUsage(['ui', 'body', 'code'])).toBe('Body, buttons and links and code');
  });

  it('aggregates samples by family, most used first', () => {
    const fonts = aggregateFonts([
      { family: 'Inter, sans-serif', weight: '400', size: 16, tag: 'p', chars: 500 },
      { family: 'Inter, sans-serif', weight: '600', size: 40, tag: 'h1', chars: 30 },
      { family: '"JetBrains Mono", monospace', weight: '400', size: 14, tag: 'code', chars: 80 },
    ]);
    expect(fonts.map((f) => f.family)).toEqual(['Inter', 'JetBrains Mono']);
    expect(fonts[0]!.weights).toEqual([400, 600]);
    expect(fonts[0]!.usage).toBe('Headings and body');
    expect(fonts[1]!.usage).toBe('Code');
  });
});

describe('save', () => {
  const now = new Date('2026-11-13T10:00:00.000Z');

  it('creates a valid save', () => {
    const save = createSave({
      kind: 'section',
      title: '  Linear   hero ',
      url: 'https://www.linear.app/features',
      pageTitle: 'Linear  Features',
      space: 'inspiration',
      now,
      files: { screenshot: 'screenshot.png', html: undefined },
      box: { width: 1200.4, height: 640.6 },
      colours: [{ hex: '#5e6ad2', coverage: 1.4 }],
      fonts: [{ family: 'Inter', weights: [400.2, 600] }],
    });
    expect(save.title).toBe('Linear hero');
    expect(save.source).toEqual({ url: 'https://www.linear.app/features', domain: 'linear.app', pageTitle: 'Linear Features' });
    expect(save.files).toEqual({ screenshot: 'screenshot.png' });
    expect(save.box).toEqual({ width: 1200, height: 641 });
    expect(save.colours).toEqual([{ hex: '#5E6AD2', coverage: 1 }]);
    expect(save.fonts).toEqual([{ family: 'Inter', weights: [400, 600] }]);
    expect(save.createdAt).toBe('2026-11-13T10:00:00.000Z');
    expect(isUlid(save.id)).toBe(true);
    expect(validateSave(save)).toEqual([]);
  });

  it('keeps where a part was on screenshot.png, in whole CSS pixels', () => {
    const placed = { x: -12.4, y: 140.6, width: 640.2, height: 420.5, scrollX: 0, scrollY: 1840.3, viewportWidth: 1440, viewportHeight: 900 };
    const save = createSave({ kind: 'section', title: 'x', url: 'https://x.com', space: 'a', now, box: placed });
    expect(save.box).toEqual({ width: 640, height: 421, x: -12, y: 141, scrollX: 0, scrollY: 1840, viewportWidth: 1440, viewportHeight: 900 });
    expect(validateSave(save)).toEqual([]);
    // Half a placement is no placement: the app could not outline it.
    const partial = createSave({ kind: 'section', title: 'x', url: 'https://x.com', space: 'a', now, box: { width: 10, height: 10, x: 5, y: 5 } });
    expect(partial.box).toEqual({ width: 10, height: 10 });
    expect(validateSave({ ...save, box: { ...save.box, x: '12' } })).toEqual([{ path: 'box.x', message: 'must be a number' }]);
  });

  it('cleans long titles to the schema limit', () => {
    const long = 'word '.repeat(80);
    const t = cleanTitle(long);
    expect([...t].length).toBeLessThanOrEqual(200);
    expect(t.endsWith('…')).toBe(true);
    expect(cleanTitle('   ', 'Fallback')).toBe('Fallback');
  });

  it('never cuts an emoji in half', () => {
    const lone = /[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]/;
    // 150 emoji are 300 UTF 16 units but only 150 characters: kept whole.
    const emoji = '😀'.repeat(150);
    expect(cleanTitle(emoji)).toBe(emoji);
    for (const title of ['😀'.repeat(250), `a${'😀'.repeat(250)}`, '👩‍👩‍👧‍👦'.repeat(80), '🇮🇹'.repeat(150)]) {
      const t = cleanTitle(title);
      expect(lone.test(t), title.slice(0, 4)).toBe(false);
      expect([...t].length).toBeLessThanOrEqual(200);
      expect(t.endsWith('…')).toBe(true);
      // What the Mac app reads: strict JSON with no lone surrogate escapes.
      expect(JSON.stringify(t)).not.toMatch(/\\ud[89ab]/i);
    }
    // Whole family emoji only: each one is 7 code points.
    expect(cleanTitle('👩‍👩‍👧‍👦'.repeat(80)).replace('…', '')).toMatch(/^(👩‍👩‍👧‍👦)+$/u);
  });

  it('gives file pages the domain This Mac, never an empty one', () => {
    const save = createSave({ kind: 'section', title: 'Local', url: 'file:///Users/me/page.html', space: 'a', now: new Date(0) });
    expect(save.source.domain).toBe('This Mac');
    expect(validateSave(save)).toEqual([]);
    expect(sourceDomain('https://www.stripe.com/x')).toBe('stripe.com');
    expect(validateSave({ ...save, source: { ...save.source, domain: '' } })).toEqual([{ path: 'source.domain', message: 'must not be empty' }]);
  });

  it('saves links without tokens, signatures or OAuth fragments', () => {
    const save = createSave({ kind: 'link', title: 'x', url: 'https://app.example.com/login?code=abc&state=1&lang=en#id_token=eyJ', space: 'a', now: new Date(0) });
    expect(save.source.url).toBe('https://app.example.com/login?lang=en');
    expect(scrubUrl('https://example.com/p?keyword=a&codec=b&api_key=c')).toBe('https://example.com/p?keyword=a&codec=b');
    expect(scrubUrl('https://example.com/p?session_id=1')).toBe('https://example.com/p');
    // The usual OAuth, signed URL and login parameters.
    for (const name of ['token', 'access_token', 'id_token', 'code', 'state', 'sig', 'signature', 'key', 'auth', 'session', 'X-Amz-Signature', 'X-Goog-Credential', 'pwd', 'sid', 'ticket', 'hmac', 'nonce', 'email']) {
      expect(scrubUrl(`https://example.com/p?${name}=s3cret&page=2`), name).toBe('https://example.com/p?page=2');
    }
    // Words that only contain one of those stay.
    expect(scrubUrl('https://example.com/p?statement=1&keyword=a&codec=b')).toBe('https://example.com/p?statement=1&keyword=a&codec=b');
    expect(scrubUrl('https://example.com/p#section')).toBe('https://example.com/p#section');
    expect(scrubUrl('file:///Users/me/a.html?token=1')).toBe('file:///Users/me/a.html?token=1');
    expect(scrubUrl('not a url')).toBe('not a url');
    expect(secretValue('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln')).toBe(true);
    expect(secretValue('9fK2mQ7xLp0Zr4Tb8Wc1Vd6N')).toBe(true);
    expect(secretValue('product-card-large-2024')).toBe(false);
    expect(secretValue('open')).toBe(false);
  });

  it('reads domains', () => {
    expect(domainOf('https://www.stripe.com/pricing')).toBe('stripe.com');
    expect(domainOf('not a url')).toBe('');
  });

  it('reports what is wrong with a bad save', () => {
    const errors = validateSave({ schemaVersion: 2, id: 1, kind: 'gif', title: 'x', source: { url: 'nope' }, space: 's', createdAt: 'today', extra: true });
    const paths = errors.map((e) => e.path).sort();
    expect(paths).toEqual(['createdAt', 'extra', 'id', 'kind', 'schemaVersion', 'source.domain', 'source.url'].sort());
    expect(isValidSave(null)).toBe(false);
  });
});

describe('messages', () => {
  it('parses good and bad replies', () => {
    expect(parsePingReply({ ok: true, version: '1' })).toEqual({ ok: true, version: '1' });
    expect(parsePingReply({ ok: true })).toMatchObject({ ok: false, error: { code: 'bad_reply' } });
    // An older app may still send freeSavesLeft. Saving has no limit, so it is ignored.
    expect(parsePingReply({ ok: true, version: '1', freeSavesLeft: 12 })).toEqual({ ok: true, version: '1' });
    expect(parsePingReply({ ok: true, version: '1', freeSavesLeft: 0, kinds: ['section'] })).toEqual({ ok: true, version: '1', kinds: ['section'] });
    expect(parsePingReply('x')).toMatchObject({ ok: false });
    expect(parseSaveReply({ ok: false, error: { code: 'no_space', message: 'gone' } })).toEqual({ ok: false, error: { code: 'no_space', message: 'gone' } });
    expect(parseSaveReply({ ok: false })).toMatchObject({ ok: false, error: { code: 'bad_reply' } });
    expect(parseSaveReply({ ok: true, id: 'a', path: 'spaces/x/y' })).toEqual({ ok: true, id: 'a', path: 'spaces/x/y' });
  });

  it('says which side to update when the contract versions differ', () => {
    expect(versionMismatch('1')).toBeNull();
    expect(versionMismatch('2')).toMatchObject({ ok: false, error: { code: 'update_extension' } });
    expect(versionMismatch('0')).toMatchObject({ ok: false, error: { code: 'update_app' } });
    expect(versionMismatch('x')).toMatchObject({ ok: false, error: { code: 'update_extension' } });
  });

  it('keeps only well formed spaces', () => {
    const reply = parseListSpacesReply({
      ok: true,
      spaces: [{ name: 'A', folder: 'a' }, { name: 3 }, 'x', { name: 'B', folder: 'b', colour: 'pink', count: 4 }, { name: 'C', folder: 'c', colour: 'grey' }],
    });
    // Only the nine accent names; anything else shows as neutral, not as blue.
    expect(reply).toEqual({
      ok: true,
      spaces: [
        { name: 'A', folder: 'a', colour: 'neutral', count: 0 },
        { name: 'B', folder: 'b', colour: 'pink', count: 4 },
        { name: 'C', folder: 'c', colour: 'neutral', count: 0 },
      ],
    });
    expect(parseListSpacesReply({ ok: true, spaces: [] })).toEqual({ ok: true, spaces: [] });
  });

  it('keeps the original image and font files within the contract limits', () => {
    const b64 = (bytes: number) => 'A'.repeat(Math.ceil(bytes / 3) * 4);
    const font = (name: string, bytes = 1000, type = 'font/woff2') => ({ name, data: `data:${type};base64,${b64(bytes)}` });
    expect(validFontName('Inter-SemiBold.woff2')).toBe(true);
    for (const bad of ['../x.woff2', 'a/b.woff', 'a\\b.woff', 'C:a.woff2', 'tab\there.ttf', '.hidden.ttf', 'font.exe', `${'x'.repeat(100)}.otf`, '']) expect(validFontName(bad), bad).toBe(false);
    expect(decodedBytes(`data:image/png;base64,${b64(3000)}`)).toBe(3000);
    const { files, dropped } = fitFiles({
      image: `data:image/png;base64,${b64(1000)}`,
      fonts: [font('A.woff2'), font('a.woff2'), font('../B.woff2'), font('C.ttf', 1000, 'font/woff2'), font('D.woff2', 6_000_000)],
    });
    expect(files.image).toBeDefined();
    expect(files.fonts!.map((f) => f.name)).toEqual(['A.woff2']);
    expect(dropped).toEqual(['fonts/a.woff2', 'fonts/../B.woff2', 'fonts/C.ttf', 'fonts/D.woff2']);
    const many = fitFiles({ fonts: Array.from({ length: 12 }, (_, i) => font(`F${i}.woff2`)) });
    expect(many.files.fonts).toHaveLength(10);
    // Over 50 MB: the screenshot goes first.
    const big = fitFiles({ screenshot: `data:image/png;base64,${b64(30_000_000)}`, image: `data:image/jpeg;base64,${b64(19_000_000)}`, preview: `data:image/webp;base64,${b64(2_000_000)}` });
    expect(big.dropped).toEqual(['screenshot']);
    expect(big.files.image).toBeDefined();
    expect(fitFiles({ image: `data:image/png;base64,${b64(21_000_000)}` }).dropped).toEqual(['image']);
  });

  it('drops empty files from a save request and measures its size', () => {
    const save = createSave({ kind: 'link', title: 'x', url: 'https://x.com', space: 'a', now: new Date(0) });
    const request = saveRequest(save, { html: '', css: 'a{}', preview: undefined });
    expect(request).toEqual({ type: 'save', save, files: { css: 'a{}' } });
    expect(requestBytes(request)).toBe(new TextEncoder().encode(JSON.stringify(request)).length);
  });

  it('keeps a Motion recording in the save request, as files.video', () => {
    const save = createSave({ kind: 'motion', title: 'x', url: 'https://x.com', space: 'a', now: new Date(0) });
    const video = 'data:video/mp4;base64,AAAAGGZ0eXBpc29t';
    expect(saveRequest(save, { preview: 'data:image/webp;base64,AA==', video })).toEqual({ type: 'save', save, files: { preview: 'data:image/webp;base64,AA==', video } });
  });

  it('builds only the three CreativeVault links, and checks space names like the app', () => {
    expect(appLink('library')).toBe('creativevault://open');
    expect(appLink('settings')).toBe('creativevault://settings');
    expect(appLink({ save: '01jd8zq4x8abcdefghjkmnpqrs' })).toBe('creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS');
    expect(appLink({ save: '../../etc' })).toBeNull();
    expect(isAppLink('creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS')).toBe(true);
    expect(isAppLink('creativevault://save/01JD8ZQ4X8ABCDEFGHJKMNPQRS/x')).toBe(false);
    expect(isAppLink('https://creativevault.app')).toBe(false);
    expect(validSpaceName(' Moodboard ')).toBe(true);
    expect(validSpaceName('  ')).toBe(false);
    expect(validSpaceName('😀'.repeat(100))).toBe(true);
    expect(validSpaceName('x'.repeat(101))).toBe(false);
    expect(validSpaceName('a\nb')).toBe(false);
    expect(createSpaceRequest('  Moodboard ')).toEqual({ type: 'createSpace', name: 'Moodboard' });
    const space = { name: 'Moodboard', folder: 'moodboard', colour: 'pink', count: 0 };
    expect(parseCreateSpaceReply({ ok: true, created: false, space })).toEqual({ ok: true, created: false, space });
    expect(parseCreateSpaceReply({ ok: true, space: { ...space, colour: 'mauve' } })).toEqual({ ok: true, created: true, space: { ...space, colour: 'neutral' } });
    expect(parseCreateSpaceReply({ ok: true })).toMatchObject({ ok: false, error: { code: 'bad_reply' } });
    expect(parseOpenReply({ ok: true })).toEqual({ ok: true });
    expect(parseOpenReply({ ok: false, error: { code: 'bad_request', message: 'Unknown message type open.' } })).toMatchObject({ ok: false, error: { code: 'bad_request' } });
  });

  it('has words for every error code', () => {
    expect(HOST_ERROR_CODES).toEqual(['library_missing', 'no_space', 'too_big', 'write_failed', 'bad_request']);
    expect(describeHostError({ code: 'library_missing', message: '' }).title).toBe('Finish setup in the CreativeVault app');
    expect(describeHostError({ code: 'bad_request', message: 'x' }).title).not.toBe(describeHostError({ code: 'other', message: 'x' }).title);
    // A raw message from the system never reaches the user.
    expect(JSON.stringify(describeHostError({ code: 'other', message: 'ENOENT: /Users/me/Library' }))).not.toContain('ENOENT');
    // An older app may still answer trial_ended. Saving has no limit, so it gets the general words.
    expect(describeHostError({ code: 'trial_ended', message: '' })).toEqual(describeHostError({ code: 'other', message: '' }));
    expect(JSON.stringify(describeHostError({ code: 'trial_ended', message: '' }))).not.toMatch(/free saves?|unlock|licen[cs]e|buy|49/i);
    for (const code of [...HOST_ERROR_CODES, 'not_installed', 'not_allowed', 'other_copy', 'disconnected', 'timeout', 'update_app', 'update_extension', 'other']) {
      const words = describeHostError({ code, message: '' });
      expect(words.title.length).toBeGreaterThan(5);
      expect(words.detail.length).toBeGreaterThan(5);
      // House style: no dashes used as punctuation in user facing text.
      expect(`${words.title} ${words.detail}`).not.toMatch(/\s[-–—]\s/);
      // The voice: never "we", curly apostrophes, CreativeVault by name rather than "the app did".
      expect(`${words.title} ${words.detail}`).not.toMatch(/\bwe\b|'|\bthe app (did|could)/i);
    }
  });
});

describe('copy for AI', () => {
  it('follows the format in docs/spec.md', () => {
    const save = createSave({
      kind: 'section',
      title: 'Linear hero',
      url: 'https://linear.app',
      space: 'inspiration',
      now: new Date(0),
      files: { screenshot: 'screenshot.png' },
      fonts: [{ family: 'Inter', weights: [600, 400] }],
      colours: [{ hex: '#0A0A0A' }, { hex: '#5E6AD2' }],
    });
    const md = copyForAI(save, { html: '<section class="hero">…</section>' });
    expect(md).toBe(
      [
        '## Linear hero (section)',
        'Source: https://linear.app',
        'Fonts: Inter 600, Inter 400',
        'Colours: #0A0A0A, #5E6AD2',
        '```html',
        '<section class="hero">…</section>',
        '```',
        'Screenshot: attached',
        '',
      ].join('\n'),
    );
  });

  it('uses a longer fence when the code has backticks', () => {
    const save = createSave({ kind: 'section', title: 'x', url: 'https://x.com', space: 'a', now: new Date(0) });
    const md = copyForAI(save, { css: 'a::after { content: "````" }' });
    expect(md).toContain('`````css');
  });
});
