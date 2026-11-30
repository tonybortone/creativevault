// Recording an area (extension-popup-area-recording 4): its size, its bitrate,
// the crop inside the tab's frames, and the 30 second stop.

import {
  AreaPainter,
  COUNTDOWN_FROM,
  FIRST_FRAME_MS,
  CROP_LAG_MS,
  HELD_START_MS,
  HOLD_BEFORE_MS,
  MAX_VIDEO_BYTES,
  OUTPUT_DELAY_MS,
  RECORD_SECONDS,
  VIDEO_FPS,
  VideoOutput,
  clock,
  firstWithin,
  BLACK_PICTURE,
  DARK_LEVEL,
  LIT_LEVEL,
  allDark,
  endReason,
  nextFormat,
  inVisualViewport,
  colourEdges,
  coverInVideo,
  edgeStrip,
  fixEdgeColour,
  cropInFrame,
  fileType,
  recordedRect,
  recordingBitrate,
  recordingLabel,
  recordingSize,
  recordingTypes,
  timeIsUp,
} from '../../src/shared/recording';
import type { Rect } from '../../src/shared/messages';
import { LABEL_ROOM } from '../../src/content/ui/areaFrame';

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

  it('fits the window in a frame of another shape, centred, with one scale for both ways', () => {
    // A frame with 50 rows of padding above and below the window's 2560 × 1600.
    expect(cropInFrame(at(50), { width: 2560, height: 1700 }, view, { width: 800, height: 600 })).toEqual({ source: { x: 200, y: 150, width: 800, height: 600 }, dest: { x: 0, y: 0, width: 800, height: 600 } });
    // And 40 columns each side.
    expect(cropInFrame(at(50), { width: 1360, height: 800 }, view, { width: 400, height: 300 })).toEqual({ source: { x: 140, y: 50, width: 400, height: 300 }, dest: { x: 0, y: 0, width: 400, height: 300 } });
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

  // The red label needs 42 px above or below the rectangle, and the Motion
  // bar the 88 px band at the bottom or the top of the window, so that neither
  // is in the video.
  const room = { label: LABEL_ROOM, bar: 88 };

  it('the label’s room is the one the frame leaves it', () => expect(LABEL_ROOM).toBe(42));

  it('stays the area when the label and the bar fit outside it', () => {
    for (const area of [
      { x: 100, y: 120, width: 400, height: 300 }, // label above, bar below
      { x: 100, y: 10, width: 400, height: 300 }, // label below
      { x: 100, y: 380, width: 400, height: 400 }, // bar at the top
    ]) expect(recordedRect(area, view, room)).toEqual(area);
  });

  it('leaves room for the label above it and the bar below it when the window cuts it', () => {
    // The 800 × 2000 part scrolled to its top: rows 42 to 712 of the window.
    const recorded = recordedRect({ x: 240, y: 0, width: 800, height: 2000 }, view, room)!;
    expect(recorded).toEqual({ x: 240, y: 42, width: 800, height: 670 });
    expect(recordingSize(recorded, 2)).toEqual({ width: 1600, height: 1340 });
    // Wider and taller than the window: every column the window shows stays.
    expect(recordedRect({ x: -200, y: -500, width: 1800, height: 2000 }, view, room)).toEqual({ x: 0, y: 42, width: 1280, height: 670 });
    // In the window, but with no room left outside it.
    expect(recordedRect({ x: 100, y: 20, width: 400, height: 770 }, view, room)).toEqual({ x: 100, y: 42, width: 400, height: 670 });
  });

  it('is nothing when the window has no room for it', () => {
    expect(recordedRect({ x: 0, y: 0, width: 400, height: 2000 }, { width: 1280, height: 120 }, room)).toBeNull();
  });
});

