// Recording an area (extension-popup-area-recording 4): its size, its bitrate,
// the crop inside the tab's frames, and the 30 second stop.

import { COUNTDOWN_FROM, MAX_VIDEO_BYTES, RECORD_SECONDS, clock, cropInFrame, fileType, recordedRect, recordingBitrate, recordingLabel, recordingSize, recordingType, timeIsUp } from '../../src/shared/recording';

describe('the video size', () => {
  it('is the area at the page density, up to 2x, longest side at most 1600, even each way', () => {
    expect(recordingSize({ width: 274, height: 194 }, 2)).toEqual({ width: 548, height: 388 });
    // A 3x screen still records at 2x.
    expect(recordingSize({ width: 274, height: 194 }, 3)).toEqual({ width: 548, height: 388 });
    // 1x stays 1x.
    expect(recordingSize({ width: 275, height: 195 }, 1)).toEqual({ width: 274, height: 194 });
    // Big areas are fitted to 1600 on the longest side, keeping the shape.
    const big = recordingSize({ width: 1440, height: 900 }, 2);
    expect(big.width).toBe(1600);
    expect(Math.abs(big.width / big.height - 1440 / 900)).toBeLessThan(0.01);
    expect(big.height % 2).toBe(0);
    const tall = recordingSize({ width: 400, height: 2400 }, 2);
    expect(tall.height).toBe(1600);
  });
});

describe('the size cap', () => {
  it('keeps the full 30 seconds under 20 MB by lowering the bitrate, never the length', () => {
    expect(RECORD_SECONDS).toBe(30);
    expect(MAX_VIDEO_BYTES).toBe(20_000_000);
    const bits = recordingBitrate();
    expect((bits / 8) * RECORD_SECONDS).toBeLessThan(MAX_VIDEO_BYTES);
    expect(bits).toBeGreaterThan(4_000_000);
  });
});

describe('the 30 second stop', () => {
  it('shows the time, counts down the last 5 seconds, and stops at 30', () => {
    expect(clock(3200)).toBe('0:03');
    expect(clock(65_000)).toBe('1:05');
    expect(recordingLabel(3200)).toBe('Recording this area · 0:03');
    expect(COUNTDOWN_FROM).toBe(5);
    expect(recordingLabel(25_000)).toBe('Recording this area · stops in 5');
    expect(recordingLabel(29_100)).toBe('Recording this area · stops in 1');
    expect(timeIsUp(29_999)).toBe(false);
    expect(timeIsUp(30_000)).toBe(true);
  });
});

