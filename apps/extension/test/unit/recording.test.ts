// Recording an area (extension-popup-area-recording 4): its size, its bitrate,
// the crop inside the tab's frames, and the 30 second stop.

import { COUNTDOWN_FROM, MAX_VIDEO_BYTES, RECORD_SECONDS, clock, cropInFrame, fileType, recordingBitrate, recordingLabel, recordingSize, recordingType, timeIsUp } from '../../src/shared/recording';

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
  it('finds the area in a frame of the tab, at the frame’s own scale, and keeps it inside', () => {
    // A 1280 × 800 window at 2x: frames are 2560 × 1600.
    expect(cropInFrame({ x: 100, y: 50, width: 274, height: 194 }, { width: 2560, height: 1600 }, { width: 1280, height: 800 })).toEqual({ x: 200, y: 100, width: 548, height: 388 });
    // Chrome may send smaller frames: the crop scales with them.
    expect(cropInFrame({ x: 100, y: 50, width: 274, height: 194 }, { width: 1280, height: 800 }, { width: 1280, height: 800 })).toEqual({ x: 100, y: 50, width: 274, height: 194 });
    // Past the window's edge: cut at the frame.
    expect(cropInFrame({ x: 1200, y: 760, width: 200, height: 100 }, { width: 1280, height: 800 }, { width: 1280, height: 800 })).toEqual({ x: 1200, y: 760, width: 80, height: 40 });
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