describe('what stays in the video when the crop trails the page', () => {
  // At 1x: a 1280 × 800 window and a 400 × 300 area at page rows 100 to 399.
  // Each row of the video remembers the page row drawn into it, so a row is
  // right when it shows row 100 plus its own number, and blank (null) when
  // nothing right was ever drawn there. Frames come every 33 ms.
  const view = { width: 1280, height: 800 };
  const video = { width: 400, height: 300 };
  const area = (scrollY: number): Rect => ({ x: 100, y: 100 - scrollY, width: 400, height: 300 });

  function recorder() {
    let picture: (number | null)[] = new Array(300).fill(null);
    let spare = [...picture];
    let trusted = [...picture];
    const painter = new AreaPainter(
      {
        hold: () => (spare = [...picture]),
        trust: () => ([trusted, spare] = [spare, trusted]),
        restore: (keep) => (picture = picture.map((page, row) => (keep && row >= keep.y && row < keep.y + keep.height ? page : trusted[row]!))),
      },
      view,
      video,
    );
    let now = 0;
    /** A frame of the page scrolled to `scrollY`, cut with `crop`, which may still be the one before. */
    const frame = (scrollY: number, crop: Rect, count = 1) => {
      for (let i = 0; i < count; i++) {
        now += 33;
        painter.frame(now, crop, view, (source, dest) => {
          for (let row = dest.y; row < dest.y + dest.height; row++) picture[row] = scrollY + source.y + Math.floor(((row - dest.y) * source.height) / dest.height);
        });
      }
    };
    const wrong = () => picture.flatMap((page, row) => (page === null || page === 100 + row ? [] : [`row ${row} shows page row ${page}`]));
    return { frame, wrong, picture: () => picture };
  }

  it('does not keep a frame of the page at its new place cut at the old one', () => {
    const r = recorder();
    r.frame(0, area(0), 15);
    // The page scrolls 250 px; one frame comes before the crop follows.
    r.frame(250, area(0));
    r.frame(250, area(250), 15);
    expect(r.wrong()).toEqual([]);
    // The rows that left the window keep their last right picture.
    expect(r.picture().slice(0, 150).every((page) => page !== null)).toBe(true);
  });

  it('keeps the last right picture when all of the area leaves the window', () => {
    const r = recorder();
    r.frame(0, area(0), 15);
    r.frame(1000, area(0), 2);
    r.frame(1000, area(1000), 15);
    expect(r.wrong()).toEqual([]);
    expect(r.picture().every((page) => page !== null)).toBe(true);
    // And when it comes back from below, past the bottom of the window.
    r.frame(-600, area(1000), 2);
    r.frame(-600, area(-600), 15);
    expect(r.wrong()).toEqual([]);
  });

  it('stays right through a long scroll where every crop comes a frame late', () => {
    const r = recorder();
    r.frame(0, area(0), 15);
    for (let y = 20; y <= 400; y += 20) {
      r.frame(y, area(y - 20));
      r.frame(y, area(y));
    }
    r.frame(400, area(400), 15);
    expect(r.wrong()).toEqual([]);
    for (let y = 380; y >= -500; y -= 40) r.frame(y, area(y + 40));
    r.frame(-500, area(-500), 15);
    expect(r.wrong()).toEqual([]);
  });

  it('leaves blank, never the page around the area, what left the window before any frame was known right', () => {
    const r = recorder();
    r.frame(0, area(0));
    r.frame(250, area(0));
    r.frame(250, area(250), 15);
    expect(r.wrong()).toEqual([]);
  });
});

describe('a window that changes under the recording', () => {
  const video = { width: 400, height: 300 };
  const area: Rect = { x: 100, y: 100, width: 400, height: 300 };

  it('crops with the window as it is now, after a resize or a zoom, and holds only while it changes', () => {
    const drawn: Rect[] = [];
    const painter = new AreaPainter({ hold: () => undefined, trust: () => undefined, restore: () => undefined }, { width: 1280, height: 800 }, video);
    painter.frame(0, area, { width: 1280, height: 800 }, (source) => drawn.push(source));
    // The window is 100 px shorter now (a bar the browser shows over the tab), and the frames with it.
    painter.setView({ width: 1280, height: 700 }, 33);
    painter.frame(66, area, { width: 1280, height: 700 }, (source) => drawn.push(source));
    expect(drawn.at(-1)).toEqual({ x: 100, y: 100, width: 400, height: 300 });
    // Held a moment around the change, never for good.
    expect(painter.held(66)).toBe(true);
    for (let t = 99; t < 1000; t += 33) painter.frame(t, area, { width: 1280, height: 700 }, () => undefined);
    expect(painter.held(990)).toBe(false);
  });

  it('maps the area into a pinch zoomed window: what the screen shows, moved and scaled', () => {
    // Zoomed to 1.5 and panned 200 × 100 CSS pixels into the page.
    expect(inVisualViewport(area, { offsetLeft: 0, offsetTop: 0, scale: 1 })).toEqual(area);
    expect(inVisualViewport(area, { offsetLeft: 20, offsetTop: 10, scale: 1.5 })).toEqual({ x: 120, y: 135, width: 600, height: 450 });
  });
});

