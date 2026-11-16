// The extension's icons are the Kept card app icon. The PNGs come from
// packages/tokens/assets/icon/make-icon.sh, and the app icon art draws the
// shapes of packages/tokens/assets/icon/icon-compact.svg, whose numbers come
// from geometry.json, the same file the Mac app and the landing test read.

import { existsSync, readFileSync } from 'node:fs';

const file = (path: string) => readFileSync(new URL(path, import.meta.url));
const text = (path: string) => readFileSync(new URL(path, import.meta.url), 'utf8');

const manifest = JSON.parse(text('../../public/manifest.json')) as {
  icons: Record<string, string>;
  action: { default_icon: Record<string, string> };
};
const appIcon = text('../../src/ui/icons/app-icon.svg');
const compact = text('../../../../packages/tokens/assets/icon/icon-compact.svg');
const g = JSON.parse(text('../../../../packages/tokens/assets/icon/geometry.json')) as {
  tileCornerRadius: number;
  card: { x: number; y: number; width: number; height: number };
  cardCornerRadius: number;
  stroke: number;
  backOffset: { width: number; height: number };
  ribbonCentreX: number;
  ribbonWidth: number;
  ribbonCornerRadius: number;
  ribbonNotchRadius: number;
};

const PNG_SIGNATURE = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

type Rect = Record<string, string>;

/** The attributes of every <rect> in an SVG source, in order. */
function rects(source: string): Rect[] {
  return [...source.matchAll(/<rect\b([^>]*?)\/?>/g)].map((m) => {
    const attrs: Rect = {};
    for (const [, name = '', value = ''] of (m[1] ?? '').matchAll(/([\w-]+)="([^"]*)"/g)) {
      attrs[name === 'strokeWidth' ? 'stroke-width' : name] = value;
    }
    return attrs;
  });
}

/** The d of the first <path>. */
function ribbon(source: string): string {
  return /<path\b[^>]*?\sd="([^"]*)"/.exec(source)?.[1] ?? '';
}

const num = (rect: Rect | undefined, name: string) => Number(rect?.[name] ?? 0);
const u = (v: number) => v * 824;

function near(actual: number, expected: number, what: string) {
  expect(Math.abs(actual - expected), `${what}: ${actual}, expected ${expected.toFixed(2)}`).toBeLessThanOrEqual(0.5);
}

describe('extension icons', () => {
  it.each([16, 32, 48, 128])('each manifest icon exists at its stated size (%i px)', (n) => {
    const png = file(`../../public/icons/icon-${n}.png`);
    expect([...png.subarray(0, 8)]).toEqual(PNG_SIGNATURE);
    expect(png.subarray(12, 16).toString('latin1')).toBe('IHDR');
    expect(png.readUInt32BE(16)).toBe(n);
    expect(png.readUInt32BE(20)).toBe(n);
    // Colour type 6: RGBA, so the tile's corners are transparent.
    expect(png[25]).toBe(6);
  });

  it('every icon path in the manifest exists', () => {
    const paths = [...Object.values(manifest.icons), ...Object.values(manifest.action.default_icon)];
    expect(paths.length).toBe(6);
    for (const path of paths) expect(existsSync(new URL(`../../public/${path}`, import.meta.url)), path).toBe(true);
  });

  it('the app icon art has no title and no gradient', () => {
    expect(appIcon).not.toContain('<title');
    expect(appIcon).not.toContain('Gradient');
    // appIconSvg() rewrites these two to the size it is asked for.
    expect(appIcon).toContain('width="26"');
    expect(appIcon).toContain('height="26"');
  });

  it('the app icon draws the shapes of icon-compact.svg', () => {
    const ours = rects(appIcon).slice(0, 3);
    const theirs = rects(compact).slice(0, 3);
    expect(ours).toHaveLength(3);
    expect(theirs).toHaveLength(3);
    const names = ['tile', 'back card', 'front card'];
    ours.forEach((rect, i) => {
      for (const attr of ['x', 'y', 'width', 'height', 'rx', 'stroke-width']) {
        near(num(rect, attr), num(theirs[i], attr), `${names[i]} ${attr}`);
      }
    });
    expect(ribbon(appIcon)).not.toBe('');
    expect(ribbon(appIcon)).toBe(ribbon(compact));
  });

  it('the app icon follows geometry.json', () => {
    const [tile, back, front] = rects(appIcon);
    near(num(tile, 'rx'), u(g.tileCornerRadius), 'tile rx');

    near(num(back, 'x'), u(g.card.x + g.backOffset.width), 'back card x');
    near(num(back, 'y'), u(g.card.y + g.backOffset.height), 'back card y');
    near(num(back, 'width'), u(g.card.width), 'back card width');
    near(num(back, 'height'), u(g.card.height), 'back card height');
    near(num(back, 'rx'), u(g.cardCornerRadius), 'back card rx');

    near(num(front, 'x'), u(g.card.x + g.stroke / 2), 'front card x');
    near(num(front, 'y'), u(g.card.y + g.stroke / 2), 'front card y');
    near(num(front, 'width'), u(g.card.width - g.stroke), 'front card width');
    near(num(front, 'height'), u(g.card.height - g.stroke), 'front card height');
    near(num(front, 'rx'), u(g.cardCornerRadius - g.stroke / 2), 'front card rx');
    near(num(front, 'stroke-width'), u(g.stroke), 'front card stroke-width');

    const d = ribbon(appIcon);
    const start = /^M\s*([\d.]+)[\s,]+([\d.]+)\s*L\s*([\d.]+)/.exec(d);
    expect(start, d).not.toBeNull();
    near(Number(start?.[1]), u(g.ribbonCentreX - g.ribbonWidth / 2), 'ribbon left x');
    near(Number(start?.[2]), u(g.card.y), 'ribbon top y');
    near(Number(start?.[3]), u(g.ribbonCentreX + g.ribbonWidth / 2), 'ribbon right x');
    const radii = [...d.matchAll(/A\s*([\d.]+)/g)].map((m) => Number(m[1]));
    expect(radii).toHaveLength(3);
    near(radii[0] ?? 0, u(g.ribbonCornerRadius), 'ribbon foot radius');
    near(radii[1] ?? 0, u(g.ribbonNotchRadius), 'ribbon notch radius');
    near(radii[2] ?? 0, u(g.ribbonCornerRadius), 'ribbon foot radius');
  });
});
