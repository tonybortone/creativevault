// A Motion save's picture is a frame of its own recording: the first frame
// written into the video that is not blank (a page still painting, a player
// still black), never a screenshot taken after Save to, when the page may
// have scrolled or the player changed.

import { PosterChoice, nearSolid } from '../../src/shared/recording';
import { recordingShot } from '../../src/content/saves';

/** A small RGBA picture: every pixel `base`, with a square of `square` in the middle when given. */
const picture = (base: number, square?: number, size = 32) => {
  const data = new Uint8ClampedArray(size * size * 4);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const inside = square !== undefined && x >= size / 4 && x < (3 * size) / 4 && y >= size / 4 && y < (3 * size) / 4;
      const v = inside ? square : base;
      data.set([v, v, v, 255], (y * size + x) * 4);
    }
  }
  return data;
};

/** Noise of a few levels around `base`: a black frame from a video encoder. */
const noisy = (base: number, size = 32) => {
  const data = picture(base, undefined, size);
  for (let i = 0; i < data.length; i += 4) {
    const n = (i / 4) % 3;
    data[i] = data[i + 1] = data[i + 2] = base + n;
  }
  return data;
};

describe('a blank frame', () => {
  it('is one colour, give or take an encoder’s noise', () => {
    expect(nearSolid(picture(0))).toBe(true);
    expect(nearSolid(picture(255))).toBe(true);
    expect(nearSolid(noisy(12))).toBe(true);
  });

  it('is not a frame that shows something', () => {
    expect(nearSolid(picture(0, 255))).toBe(false);
    expect(nearSolid(picture(240, 30))).toBe(false);
  });
});

describe('the poster of a recording', () => {
  it('is the first frame, when it shows something', () => {
    const choice = new PosterChoice();
    expect(choice.offer(picture(10, 200))).toBe(true);
    expect(choice.done).toBe(true);
    expect(choice.offer(picture(10, 90))).toBe(false);
  });

  it('skips blank frames at the start for the first that is not', () => {
    const choice = new PosterChoice();
    // The first frame is kept meanwhile, so there is always a poster.
    expect(choice.offer(picture(0))).toBe(true);
    expect(choice.done).toBe(false);
    expect(choice.offer(noisy(0))).toBe(false);
    expect(choice.offer(picture(0, 255))).toBe(true);
    expect(choice.done).toBe(true);
    expect(choice.offer(picture(0, 128))).toBe(false);
  });

  it('keeps the first frame when every frame is blank', () => {
    const choice = new PosterChoice();
    expect(choice.offer(picture(255))).toBe(true);
    for (let i = 0; i < 60; i++) expect(choice.offer(picture(255))).toBe(false);
    expect(choice.taken).toBe(true);
  });
});

describe('a Motion save’s pictures', () => {
  it('are the recording’s own frame, with the recorded rectangle as the whole of screenshot.png', () => {
    const poster = { preview: 'data:image/webp;base64,UE9TVEVS', screenshot: 'data:image/png;base64,UE5H', bytes: 9, width: 1036, height: 584 };
    const shot = recordingShot(poster, { x: 628.4, y: 3998, width: 518, height: 292 });
    expect(shot).toEqual({
      ok: true,
      preview: poster.preview,
      screenshot: poster.screenshot,
      bytes: 9,
      width: 1036,
      height: 584,
      box: { x: 0, y: 0, width: 518, height: 292, scrollX: 628, scrollY: 3998, viewportWidth: 518, viewportHeight: 292 },
    });
  });

  it('are nothing of their own when the recorder kept no frame', () => {
    expect(recordingShot(undefined, { x: 0, y: 0, width: 10, height: 10 })).toBeNull();
  });
});