describe('what our UI covers of the area', () => {
  // At 1x, as above: each row of the video remembers the page row drawn into
  // it. Our bar sits over the window's rows 300 to 339 and stays there.
  const view = { width: 1280, height: 800 };
  const video = { width: 400, height: 300 };
  const area = (scrollY: number): Rect => ({ x: 100, y: 100 - scrollY, width: 400, height: 300 });
  const BAR = -1;
  const bar: Rect = { x: 0, y: 300, width: 1280, height: 40 };

  function recorder() {
    let picture: number[] = new Array(300).fill(0);
    let spare = [...picture];
    let trusted = [...picture];
    const rows = (r: Rect) => (row: number) => row >= r.y && row < r.y + r.height;
    const painter = new AreaPainter(
      {
        hold: () => (spare = [...picture]),
        trust: () => ([trusted, spare] = [spare, trusted]),
        restore: (keep, holes) => (picture = picture.map((page, row) => ((!keep || rows(keep)(row)) && !holes.some((h) => rows(h)(row)) ? page : trusted[row]!))),
      },
      view,
      video,
    );
    let now = 0;
    /** A frame of the page scrolled to `scrollY`, with our bar over it when `shown`, cut with `crop`; `cover` is what the page says the bar covers. */
    const frame = (scrollY: number, crop: Rect, shown: boolean, cover: Rect[], count = 1) => {
      for (let i = 0; i < count; i++) {
        now += 33;
        painter.frame(
          now,
          crop,
          view,
          (source, dest, holes) => {
            for (let row = dest.y; row < dest.y + dest.height; row++) {
              if (holes.some((h) => row >= h.y && row < h.y + h.height)) continue;
              const windowRow = source.y + Math.floor(((row - dest.y) * source.height) / dest.height);
              picture[row] = shown && windowRow >= bar.y && windowRow < bar.y + bar.height ? BAR : scrollY + windowRow;
            }
          },
          cover,
        );
      }
    };
    return { frame, picture: () => picture, painter, at: () => now };
  }

  it('is never drawn: those rows keep their last right picture, and the rest of the area goes on', () => {
    const r = recorder();
    r.frame(0, area(0), false, [], 15);
    // The page scrolls 50 px down and the bar is over the area's rows 250 to
    // 289 from then on; the page says so a frame late.
    r.frame(50, area(50), true, [], 1);
    r.frame(50, area(50), true, [bar], 30);
    // Never the bar: every row shows its own page row, under the bar as it last was.
    expect(r.picture()).toEqual(Array.from({ length: 300 }, (_, row) => 100 + row));
    // The frames around the change are held.
    expect(r.painter.held(r.at() - 30 * 33)).toBe(true);
    expect(r.painter.held(r.at())).toBe(false);
  });

  it('is in video pixels, the part over the area only, rounded out', () => {
    expect(coverInVideo({ x: 100, y: 100, width: 400, height: 300 }, [{ x: 0, y: 300, width: 1280, height: 40 }], { width: 800, height: 600 })).toEqual([{ x: 0, y: 400, width: 800, height: 80 }]);
    expect(coverInVideo({ x: 100, y: 100, width: 400, height: 300 }, [{ x: 450.5, y: 90, width: 100, height: 20.2 }], { width: 400, height: 300 })).toEqual([{ x: 350, y: 0, width: 50, height: 11 }]);
    expect(coverInVideo({ x: 100, y: 100, width: 400, height: 300 }, [{ x: 0, y: 0, width: 100, height: 800 }], { width: 400, height: 300 })).toEqual([]);
  });
});