describe('the crop', () => {
  // A 1280 × 800 window and a 400 × 300 area, as the person chose it.
  const view = { width: 1280, height: 800 };
  const at = (y: number) => ({ x: 100, y, width: 400, height: 300 });

  it('draws the whole area on the whole video while it is all in the window', () => {
    // At 2x: frames are 2560 × 1600 and the video 800 × 600.
    expect(cropInFrame(at(50), { width: 2560, height: 1600 }, view, { width: 800, height: 600 })).toEqual({ source: { x: 200, y: 100, width: 800, height: 600 }, dest: { x: 0, y: 0, width: 800, height: 600 } });
    // At 1x.
    expect(cropInFrame(at(50), { width: 1280, height: 800 }, view, { width: 400, height: 300 })).toEqual({ source: { x: 100, y: 50, width: 400, height: 300 }, dest: { x: 0, y: 0, width: 400, height: 300 } });
    // Chrome may send smaller frames than the window at 2x: the source scales with them, the video does not.
    expect(cropInFrame(at(50), { width: 1280, height: 800 }, view, { width: 800, height: 600 })).toEqual({ source: { x: 100, y: 50, width: 400, height: 300 }, dest: { x: 0, y: 0, width: 800, height: 600 } });
  });

  it('draws only the part still in the window, at its own place and scale, when the area is partly above', () => {
    // Scrolled 100 px past the top: the bottom 200 rows show, in the bottom of the video, not stretched.
    expect(cropInFrame(at(-100), { width: 2560, height: 1600 }, view, { width: 800, height: 600 })).toEqual({ source: { x: 200, y: 0, width: 800, height: 400 }, dest: { x: 0, y: 200, width: 800, height: 400 } });
    expect(cropInFrame(at(-100), { width: 1280, height: 800 }, view, { width: 400, height: 300 })).toEqual({ source: { x: 100, y: 0, width: 400, height: 200 }, dest: { x: 0, y: 100, width: 400, height: 200 } });
  });

  it('draws only the part still in the window when the area is partly below', () => {
    // 200 px below the bottom: the top 100 rows show, in the top of the video.
    expect(cropInFrame(at(700), { width: 2560, height: 1600 }, view, { width: 800, height: 600 })).toEqual({ source: { x: 200, y: 1400, width: 800, height: 200 }, dest: { x: 0, y: 0, width: 800, height: 200 } });
    expect(cropInFrame(at(700), { width: 1280, height: 800 }, view, { width: 400, height: 300 })).toEqual({ source: { x: 100, y: 700, width: 400, height: 100 }, dest: { x: 0, y: 0, width: 400, height: 100 } });
    // And past the right edge: only the columns in the window, on the left of the video.
    expect(cropInFrame({ x: 1080, y: 50, width: 400, height: 300 }, { width: 1280, height: 800 }, view, { width: 400, height: 300 })).toEqual({ source: { x: 1080, y: 50, width: 200, height: 300 }, dest: { x: 0, y: 0, width: 200, height: 300 } });
  });

  it('draws nothing when none of the area is in the window, above or below', () => {
    for (const frame of [{ width: 2560, height: 1600 }, { width: 1280, height: 800 }]) {
      expect(cropInFrame(at(-300), frame, view, { width: 800, height: 600 })).toBeNull();
      expect(cropInFrame(at(-900), frame, view, { width: 800, height: 600 })).toBeNull();
      expect(cropInFrame(at(800), frame, view, { width: 800, height: 600 })).toBeNull();
      expect(cropInFrame(at(1500), frame, view, { width: 800, height: 600 })).toBeNull();
    }
  });
});

describe('what is recorded', () => {
  const view = { width: 1280, height: 800 };

  it('is the area when it is all in the window', () => {
    expect(recordedRect({ x: 100, y: 120, width: 400, height: 300 }, view)).toEqual({ x: 100, y: 120, width: 400, height: 300 });
  });

  it('is the part of the area the window shows when the area is bigger than the window', () => {
    // An 800 × 2000 part, scrolled to its top: the window shows 800 × 800 of it.
    const recorded = recordedRect({ x: 240, y: 0, width: 800, height: 2000 }, view)!;
    expect(recorded).toEqual({ x: 240, y: 0, width: 800, height: 800 });
    // So the video is that rectangle at 2x, not the whole part squeezed.
    expect(recordingSize(recorded, 2)).toEqual({ width: 1600, height: 1600 });
    expect(recordingSize(recorded, 1)).toEqual({ width: 800, height: 800 });
    // Wider and taller than the window, scrolled into the middle of it.
    expect(recordedRect({ x: -200, y: -500, width: 1800, height: 2000 }, view)).toEqual({ x: 0, y: 0, width: 1280, height: 800 });
    // Whole CSS pixels, as the label and the save show them.
    expect(recordedRect({ x: 10.4, y: -0.5, width: 300.2, height: 900 }, view)).toEqual({ x: 10, y: 0, width: 301, height: 800 });
  });

  it('is nothing when the area is not in the window', () => {
    expect(recordedRect({ x: 100, y: 900, width: 400, height: 300 }, view)).toBeNull();
  });
});

describe('the format', () => {
  it('records MP4 first, which the Mac plays, then WebM', () => {
    expect(recordingType(() => true)).toBe('video/mp4;codecs=avc1.42E01F');
    expect(recordingType((t) => t.startsWith('video/webm'))).toBe('video/webm;codecs=vp9');
    expect(recordingType(() => false)).toBeNull();
    expect(fileType('video/mp4;codecs=avc1.42E01F')).toBe('video/mp4');
  });
});
