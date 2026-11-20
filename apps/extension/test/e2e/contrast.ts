// The contrast check shared by the specs: every text the extension draws
// on a page, against what is really behind it. Backgrounds with transparency
// are composited over both a white and a black page, and the worse result counts.

import type { Page } from '@playwright/test';

export interface Low {
  text: string;
  ratio: number;
  fg: number[];
  bg: number[];
}

/** Texts in our overlay (or the whole popup page) under the contrast floor. */
export function lowContrast(page: Page, wholePage = false): Promise<Low[]> {
  return page.evaluate((wholePage) => {
    const root = wholePage ? document : document.querySelector('[data-creativevault]')?.shadowRoot;
    if (!root) return [];
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 1;
    const ctx = canvas.getContext('2d', { willReadFrequently: true })!;
    const paint = (base: string, layers: string[]) => {
      ctx.globalCompositeOperation = 'source-over';
      ctx.fillStyle = base;
      ctx.fillRect(0, 0, 1, 1);
      for (const layer of layers) {
        ctx.fillStyle = layer;
        ctx.fillRect(0, 0, 1, 1);
      }
      return [...ctx.getImageData(0, 0, 1, 1).data.slice(0, 3)];
    };
    const lum = ([r, g, b]: number[]) => {
      const c = (v: number) => {
        const s = v / 255;
        return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
      };
      return 0.2126 * c(r!) + 0.7152 * c(g!) + 0.0722 * c(b!);
    };
    const ratio = (a: number[], b: number[]) => {
      const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p);
      return (x! + 0.05) / (y! + 0.05);
    };
    const out: { text: string; ratio: number; fg: number[]; bg: number[] }[] = [];
    for (const el of root.querySelectorAll<HTMLElement>('*')) {
      const own = [...el.childNodes].filter((n) => n.nodeType === Node.TEXT_NODE).map((n) => n.textContent ?? '').join('').trim();
      if (!own) continue;
      const r = el.getBoundingClientRect();
      const cs = getComputedStyle(el);
      if (r.width < 1 || r.height < 1 || cs.visibility === 'hidden' || Number(cs.opacity) === 0) continue;
      if (el.closest('.cv-visually-hidden, [aria-hidden="true"] .cv-mini-cards')) continue;
      // Backgrounds from the element out to the first opaque one.
      const layers: string[] = [];
      for (let n: Element | null = el; n; n = n.parentElement ?? ((n.getRootNode() as ShadowRoot).host as Element | undefined) ?? null) {
        // The chosen mode in the bar has no background of its own: the pill under it, a sibling that slides, is what is behind its text.
        const pill = n.matches('.cv-bar-modes > [aria-pressed="true"]') ? n.parentElement?.querySelector(':scope > .cv-bar-pill') : null;
        const bg = getComputedStyle(pill ?? n).backgroundColor;
        if (bg && bg !== 'rgba(0, 0, 0, 0)' && bg !== 'transparent') {
          layers.unshift(bg);
          if (!/rgba|\/\s*0?\.\d/.test(bg)) break;
        }
        if (n === document.documentElement) break;
      }
      const size = parseFloat(cs.fontSize);
      const bold = Number(cs.fontWeight) >= 700;
      const floor = size >= 24 || (bold && size >= 18.66) ? 3 : 4.5;
      let worst = Infinity;
      let pair = { fg: [0, 0, 0], bg: [0, 0, 0] };
      for (const base of ['#ffffff', '#000000']) {
        const bg = paint(base, layers);
        const fg = paint(`rgb(${bg.join(',')})`, [cs.color]);
        const r2 = ratio(fg, bg);
        if (r2 < worst) [worst, pair] = [r2, { fg, bg }];
      }
      if (worst < floor) out.push({ text: own.slice(0, 40), ratio: Math.round(worst * 100) / 100, ...pair });
    }
    return out;
  }, wholePage);
}