describe('the edges of the area', () => {
  // Tab frames keep colour for two rows and two columns of pixels together,
  // and Chrome blends that colour into the next pixels as it draws the frame,
  // so the outermost two pixels of the frame at each edge of the area take
  // some of their colour from the page just outside it, on even rows as on
  // odd ones (live, at 2x: the outer 1 CSS px of every video was 6 to 19
  // percent off, the page's green or white in it). Those two rows or columns
  // take their colour from the two inside them (the recorder keeps their brightness).
  it('take the two rows or columns of the frame inside them, wherever the page goes on past them', () => {
    const frame = { width: 2880, height: 1626 };
    const all = [
      { to: { x: 0, y: 0, width: 800, height: 2 }, from: { x: 0, y: 2, width: 800, height: 2 } },
      { to: { x: 0, y: 598, width: 800, height: 2 }, from: { x: 0, y: 596, width: 800, height: 2 } },
      { to: { x: 0, y: 0, width: 2, height: 600 }, from: { x: 2, y: 0, width: 2, height: 600 } },
      { to: { x: 798, y: 0, width: 2, height: 600 }, from: { x: 796, y: 0, width: 2, height: 600 } },
    ];
    // Even rows and columns, and odd ones alike.
    expect(colourEdges({ x: 600, y: 500, width: 800, height: 600 }, { x: 0, y: 0, width: 800, height: 600 }, frame)).toEqual(all);
    expect(colourEdges({ x: 601, y: 501, width: 800, height: 600 }, { x: 0, y: 0, width: 800, height: 600 }, frame)).toEqual(all);
    // The bottom is cut by the frame, which has nothing past it; so is the left.
    expect(colourEdges({ x: 0, y: 1026, width: 800, height: 600 }, { x: 0, y: 0, width: 800, height: 600 }, frame)).toEqual([all[0], all[3]]);
    // Cut with a margin inside the area, the frame's pixels past the cut are the area's own: none to fix.
    expect(colourEdges({ x: 600, y: 500, width: 800, height: 600 }, { x: 0, y: 0, width: 800, height: 600 }, frame, 2)).toEqual([]);
    // A video at half the frame's scale: two pixels of the frame are one of the video.
    expect(colourEdges({ x: 601, y: 500, width: 800, height: 600 }, { x: 0, y: 0, width: 400, height: 300 }, frame)).toEqual([
      { to: { x: 0, y: 0, width: 400, height: 1 }, from: { x: 0, y: 1, width: 400, height: 1 } },
      { to: { x: 0, y: 299, width: 400, height: 1 }, from: { x: 0, y: 298, width: 400, height: 1 } },
      { to: { x: 0, y: 0, width: 1, height: 300 }, from: { x: 1, y: 0, width: 1, height: 300 } },
      { to: { x: 399, y: 0, width: 1, height: 300 }, from: { x: 398, y: 0, width: 1, height: 300 } },
    ]);
  });
});

describe('the colour of an edge of the area', () => {
  // A strip of the video, 6 wide: the top edge (rows 0 and 1) and the two rows inside it (2 and 3).
  const edge = { to: { x: 10, y: 0, width: 6, height: 2 }, from: { x: 10, y: 2, width: 6, height: 2 } };
  const strip = (rows: Array<[number, number, number]>, cols?: (x: number, y: number) => [number, number, number] | null) => {
    const r = edgeStrip(edge);
    const data = new Uint8ClampedArray(r.width * r.height * 4);
    for (let y = 0; y < r.height; y++)
      for (let x = 0; x < r.width; x++) {
        const px = cols?.(x, y) ?? rows[y]!;
        data.set([...px, 255], (y * r.width + x) * 4);
      }
    return { r, data };
  };
  const at = (data: Uint8ClampedArray, width: number, x: number, y: number) => [...data.subarray((y * width + x) * 4, (y * width + x) * 4 + 3)];

  it('is the strip of the edge and the rows inside it', () => {
    expect(edgeStrip(edge)).toEqual({ x: 10, y: 0, width: 6, height: 4 });
    expect(edgeStrip({ to: { x: 798, y: 0, width: 2, height: 600 }, from: { x: 796, y: 0, width: 2, height: 600 } })).toEqual({ x: 796, y: 0, width: 4, height: 600 });
  });

  it('takes the colour from inside where only the colour bled in: as bright as inside, another colour', () => {
    // Blue inside; at the edge, as bright, but with some of the green page's colour.
    const blue: [number, number, number] = [0, 0, 224];
    const { r, data } = strip([[0, 30, 69], [0, 30, 69], blue, blue]);
    fixEdgeColour(data, r, edge);
    for (const y of [0, 1]) for (const x of [0, 5]) expect(at(data, r.width, x, y)).toEqual(blue);
  });

  it('keeps an edge brighter or darker than inside it: an element’s border, something moving by', () => {
    const grey: [number, number, number] = [128, 128, 128];
    const { r, data } = strip([grey, grey, [0, 0, 224], [0, 0, 224]]);
    fixEdgeColour(data, r, edge);
    for (const y of [0, 1]) expect(at(data, r.width, 3, y)).toEqual(grey);
    // A white square leaving over the edge, the red area inside it.
    const red: [number, number, number] = [224, 0, 0];
    const square = strip([red, red, red, red], (x, y) => (y < 2 && x < 3 ? [255, 255, 255] : null));
    fixEdgeColour(square.data, square.r, edge);
    expect(at(square.data, square.r.width, 1, 0)).toEqual([255, 255, 255]);
    expect(at(square.data, square.r.width, 4, 0)).toEqual(red);
  });
});

describe('what goes into the video while the page scrolls', () => {
  // The page moves at once; our label, frame and bar, and the crop, follow a
  // little later. A frame of the tab is `wrong` from the moment the page
  // moves until all of that has caught up. Frames come every 33 ms; the video
  // gets one every 1/30 s, the last right picture at that moment.
  const view = { width: 1280, height: 800 };
  const video = { width: 400, height: 300 };
  const area = (scrollY: number): Rect => ({ x: 100, y: 100 - scrollY, width: 400, height: 300 });
  type Frame = { n: number; wrong: boolean; timestamp: number };

  function recorder() {
    const snapshots: number[] = [];
    const trusted: number[] = [];
    let spareAt: number | null = null;
    let now = 0;
    const painter = new AreaPainter({ hold: () => ((spareAt = now), snapshots.push(now)), trust: () => spareAt !== null && trusted.push(spareAt), restore: () => undefined }, view, video);
    const sent: Frame[] = [];
    let kept: Frame | null = null;
    const output = new VideoOutput<Frame>((at) => painter.held(at), {
      keep: (f) => (kept = f),
      emit: (timestamp) => sent.push({ ...kept!, timestamp }),
      close: () => undefined,
    });
    let n = 0;
    const arrived: Frame[] = [];
    /** `count` frames of the tab, cut with `crop`; `wrong` when they show the page mid scroll. */
    const frames = (count: number, crop: Rect, wrong = false) => {
      for (let i = 0; i < count; i++) {
        now += 33;
        painter.frame(now, crop, view, () => undefined);
        const f = { n: n++, wrong, timestamp: now };
        arrived.push(f);
        output.push(now, f);
        output.tick(now);
      }
    };
    /** The page says it scrolls (rec:hold), or the crop moved (rec:crop), at this moment. */
    const scrolling = () => painter.scrolling(now);
    const at = () => now;
    /** Stop: the video runs to this moment. */
    const stop = () => output.flush(now);
    return { frames, scrolling, at, stop, sent, arrived, snapshots, trusted, painter, output };
  }

  /** The video's frames come every 1/30 s from the first frame, for the whole recording. */
  const steady = (sent: Frame[], ms: number) => {
    expect(sent.length).toBe(Math.floor(ms / (1000 / VIDEO_FPS)) + 1);
    sent.forEach((f, i) => expect(f.timestamp).toBe(Math.round((i * 1_000_000) / VIDEO_FPS)));
  };

  it('lets every frame in as it is, a moment later and in order, while nothing scrolls', () => {
    const r = recorder();
    r.frames(30, area(0));
    // Only the frames older than the delay have gone in.
    expect(r.sent.length).toBe(Math.floor((r.at() - 33 - OUTPUT_DELAY_MS) / (1000 / VIDEO_FPS)) + 1);
    r.stop();
    steady(r.sent, r.at() - 33);
    // In order, and ending on the last frame of the tab.
    expect(r.sent.map((f) => f.n)).toEqual([...r.sent.map((f) => f.n)].sort((a, b) => a - b));
    expect(r.sent.at(-1)!.n).toBeGreaterThanOrEqual(r.arrived.at(-1)!.n - 1);
    expect(new Set(r.sent.map((f) => f.n)).size).toBeGreaterThanOrEqual(28);
  });

  it('holds the last right picture from just before the page said it scrolls until it is still', () => {
    const r = recorder();
    r.frames(30, area(0));
    // A wheel turn: the page says so just before it moves.
    r.scrolling();
    r.frames(3, area(0), true);
    // The crop follows, a few frames late; our label still over the area.
    r.scrolling();
    r.frames(3, area(40), true);
    r.frames(30, area(40));
    r.stop();
    expect(r.sent.filter((f) => f.wrong)).toEqual([]);
    // No moment is left out: the held ones repeat the last right picture.
    steady(r.sent, r.at() - 33);
    // It resumes once things have been still for CROP_LAG_MS.
    expect(r.sent.at(-1)!.n).toBeGreaterThanOrEqual(r.arrived.at(-1)!.n - 1);
  });

  it('holds the frames that came before the word, when the page hears of the scroll afterwards', () => {
    // A scrollbar dragged: the page moves, and only its scroll event says so, a few frames later.
    const r = recorder();
    r.frames(30, area(0));
    r.frames(3, area(0), true);
    expect(3 * 33).toBeLessThan(HOLD_BEFORE_MS);
    r.scrolling();
    r.frames(2, area(25), true);
    r.frames(30, area(25));
    r.stop();
    expect(r.sent.filter((f) => f.wrong)).toEqual([]);
    steady(r.sent, r.at() - 33);
  });

  it('stays held through a long scroll of many small turns, and leaves no frame of it in', () => {
    const r = recorder();
    r.frames(30, area(0));
    for (let y = 40; y <= 800; y += 40) {
      r.scrolling();
      r.frames(1, area(y - 40), true);
      r.frames(1, area(y), true);
    }
    r.frames(2, area(800), true);
    r.frames(30, area(800));
    r.stop();
    expect(r.sent.filter((f) => f.wrong)).toEqual([]);
    steady(r.sent, r.at() - 33);
  });

  it('never trusts a copy of the video taken while frames were held', () => {
    const r = recorder();
    r.frames(30, area(0));
    r.frames(2, area(0), true);
    r.scrolling();
    r.frames(2, area(0), true);
    r.scrolling();
    r.frames(30, area(60));
    r.stop();
    expect(r.trusted.length).toBeGreaterThan(0);
    expect(r.trusted.filter((at) => r.painter.held(at))).toEqual([]);
  });

  it('frames held from the very first one: the video starts with the first right picture, never a wrong one', () => {
    const r = recorder();
    // Held from the very first frame (the window was resized as the tab was lent).
    r.scrolling();
    r.frames(3, area(0), true);
    r.frames(30, area(0));
    r.stop();
    // A steady video from there to the stop.
    r.sent.forEach((f, i) => expect(f.timestamp).toBe(Math.round((i * 1_000_000) / VIDEO_FPS)));
    expect(r.sent.length).toBeGreaterThan(25);
    expect(r.sent.filter((f) => f.wrong)).toEqual([]);
    // The three held frames never went in.
    expect(r.sent[0]!.n).toBeGreaterThanOrEqual(3);
    expect(r.sent.at(-1)!.n).toBeGreaterThanOrEqual(r.arrived.at(-1)!.n - 1);
  });

  it('frames held before any right picture wait for one: the video starts with the first right picture, at its full length', () => {
    let kept = -1;
    const sent: number[] = [];
    // The first 300 ms are held (the browser's sharing bar still coming), then all is right.
    const out = new VideoOutput<number>((at) => at < 300, { keep: (f) => (kept = f), emit: () => sent.push(kept), close: () => undefined });
    for (let t = 0; t <= 2000; t += 33) {
      out.push(t, t);
      out.tick(t);
    }
    out.flush(2000);
    // From the first right picture to the stop, at 30 a second.
    expect(sent.length).toBe(51);
    expect(sent.filter((f) => f < 300)).toEqual([]);
    expect(sent[0]).toBe(330);
  });

  it('held frames that no right picture follows go in after HELD_START_MS, or at the stop', () => {
    let kept = -1;
    const sent: number[] = [];
    const out = new VideoOutput<number>(() => true, { keep: (f) => (kept = f), emit: () => sent.push(kept), close: () => undefined });
    for (let t = 0; t <= 600; t += 33) {
      out.push(t, t);
      out.tick(t);
    }
    expect(sent).toEqual([]);
    // At the stop: the last held frame, not an empty video.
    out.flush(600);
    expect(sent.length).toBe(1);
    for (let t = 0; t < HELD_START_MS + OUTPUT_DELAY_MS + 100; t += 33) {
      const o = new VideoOutput<number>(() => true, { keep: () => undefined, emit: () => sent.push(t), close: () => undefined });
      o.push(0, 0);
      o.tick(t);
      if (t >= HELD_START_MS + OUTPUT_DELAY_MS) expect(o.counts().written).toBeGreaterThan(0);
      else expect(o.counts().written).toBe(0);
    }
  });

  it('an output held all along still makes a video, from HELD_START_MS on', () => {
    let kept = -1;
    const sent: number[] = [];
    const out = new VideoOutput<number>(() => true, { keep: (f) => (kept = f), emit: () => sent.push(kept), close: () => undefined });
    for (let t = 0; t <= 2000; t += 33) {
      out.push(t, t);
      out.tick(t);
    }
    out.flush(2000);
    expect(sent.length).toBe(31);
    expect(out.counts()).toMatchObject({ in: 61, written: 31 });
  });

  it('keeps nothing when cancelled', () => {
    const closed: number[] = [];
    const out = new VideoOutput<number>(() => false, { keep: () => undefined, emit: () => undefined, close: (f) => closed.push(f) });
    out.push(0, 7);
    out.close();
    expect(closed).toEqual([7]);
  });

  it('waits longer than it looks back, so no frame leaves before word of a scroll could hold it', () => {
    expect(OUTPUT_DELAY_MS).toBeGreaterThan(HOLD_BEFORE_MS + 33);
    expect(CROP_LAG_MS).toBeGreaterThan(HOLD_BEFORE_MS);
  });
});

describe('a steady video', () => {
  // The tab sends a frame only when the page repaints: a still area may send
  // one at the start and none after. The video still has 30 a second.
  function output() {
    let kept: string | null = null;
    const sent: { picture: string; timestamp: number }[] = [];
    const out = new VideoOutput<string>(() => false, { keep: (f) => (kept = f), emit: (timestamp) => sent.push({ picture: kept!, timestamp }), close: () => undefined });
    return { out, sent };
  }

  it('a still area: one frame from the tab, 10 seconds of video at 30 a second', () => {
    const { out, sent } = output();
    out.push(0, 'still');
    for (let t = 0; t <= 10_000; t += 16) out.tick(t);
    out.flush(10_000);
    expect(sent).toHaveLength(301);
    expect(sent.every((f) => f.picture === 'still')).toBe(true);
    expect(sent.at(-1)!.timestamp).toBe(10_000_000);
  });

  it('a recording under a second has its frames too', () => {
    const { out, sent } = output();
    out.push(0, 'a');
    out.push(200, 'b');
    out.flush(500);
    expect(sent).toHaveLength(16);
    expect(sent.at(-1)!.picture).toBe('b');
  });

  it('catches up at the right times when the timer that drives it ran late', () => {
    const { out, sent } = output();
    out.push(0, 'a');
    out.tick(0);
    out.push(500, 'b');
    // A window in the background: the next tick comes 2 seconds later.
    out.tick(2000);
    expect(sent).toHaveLength(Math.floor((2000 - OUTPUT_DELAY_MS) / (1000 / 30)) + 1);
    expect(sent[14]!.picture).toBe('a');
    expect(sent[15]!.picture).toBe('b');
  });

  it('counts the frames in and written, for the line that says why a video is empty', () => {
    const { out } = output();
    expect(out.counts()).toEqual({ in: 0, written: 0 });
    out.push(0, 'a');
    out.flush(100);
    expect(out.counts()).toEqual({ in: 1, written: 4 });
  });
});

describe('the first frame', () => {
  it('waits for it 2 seconds at most: a first frame late on a busy Mac is still a picture', async () => {
    expect(FIRST_FRAME_MS).toBe(2000);
    expect(await firstWithin(Promise.resolve('frame'), 50)).toBe('frame');
    // A tab that never sends a picture.
    vi.useFakeTimers();
    const never = firstWithin(new Promise<string>(() => undefined), FIRST_FRAME_MS);
    vi.advanceTimersByTime(FIRST_FRAME_MS);
    expect(await never).toBeNull();
    vi.useRealTimers();
  });
});

describe('the format', () => {
  it('records MP4 first, which the Mac plays, then WebM', () => {
    expect(recordingTypes(() => true)[0]).toBe('video/mp4;codecs=avc1.42E01F');
    // A video past what H.264 level 3.1 allows (about 1280 × 720) asks for a level that fits it.
    expect(recordingTypes(() => true, { width: 1600, height: 1000 })[0]).toBe('video/mp4;codecs=avc1.42E032');
    expect(recordingTypes((t) => t !== 'video/mp4;codecs=avc1.42E032', { width: 1600, height: 1000 })[0]).toBe('video/mp4');
    expect(recordingTypes(() => true, { width: 800, height: 600 })[0]).toBe('video/mp4;codecs=avc1.42E01F');
    expect(recordingTypes((t) => t.startsWith('video/webm'))[0]).toBe('video/webm;codecs=vp9');
    expect(recordingTypes(() => false)).toEqual([]);
    expect(fileType('video/mp4;codecs=avc1.42E01F')).toBe('video/mp4');
  });

  it('knows what to try next when an encoder fails to start: every format this browser records, best first', () => {
    expect(recordingTypes((t) => t !== 'video/mp4', { width: 800, height: 600 })).toEqual(['video/mp4;codecs=avc1.42E01F', 'video/webm;codecs=vp9', 'video/webm']);
    expect(recordingTypes(() => false)).toEqual([]);
  });
});

describe('a black picture of the tab', () => {
  const pixels = (rgb: number[][]) => new Uint8ClampedArray(rgb.flatMap(([r, g, b]) => [r!, g!, b!, 255]));

  it('is black only when every pixel is, and says so in words the page reads as blank', () => {
    expect(allDark(pixels([[0, 0, 0], [3, 2, 1], [DARK_LEVEL, 0, 0]]), DARK_LEVEL)).toBe(true);
    expect(allDark(pixels([[0, 0, 0], [0, DARK_LEVEL + 1, 0]]), DARK_LEVEL)).toBe(false);
    // The page's own picture shows something only when clearly lit: a near black page is a black page.
    expect(LIT_LEVEL).toBeGreaterThan(DARK_LEVEL);
    expect(allDark(pixels([[0, 0, 0], [12, 12, 12]]), LIT_LEVEL)).toBe(true);
    expect(endReason(BLACK_PICTURE)).toBe('blank');
  });
});

describe('an encoder that fails', () => {
  it('starts again in the next format only when it failed as it started, before any video came', () => {
    expect(nextFormat(0, 4, 200, false)).toBe(1);
    expect(nextFormat(3, 4, 200, false)).toBeNull();
    expect(nextFormat(0, 4, 200, true)).toBeNull();
    // Seconds in, the video so far would be lost without a word: it fails instead.
    expect(nextFormat(0, 4, 2000, false)).toBeNull();
  });
});

describe('frames held from the last one known right', () => {
  it('holds from that frame on, not from a fixed moment before', () => {
    const painter = new AreaPainter({ hold: () => undefined, trust: () => undefined, restore: () => undefined }, { width: 1280, height: 800 }, { width: 400, height: 300 });
    painter.holdFrom(1000.001, 1040);
    expect(painter.held(1000)).toBe(false);
    expect(painter.held(1010)).toBe(true);
    expect(painter.held(1040 + CROP_LAG_MS - 1)).toBe(true);
    expect(painter.held(1040 + CROP_LAG_MS)).toBe(false);
  });
});
