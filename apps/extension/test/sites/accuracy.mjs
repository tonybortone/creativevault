// Proves that a save is the element the user picked, end to end: real
// websites, real Google Chrome, the real Swift host. Not part of npm test: it
// needs the network, Google Chrome and a built debug host (the CREATIVEVAULT_*
// overrides only work in debug builds).
//
//   CV_REAL_HOST=<creativevault-host> ACCURACY_OUT=<empty folder> npm run test:accuracy
//
// ACCURACY_ONLY=linear-nav,vercel-icon runs just those targets.
// ACCURACY_SHOTS=<folder> is where the side by side pictures go (default: <out>/side-by-side).
//
// For every target the run first records what is meant: tag, id, classes,
// the first 60 characters of text, the border box in page coordinates and a
// Playwright screenshot of the element (fixed and sticky elements around it
// hidden, as the capture hides them). Then it picks the element the way a
// person does: pointer on it, ↑ until the outline is on it, Enter, Save to.
// Then it compares that with what the host wrote: the save.json box, the root
// element of code/index.html, preview.webp against the element screenshot
// (shape and pixels), and screenshot.png cut at the box.

import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { startChrome, sleep } from './harness.mjs';

const HOST = process.env.CV_REAL_HOST;
const OUT = process.env.ACCURACY_OUT;
if (!HOST || !OUT) {
  console.error('Set CV_REAL_HOST to a built debug creativevault-host and ACCURACY_OUT to an empty folder.');
  process.exit(2);
}
const SHOTS = process.env.ACCURACY_SHOTS || join(OUT, 'side-by-side');
mkdirSync(SHOTS, { recursive: true });
const REFS = join(OUT, 'meant');
mkdirSync(REFS, { recursive: true });

const SITES = {
  linear: 'https://linear.app/',
  stripe: 'https://stripe.com/',
  vercel: 'https://vercel.com/',
  apple: 'https://www.apple.com/',
  framer: 'https://www.framer.com/',
  dribbble: 'https://dribbble.com/shots/popular',
  wikipedia: 'https://en.wikipedia.org/wiki/List_of_tallest_buildings',
  github: 'https://github.com/',
};

/** What to pick. `find` names the finder below; mode is the picker mode (section by default). */
const TARGETS = [
  { id: 'linear-nav', site: 'linear', what: 'Nav bar', find: 'nav' },
  { id: 'linear-grid-card', site: 'linear', what: 'Card inside a grid', find: 'grid-card' },
  { id: 'linear-below-fold', site: 'linear', what: 'Section below the fold, after scrolling', find: 'below-fold' },
  { id: 'linear-under-header', site: 'linear', what: 'Element under the fixed header', find: 'under-header' },
  { id: 'stripe-hero', site: 'stripe', what: 'Full width hero', find: 'hero' },
  { id: 'stripe-button', site: 'stripe', what: 'Single button', find: 'button' },
  { id: 'stripe-link-image', site: 'stripe', what: 'Image inside a link', find: 'link-image', mode: 'image' },
  { id: 'vercel-icon', site: 'vercel', what: 'SVG icon', find: 'icon', mode: 'icon' },
  { id: 'vercel-nested', site: 'vercel', what: 'Nested element reached with ↑', find: 'nested' },
  { id: 'vercel-grid-card', site: 'vercel', what: 'Card inside a grid', find: 'grid-card' },
  { id: 'vercel-tall', site: 'vercel', what: 'Part taller than the window, not at the left edge', find: 'tall' },
  { id: 'apple-hero', site: 'apple', what: 'Full width hero', find: 'hero' },
  { id: 'framer-grid-card', site: 'framer', what: 'Card inside a grid', find: 'grid-card' },
  { id: 'framer-transform', site: 'framer', what: 'Element with a transform (turned)', find: 'still-transform', loose: true },
  { id: 'dribbble-grid-card', site: 'dribbble', what: 'Card inside a grid', find: 'grid-card' },
  { id: 'dribbble-animation', site: 'dribbble', what: 'Element with a running animation', find: 'animation', loose: true },
  { id: 'wikipedia-sideways', site: 'wikipedia', what: 'Page zoomed to 200 % and scrolled sideways', find: 'sideways', zoom: 2 },
  { id: 'github-zoomed', site: 'github', what: 'Nested element on a page zoomed to 150 %', find: 'nested', zoom: 1.5 },
];

const ONLY = (process.env.ACCURACY_ONLY ?? '').split(',').filter(Boolean);
const RUN = ONLY.length ? TARGETS.filter((t) => ONLY.includes(t.id)) : TARGETS;
const SPACE = { name: 'Accuracy', folder: 'accuracy', colour: 'indigo' };
const MODE_KEY = { section: '1', motion: '2', image: '3', icon: '4' };
/** The picker's outline sits this far outside the element (highlight.ts OUTSET). */
const OUTSET = 4;

/**
 * Finds the element for a kind on the page, scrolling where the kind asks
 * for it. Runs in the page. Returns { el } or { error }.
 */
async function findTarget(kind) {
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const vw = innerWidth;
  const vh = innerHeight;
  const shown = (el) => {
    const cs = getComputedStyle(el);
    return cs.visibility !== 'hidden' && cs.display !== 'none' && Number(cs.opacity) > 0.05;
  };
  const fits = (r, top = 0) => r.width > 0 && r.height > 0 && r.top >= top && r.left >= 0 && r.bottom <= vh && r.right <= vw;
  const host = document.querySelector('[data-creativevault]');
  const leafAt = (x, y) => document.elementsFromPoint(x, y).find((e) => e !== host) ?? null;
  const el_contains = (a, b) => a === b || a.contains(b);
  /** Some spot of the element is under the pointer, not covered by something else. */
  const reachableSomewhere = (el) => {
    const r = el.getBoundingClientRect();
    for (let i = 1; i < 6; i++) for (let j = 1; j < 6; j++) {
      const leaf = leafAt(r.left + (r.width * i) / 6, r.top + (r.height * j) / 6);
      if (leaf && el_contains(el, leaf)) return true;
    }
    return false;
  };
  const reachable = (el) => {
    const r = el.getBoundingClientRect();
    const leaf = leafAt(r.left + r.width / 2, r.top + r.height / 2);
    return Boolean(leaf && (leaf === el || el.contains(leaf)));
  };
  /** The fixed or sticky bar at the top of the window, if any. */
  const topBar = () =>
    [...document.querySelectorAll('body *')].find((e) => {
      const pos = getComputedStyle(e).position;
      if (pos !== 'fixed' && pos !== 'sticky') return false;
      const r = e.getBoundingClientRect();
      return r.top <= 2 && r.top >= -2 && r.width >= vw * 0.9 && r.height >= 40 && r.height <= 160 && shown(e);
    }) ?? null;
  const centre = async (el) => {
    el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
    await wait(700);
  };
  /** Walks the page a screen at a time until test() finds something. */
  const sweep = async (test, from = 0) => {
    const max = document.documentElement.scrollHeight;
    for (let y = from; y < max; y += Math.round(vh * 0.8)) {
      window.scrollTo(0, y);
      await wait(450);
      const found = test();
      if (found) return found;
    }
    return null;
  };
  /** A block around a heading that fits the window below `top`. */
  const blockAround = (heading, top, minWidth = 500) => {
    let best = null;
    for (let e = heading.parentElement; e && e !== document.body; e = e.parentElement) {
      const r = e.getBoundingClientRect();
      if (r.width > vw || r.height > vh - top - 24) break;
      if (r.width >= minWidth && r.height >= 180 && shown(e)) best = e;
    }
    return best;
  };

  window.scrollTo(0, 0);
  await wait(400);
  const bar = topBar();
  const barBottom = bar ? bar.getBoundingClientRect().bottom : 0;

  switch (kind) {
    case 'nav': {
      const bars = [...document.querySelectorAll('header, nav, [role="navigation"], [role="banner"]')].filter((e) => {
        const r = e.getBoundingClientRect();
        return r.top >= -1 && r.top <= 80 && r.height >= 30 && r.height <= 160 && r.width >= vw * 0.6 && shown(e);
      });
      const el = bars.find((b) => !bars.some((o) => o !== b && o.contains(b)));
      return el ? { el } : { error: 'No nav bar at the top' };
    }
    case 'hero': {
      const heading = [...document.querySelectorAll('h1, h2')].find((h) => {
        const r = h.getBoundingClientRect();
        return r.width > 50 && r.height > 10 && r.top >= 0 && r.bottom <= vh && shown(h);
      });
      if (!heading) return { error: 'No heading in the first screen' };
      let block = heading;
      while (block.parentElement && block.parentElement !== document.body) {
        const r = block.getBoundingClientRect();
        if (r.width >= vw * 0.95 && r.height >= 300) break;
        block = block.parentElement;
      }
      const r = block.getBoundingClientRect();
      if (r.width < vw * 0.95 || r.height > vh * 2.5) return { error: `No full width block around the heading (${Math.round(r.width)} × ${Math.round(r.height)})` };
      return { el: block, point: heading };
    }
    case 'button': {
      const el = [...document.querySelectorAll('a, button')].find((b) => {
        const r = b.getBoundingClientRect();
        const cs = getComputedStyle(b);
        const text = (b.textContent ?? '').trim();
        const filled = (cs.backgroundColor !== 'rgba(0, 0, 0, 0)' && cs.backgroundColor !== 'transparent') || parseFloat(cs.borderTopWidth) > 0;
        return text.length >= 2 && text.length <= 32 && r.height >= 28 && r.height <= 64 && r.width >= 60 && r.width <= 320 && fits(r, barBottom + 8) && filled && shown(b) && reachable(b);
      });
      return el ? { el } : { error: 'No filled button in the first screen' };
    }
    case 'below-fold': {
      const found = await sweep(() => {
        for (const h of document.querySelectorAll('h2, h3')) {
          const r = h.getBoundingClientRect();
          if (!fits(r, barBottom) || !shown(h)) continue;
          const block = blockAround(h, barBottom, 600);
          if (block) return block;
        }
        return null;
      }, Math.round(vh * 2));
      if (!found) return { error: 'No block below the fold that fits the window' };
      await centre(found);
      return { el: found };
    }
    case 'under-header': {
      if (!bar) return { error: 'No fixed or sticky header' };
      const found = await sweep(() => {
        for (const h of document.querySelectorAll('h2, h3')) {
          const r = h.getBoundingClientRect();
          if (!fits(r, barBottom) || !shown(h)) continue;
          const block = blockAround(h, barBottom + 80, 500);
          if (block) return block;
        }
        return null;
      }, Math.round(vh * 2));
      if (!found) return { error: 'No block to put under the header' };
      await centre(found);
      // Its top edge 24 px under the header.
      window.scrollBy(0, found.getBoundingClientRect().top - (barBottom - 24));
      await wait(700);
      const b = bar.getBoundingClientRect();
      const r = found.getBoundingClientRect();
      if (!shown(bar) || b.bottom <= r.top) return { error: `The header did not stay over the block (header ${Math.round(b.top)} to ${Math.round(b.bottom)}, block top ${Math.round(r.top)})` };
      return { el: found, under: true };
    }
    case 'grid-card': {
      const found = await sweep(() => {
        for (const grid of document.querySelectorAll('body *')) {
          if (!getComputedStyle(grid).display.includes('grid')) continue;
          const kids = [...grid.children].filter(shown);
          if (kids.length < 3) continue;
          for (const kid of kids) {
            const r = kid.getBoundingClientRect();
            // A card that holds still: no playing video, ad frame or running animation inside.
            const moving = [...kid.querySelectorAll('video')].some((v) => !v.paused) || kid.querySelector('iframe') || kid.getAnimations({ subtree: true }).some((a) => a.playState === 'running');
            if (moving) continue;
            if (r.width >= 150 && r.width <= 800 && r.height >= 120 && r.height <= Math.min(700, vh - barBottom - 40) && fits(r, barBottom) && reachable(kid)) return kid;
          }
        }
        return null;
      }, Math.round(vh * 0.3));
      if (!found) return { error: 'No card in a grid' };
      await centre(found);
      return { el: found };
    }
    case 'nested': {
      const found = await sweep(() => {
        for (const h of document.querySelectorAll('h2, h3, h4')) {
          const r = h.getBoundingClientRect();
          if (!fits(r, barBottom) || !shown(h)) continue;
          // Two to four levels up: a card or block that is not the whole width.
          let e = h;
          for (let up = 1; up <= 4 && e.parentElement && e.parentElement !== document.body; up++) {
            e = e.parentElement;
            const b = e.getBoundingClientRect();
            if (up >= 2 && b.width >= 250 && b.width <= vw - 8 && b.height >= 120 && fits(b, barBottom) && shown(e)) return { block: e, heading: h };
          }
        }
        return null;
      }, Math.round(vh * 0.5));
      if (!found) return { error: 'No nested block around a heading' };
      await centre(found.block);
      return { el: found.block, point: found.heading, nested: true };
    }
    case 'icon': {
      const found = await sweep(() =>
        [...document.querySelectorAll('svg')].find((svg) => {
          if (svg.parentElement?.closest('svg')) return false;
          const r = svg.getBoundingClientRect();
          return r.width >= 14 && r.width <= 64 && r.height >= 14 && r.height <= 64 && fits(r, barBottom) && shown(svg) && reachable(svg);
        }) ?? null,
      );
      return found ? { el: found } : { error: 'No SVG icon the pointer can reach' };
    }
    case 'link-image': {
      const found = await sweep(() =>
        [...document.querySelectorAll('a img')].find((img) => {
          const r = img.getBoundingClientRect();
          return img.complete && img.naturalWidth > 32 && img.currentSrc && !img.currentSrc.startsWith('data:') && r.width >= 160 && r.height >= 100 && fits(r, barBottom) && shown(img);
        }) ?? null,
      );
      if (!found) return { error: 'No loaded image inside a link' };
      await centre(found);
      // The img itself: the picker's closest('picture,img,…') starts at the img.
      return { el: found, image: found };
    }
    case 'still-link-image': {
      // An image in a link that holds still: not in a marquee or carousel that moves on its own.
      const max = document.documentElement.scrollHeight;
      for (let y = 0; y < max; y += Math.round(vh * 0.8)) {
        window.scrollTo(0, y);
        await wait(450);
        for (const img of document.querySelectorAll('a img')) {
          const r = img.getBoundingClientRect();
          if (!(img.complete && img.naturalWidth > 32 && img.currentSrc && !img.currentSrc.startsWith('data:') && r.width >= 160 && r.height >= 100 && fits(r, barBottom) && shown(img))) continue;
          await wait(400);
          const b = img.getBoundingClientRect();
          if (Math.abs(b.left - r.left) > 0.5 || Math.abs(b.top - r.top) > 0.5) continue;
          await centre(img);
          return { el: img, image: img };
        }
      }
      return { error: 'No loaded image inside a link that holds still' };
    }
    case 'transform': {
      const found = await sweep(() =>
        [...document.querySelectorAll('body *')].find((e) => {
          const t = getComputedStyle(e).transform;
          if (t === 'none') return false;
          const m = new DOMMatrix(t);
          const turned = Math.abs(m.b) > 0.05 || Math.abs(m.c) > 0.05;
          const scaled = Math.abs(Math.hypot(m.a, m.b) - 1) > 0.05;
          const r = e.getBoundingClientRect();
          return (turned || scaled) && r.width >= 120 && r.height >= 80 && fits(r, barBottom) && shown(e) && reachable(e);
        }) ?? null,
      );
      if (!found) return { error: 'No turned or scaled element' };
      return { el: found, transform: getComputedStyle(found).transform };
    }
    case 'still-transform': {
      // A turned or scaled element that holds still, so the meant screenshot and the save show
      // the same thing. Candidates are gathered over the whole page first (some render only
      // when scrolled near), then each is centred and tested.
      const max = document.documentElement.scrollHeight;
      const candidates = new Set();
      for (let y = 0; y < max; y += Math.round(vh * 0.8)) {
        window.scrollTo(0, y);
        await wait(350);
        for (const e of document.querySelectorAll('body *')) {
          const t = getComputedStyle(e).transform;
          if (t === 'none') continue;
          const m = new DOMMatrix(t);
          const turned = Math.abs(m.b) > 0.05 || Math.abs(m.c) > 0.05;
          const scaled = Math.abs(Math.hypot(m.a, m.b) - 1) > 0.05;
          const r = e.getBoundingClientRect();
          if ((turned || scaled) && r.width >= 120 && r.height >= 80 && r.width <= vw && r.height <= vh - barBottom - 40 && shown(e)) candidates.add(e);
        }
        if (candidates.size > 40) break;
      }
      for (const e of candidates) {
        if (!e.isConnected) continue;
        await centre(e);
        const r = e.getBoundingClientRect();
        if (!fits(r, barBottom) || !shown(e) || !reachableSomewhere(e)) continue;
        if (e.getAnimations().some((a) => a.playState === 'running')) continue;
        await wait(400);
        const b = e.getBoundingClientRect();
        if (['left', 'top', 'width', 'height'].some((k) => Math.abs(r[k] - b[k]) > 0.5)) continue;
        return { el: e, transform: getComputedStyle(e).transform };
      }
      return { error: 'No turned or scaled element that holds still' };
    }
    case 'animation': {
      const found = await sweep(() => {
        for (const a of document.getAnimations()) {
          const el = a.effect?.target;
          if (a.playState !== 'running' || !(el instanceof Element) || a.effect.pseudoElement) continue;
          const r = el.getBoundingClientRect();
          if (r.width >= 30 && r.height >= 24 && r.width <= 900 && r.height <= 600 && fits(r, barBottom) && shown(el) && reachable(el)) return el;
        }
        return null;
      });
      if (!found) return { error: 'No element with a running animation' };
      const names = found.getAnimations().map((a) => a.animationName || a.id || a.constructor.name);
      return { el: found, animations: names };
    }
    case 'tall': {
      // Taller than the window, so it is stitched, and not at the left edge.
      const found = await sweep(() =>
        [...document.querySelectorAll('section, article, div')].find((e) => {
          const r = e.getBoundingClientRect();
          if (r.height < vh * 1.3 || r.height > vh * 3 || r.width < 500 || r.left < 8 || r.right > vw || r.top < barBottom || r.top > vh * 0.5 || !shown(e)) return false;
          const leaf = leafAt(r.left + r.width / 2, Math.min(vh - 4, r.top + 60));
          return Boolean(leaf && el_contains(e, leaf));
        }) ?? null,
      );
      return found ? { el: found } : { error: 'No part taller than the window away from the left edge' };
    }
    case 'sideways': {
      const table = [...document.querySelectorAll('table.wikitable')].sort((a, b) => b.getBoundingClientRect().width - a.getBoundingClientRect().width)[0];
      if (!table) return { error: 'No wide table' };
      table.scrollIntoView({ block: 'start', behavior: 'instant' });
      window.scrollBy(0, -barBottom - 80);
      await wait(300);
      const maxX = document.documentElement.scrollWidth - vw;
      if (maxX < 20) return { error: `The page does not scroll sideways (${document.documentElement.scrollWidth} in ${vw})` };
      window.scrollTo(maxX, window.scrollY);
      await wait(500);
      const cells = [...table.querySelectorAll('tr')].slice(0, 6).flatMap((tr) => [...tr.children]);
      const el = cells.filter((c) => fits(c.getBoundingClientRect(), barBottom) && reachable(c)).sort((a, b) => b.getBoundingClientRect().right - a.getBoundingClientRect().right)[0];
      return el ? { el, scrollX: window.scrollX } : { error: 'No table cell in view after scrolling sideways' };
    }
    default:
      return { error: `Unknown kind ${kind}` };
  }
}

/** What was meant, read from the element on the page. */
function describe(el) {
  const r = el.getBoundingClientRect();
  const cs = getComputedStyle(el);
  // The shadow reach, as the capture pads the preview: even on opposite sides.
  const split = (v) => {
    const out = [];
    let depth = 0;
    let start = 0;
    for (let i = 0; i < v.length; i++) {
      if (v[i] === '(') depth++;
      else if (v[i] === ')') depth--;
      else if (v[i] === ',' && depth === 0) {
        out.push(v.slice(start, i));
        start = i + 1;
      }
    }
    out.push(v.slice(start));
    return out.map((s) => s.trim()).filter(Boolean);
  };
  const pad = { top: 0, right: 0, bottom: 0, left: 0 };
  if (cs.boxShadow && cs.boxShadow !== 'none') {
    for (const s of split(cs.boxShadow)) {
      if (/\binset\b/.test(s)) continue;
      const n = s.replace(/[a-z-]+\([^)]*\)/gi, ' ').match(/-?\d*\.?\d+(?:px)?/g)?.map(parseFloat) ?? [];
      if (n.length < 2) continue;
      const [x = 0, y = 0, blur = 0, spread = 0] = n;
      const reach = Math.max(0, blur) + spread;
      pad.left = Math.max(pad.left, reach - x);
      pad.right = Math.max(pad.right, reach + x);
      pad.top = Math.max(pad.top, reach - y);
      pad.bottom = Math.max(pad.bottom, reach + y);
    }
  }
  const h = Math.ceil(Math.max(0, pad.left, pad.right));
  const v = Math.ceil(Math.max(0, pad.top, pad.bottom));
  let depth = 0;
  for (let p = el.parentElement; p && p !== document.body && p !== document.documentElement; p = p.parentElement) depth++;
  const img = el.tagName === 'IMG' ? el : el.querySelector?.('img');
  return {
    tag: el.tagName.toLowerCase(),
    id: el.id || '',
    classes: el.getAttribute('class') ?? '',
    text: (el.textContent ?? '').replace(/\s+/g, ' ').trim().slice(0, 60),
    fullText: (el.textContent ?? '').replace(/\s+/g, ' ').trim().slice(0, 4000),
    rect: { x: r.left, y: r.top, width: r.width, height: r.height },
    page: { x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height },
    scroll: { x: scrollX, y: scrollY },
    viewport: { width: innerWidth, height: innerHeight },
    dpr: devicePixelRatio,
    pad: { x: h, y: v },
    radius: cs.borderTopLeftRadius,
    depth,
    position: cs.position,
    image: img && (el.tagName === 'IMG' || el.tagName === 'PICTURE') ? { src: img.currentSrc, natural: { width: img.naturalWidth, height: img.naturalHeight }, objectFit: getComputedStyle(img).objectFit } : null,
  };
}

/** Hides fixed and sticky elements that are not the element, inside it or around it, as the capture does. */
function hideFloating(el) {
  const hidden = [];
  for (const f of document.body.querySelectorAll('*')) {
    if (f.hasAttribute('data-creativevault') || f.contains(el) || el.contains(f)) continue;
    const pos = getComputedStyle(f).position;
    if (pos === 'fixed' || pos === 'sticky') {
      hidden.push([f, f.style.getPropertyValue('visibility'), f.style.getPropertyPriority('visibility')]);
      f.style.setProperty('visibility', 'hidden', 'important');
    }
  }
  window.__cvAccuracyHidden = hidden;
  return hidden.length;
}
function showFloating() {
  for (const [f, value, priority] of window.__cvAccuracyHidden ?? []) {
    if (value) f.style.setProperty('visibility', value, priority);
    else f.style.removeProperty('visibility');
  }
  window.__cvAccuracyHidden = [];
}

/** The pointer spot and the number of ↑ presses that reach the element, as the picker sees the page. */
function planPick(el, { mode, point }) {
  const host = document.querySelector('[data-creativevault]');
  const stackAt = (x, y) => document.elementsFromPoint(x, y).filter((e) => e !== host);
  const r = el.getBoundingClientRect();
  const x0 = Math.max(r.left, 0) + 2;
  const x1 = Math.min(r.right, innerWidth) - 2;
  const y0 = Math.max(r.top, 0) + 2;
  const y1 = Math.min(r.bottom, innerHeight) - 2;
  const spots = [];
  if (point) {
    const p = point.getBoundingClientRect();
    spots.push({ x: p.left + p.width / 2, y: p.top + p.height / 2 });
  }
  spots.push({ x: (x0 + x1) / 2, y: (y0 + y1) / 2 });
  for (let i = 1; i < 8; i++) for (let j = 1; j < 8; j++) spots.push({ x: x0 + ((x1 - x0) * i) / 8, y: y0 + ((y1 - y0) * j) / 8 });
  const options = [];
  for (const s of spots) {
    const stack = stackAt(s.x, s.y);
    if (mode === 'image' || mode === 'icon') {
      // The picker takes the first picture in the stack (targetInStack): it must be this one.
      const media = stack.find((e) => ['IMG', 'PICTURE', 'VIDEO', 'CANVAS'].includes(e.tagName) || e instanceof SVGElement);
      if (media && (media === el || el.contains(media))) return { ...s, ups: 0 };
      continue;
    }
    // The picker takes the block around text (picking.ts blockAround), so start from there.
    const REPLACED = new Set(['IMG', 'SVG', 'svg', 'VIDEO', 'CANVAS', 'PICTURE', 'IFRAME', 'INPUT', 'BUTTON', 'SELECT', 'TEXTAREA', 'OBJECT', 'EMBED']);
    let leaf = stack[0];
    while (leaf && leaf.parentElement && leaf.parentElement !== document.body && !REPLACED.has(leaf.tagName) && getComputedStyle(leaf).display === 'inline') leaf = leaf.parentElement;
    if (!leaf || !(leaf === el || el.contains(leaf))) continue;
    let ups = 0;
    for (let e = leaf; e !== el; e = e.parentElement) ups++;
    // The heading spot comes first: the nested target is reached from it.
    if (point && options.length === 0 && s === spots[0]) return { ...s, ups };
    options.push({ ...s, ups });
  }
  options.sort((a, b) => a.ups - b.ups);
  return options[0] ?? null;
}

/** The picker's outline, read from the overlay (open shadow root in the test build). */
function outline() {
  const root = document.querySelector('[data-creativevault]')?.shadowRoot;
  const b = root?.querySelector('[data-testid="cv-highlight"]');
  if (!b?.isConnected) return null;
  const r = b.getBoundingClientRect();
  const label = root.querySelector('[data-testid="cv-label"]')?.textContent ?? '';
  return { x: r.left, y: r.top, width: r.width, height: r.height, label };
}

const near = (a, b, tolerance) => Math.abs(a - b) <= tolerance;
const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;
const normalise = (s) => (s ?? '').replace(/\s+/g, ' ').trim();

// Image work happens in a blank page of the same Chrome. -----------------------

async function imageSize(checker, b64, type) {
  return checker.evaluate(
    async ({ b64, type }) => {
      const img = new Image();
      img.src = `data:${type};base64,${b64}`;
      await img.decode();
      return { width: img.naturalWidth, height: img.naturalHeight };
    },
    { b64, type },
  );
}

/**
 * Shape and pixel likeness of a saved picture against the meant one: both
 * cut to the crops given and scaled to 64 px across, the saved one over the
 * meant one's background (transparent corners and icons). Similarity is one
 * minus the mean absolute difference; ncc is the correlation of lightness.
 */
async function compare(checker, input) {
  return checker.evaluate(async (a) => {
    const load = async (b64, type) => {
      const img = new Image();
      img.src = `data:${type};base64,${b64}`;
      await img.decode();
      return img;
    };
    const r = await load(a.ref, a.refType);
    const s = await load(a.saved, a.savedType);
    const rc = a.refCrop ?? { x: 0, y: 0, w: r.naturalWidth, h: r.naturalHeight };
    const sc = a.savedCrop ?? { x: 0, y: 0, w: s.naturalWidth, h: s.naturalHeight };
    const W = 64;
    const H = Math.max(4, Math.min(256, Math.round((W * rc.h) / rc.w)));
    const draw = (img, c, bg) => {
      const cv = document.createElement('canvas');
      cv.width = W;
      cv.height = H;
      const ctx = cv.getContext('2d', { willReadFrequently: true });
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, W, H);
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(img, c.x, c.y, c.w, c.h, 0, 0, W, H);
      return ctx.getImageData(0, 0, W, H).data;
    };
    const rp = draw(r, rc, '#ffffff');
    const sp = draw(s, sc, `rgb(${rp[0]}, ${rp[1]}, ${rp[2]})`);
    let mad = 0;
    const la = [];
    const lb = [];
    for (let i = 0; i < rp.length; i += 4) {
      mad += (Math.abs(rp[i] - sp[i]) + Math.abs(rp[i + 1] - sp[i + 1]) + Math.abs(rp[i + 2] - sp[i + 2])) / 3;
      la.push(0.2126 * rp[i] + 0.7152 * rp[i + 1] + 0.0722 * rp[i + 2]);
      lb.push(0.2126 * sp[i] + 0.7152 * sp[i + 1] + 0.0722 * sp[i + 2]);
    }
    const n = la.length;
    const ma = la.reduce((x, y) => x + y, 0) / n;
    const mb = lb.reduce((x, y) => x + y, 0) / n;
    let cov = 0;
    let va = 0;
    let vb = 0;
    for (let i = 0; i < n; i++) {
      cov += (la[i] - ma) * (lb[i] - mb);
      va += (la[i] - ma) ** 2;
      vb += (lb[i] - mb) ** 2;
    }
    return {
      refAspect: rc.w / rc.h,
      savedAspect: sc.w / sc.h,
      similarity: 1 - mad / n / 255,
      ncc: va > 0 && vb > 0 ? cov / Math.sqrt(va * vb) : va === vb ? 1 : 0,
      refStd: Math.sqrt(va / n),
      savedStd: Math.sqrt(vb / n),
    };
  }, input);
}

/** A window screenshot cut to a rectangle in CSS pixels, as a PNG (base64). */
async function cropTo(checker, b64, rect, viewport) {
  return checker.evaluate(
    async ({ b64, rect, viewport }) => {
      const img = new Image();
      img.src = `data:image/png;base64,${b64}`;
      await img.decode();
      const k = img.naturalWidth / viewport.width;
      const cv = document.createElement('canvas');
      cv.width = Math.max(1, Math.round(rect.width * k));
      cv.height = Math.max(1, Math.round(rect.height * k));
      cv.getContext('2d').drawImage(img, rect.x * k, rect.y * k, rect.width * k, rect.height * k, 0, 0, cv.width, cv.height);
      return cv.toDataURL('image/png').split(',')[1];
    },
    { b64, rect, viewport },
  );
}

/** Meant, saved preview and screenshot.png with the box drawn on it, side by side, as a PNG. */
async function sideBySide(checker, input) {
  return checker.evaluate(async (a) => {
    const load = async (b64, type) => {
      if (!b64) return null;
      const img = new Image();
      img.src = `data:${type};base64,${b64}`;
      await img.decode();
      return img;
    };
    const panels = [
      { title: 'Meant: element screenshot', img: await load(a.ref, a.refType) },
      { title: 'Saved: preview.webp', img: await load(a.preview, 'image/webp') },
      { title: 'Saved: screenshot.png and box', img: await load(a.shot, 'image/png'), box: a.box },
    ];
    const P = 440;
    const G = 16;
    const top = 64;
    const cv = document.createElement('canvas');
    cv.width = panels.length * P + (panels.length + 1) * G;
    cv.height = top + P + G;
    const ctx = cv.getContext('2d');
    ctx.fillStyle = '#f4f4f5';
    ctx.fillRect(0, 0, cv.width, cv.height);
    ctx.fillStyle = '#18181b';
    ctx.font = '600 16px -apple-system, system-ui, sans-serif';
    ctx.fillText(a.title, G, 26);
    panels.forEach((p, i) => {
      const x = G + i * (P + G);
      ctx.fillStyle = '#3f3f46';
      ctx.font = '13px -apple-system, system-ui, sans-serif';
      ctx.fillText(p.title, x, 52);
      ctx.fillStyle = '#e4e4e7';
      ctx.fillRect(x, top, P, P);
      if (!p.img) {
        ctx.fillStyle = '#71717a';
        ctx.fillText('none', x + 12, top + 24);
        return;
      }
      const k = Math.min(P / p.img.naturalWidth, P / p.img.naturalHeight);
      const w = p.img.naturalWidth * k;
      const h = p.img.naturalHeight * k;
      const ox = x + (P - w) / 2;
      const oy = top + (P - h) / 2;
      ctx.drawImage(p.img, ox, oy, w, h);
      if (p.box) {
        const s = k * p.box.scale;
        ctx.strokeStyle = '#e11d48';
        ctx.lineWidth = 2;
        ctx.strokeRect(ox + p.box.x * s, oy + p.box.y * s, p.box.width * s, p.box.height * s);
      }
    });
    return cv.toDataURL('image/png').split(',')[1];
  }, input);
}

// The run. ---------------------------------------------------------------------------

const chrome = await startChrome({ out: OUT, host: HOST, space: SPACE });
const { context, worker, spaceDir } = chrome;
console.log(`Chrome ${chrome.browser.version()}, extension ${chrome.version}, host ${HOST}`);
const checker = await context.newPage();
const results = [];

const folders = () => new Set(readdirSync(spaceDir).filter((f) => existsSync(join(spaceDir, f, 'save.json'))));

/** The file at an address, read by the extension's worker (which may read any origin in this run). */
const fetchFile = (url) =>
  worker.evaluate(async (url) => {
    const r = await fetch(url, { credentials: 'omit' });
    if (!r.ok) return null;
    const bytes = new Uint8Array(await r.arrayBuffer());
    let binary = '';
    for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    return { type: (r.headers.get('content-type') ?? '').split(';')[0], b64: btoa(binary), bytes: bytes.length };
  }, url);

/** The visible tab as Chrome captures it, PNG base64. */
const chromeCapture = async (page) => {
  await page.bringToFront();
  const tabId = await chrome.tabIdOf(page);
  return worker.evaluate(async (tabId) => {
    const tab = await chrome.tabs.get(tabId);
    const url = await chrome.tabs.captureVisibleTab(tab.windowId, { format: 'png' });
    return url.split(',')[1];
  }, tabId);
};

/** The saved element in code/index.html: inside the ancestor wrappers for a part, the first element for an image or icon. */
const savedRoot = (html, depth, part) =>
  checker.evaluate(
    ({ html, depth, part }) => {
      const doc = new DOMParser().parseFromString(html, 'text/html');
      let el = doc.body.firstElementChild;
      if (part) for (let i = 0; i < depth && el; i++) el = el.firstElementChild;
      if (!el) return null;
      return {
        tag: el.tagName.toLowerCase(),
        id: el.id || '',
        classes: el.getAttribute('class') ?? '',
        text: (el.textContent ?? '').replace(/\s+/g, ' ').trim().slice(0, 60),
      };
    },
    { html, depth, part },
  );

let page = null;
let pageSite = null;
for (const target of RUN) {
  const mode = target.mode ?? 'section';
  const result = { id: target.id, site: target.site, what: target.what, mode, checks: {}, notes: [] };
  results.push(result);
  const fail = (why) => {
    result.ok = false;
    result.error = why;
    console.log(`FAIL ${target.id.padEnd(22)} ${why}`);
  };
  try {
    // One tab per site, reused by its targets.
    if (pageSite !== target.site) {
      await page?.close().catch(() => undefined);
      page = await context.newPage();
      pageSite = target.site;
      await page.goto(SITES[target.site], { waitUntil: 'domcontentloaded', timeout: 45000 });
      await page.waitForLoadState('load', { timeout: 20000 }).catch(() => undefined);
      await sleep(2500);
      await chrome.declineCookies(page);
      if (target.zoom) await chrome.setZoom(page, target.zoom);
    }
    result.url = page.url();
    // Out of the way, so nothing on the page shows its hover state.
    await page.mouse.move(2, 2);

    // 1. What is meant.
    const found = await page.evaluateHandle(findTarget, target.find);
    const error = await (await found.getProperty('error')).jsonValue();
    if (error) {
      fail(`No target: ${error}`);
      continue;
    }
    const el = (await found.getProperty('el')).asElement();
    const pointHandle = (await found.getProperty('point')).asElement();
    for (const key of ['transform', 'animations', 'scrollX', 'under', 'nested']) {
      const v = await (await found.getProperty(key)).jsonValue();
      if (v !== undefined) result.notes.push(`${key}: ${JSON.stringify(v)}`);
    }
    await sleep(600);
    const meant = await el.evaluate(describe);
    result.meant = meant;

    // The element screenshot, with the fixed and sticky elements around it hidden.
    await el.evaluate(hideFloating);
    await sleep(150);
    const fitsWindow = meant.rect.y >= 0 && meant.rect.y + meant.rect.height <= meant.viewport.height && meant.rect.x >= 0 && meant.rect.x + meant.rect.width <= meant.viewport.width;
    const refPath = join(REFS, `${target.id}.png`);
    // A screenshot of the window, cut to the element here: Playwright's own clip
    // does not follow browser zoom. A part taller than the window is taken from the full page.
    // Under browser zoom Playwright's screenshot shows a scaled corner of the page, so
    // there the window comes from Chrome's captureVisibleTab, read by the runner itself.
    const windowShot = target.zoom ? await chromeCapture(page) : (await page.screenshot({ animations: 'allow' })).toString('base64');
    const refBuffer = fitsWindow
      ? Buffer.from(await cropTo(checker, windowShot, meant.rect, meant.viewport), 'base64')
      : await page.screenshot({ fullPage: true, clip: { x: meant.page.x, y: meant.page.y, width: meant.rect.width, height: meant.rect.height }, animations: 'allow' });
    writeFileSync(refPath, refBuffer);
    await page.evaluate(showFloating);
    // Back where the person was, in case the screenshot scrolled.
    await page.evaluate(({ x, y }) => window.scrollTo({ left: x, top: y, behavior: 'instant' }), meant.scroll);
    await sleep(300);
    const ref = refBuffer.toString('base64');

    // 2. Pick it as a person does.
    await chrome.runFromPopup(page, 'pick');
    await page.getByTestId('cv-bar').waitFor({ timeout: 15000 });
    if (mode !== 'section') await page.keyboard.press(MODE_KEY[mode]);
    await sleep(200);
    const plan = await el.evaluate(planPick, { mode, point: pointHandle });
    if (!plan) {
      fail('No spot on the element the pointer can reach');
      await page.keyboard.press('Escape');
      continue;
    }
    result.pick = { x: round(plan.x, 0), y: round(plan.y, 0), ups: plan.ups };
    await page.mouse.move(plan.x, plan.y, { steps: 5 });
    await sleep(350);
    for (let i = 0; i < plan.ups; i++) {
      await page.keyboard.press('ArrowUp');
      await sleep(90);
    }
    // The outline glides on a spring; wait until it stops.
    let shown = null;
    for (let i = 0; i < 30; i++) {
      await sleep(120);
      const now = await page.evaluate(outline);
      if (shown && now && ['x', 'y', 'width', 'height'].every((k) => near(now[k], shown[k], 0.3))) break;
      shown = now;
    }
    const nowRect = await el.evaluate((e) => {
      const r = e.getBoundingClientRect();
      return { x: r.left, y: r.top, width: r.width, height: r.height };
    });
    const outlined =
      shown &&
      near(shown.x, nowRect.x - OUTSET, 1.5) &&
      near(shown.y, nowRect.y - OUTSET, 1.5) &&
      near(shown.width, nowRect.width + OUTSET * 2, 1.5) &&
      near(shown.height, nowRect.height + OUTSET * 2, 1.5);
    result.checks.picker = { ok: Boolean(outlined), outline: shown, element: nowRect };
    if (!shown) {
      // Nothing outlined: say what is under the pointer there.
      result.stack = await page.evaluate(({ x, y }) => {
        const host = document.querySelector('[data-creativevault]');
        return document.elementsFromPoint(x, y).filter((e) => e !== host).slice(0, 6).map((e) => `${e.tagName.toLowerCase()}${e.id ? `#${e.id}` : ''}.${[...e.classList].slice(0, 2).join('.')}`);
      }, plan);
      fail(`The picker outlines nothing at ${Math.round(plan.x)}, ${Math.round(plan.y)} (under it: ${result.stack.join(' > ')})`);
      await page.screenshot({ path: join(OUT, `fail-${target.id}.png`) }).catch(() => undefined);
      continue;
    }
    if (!outlined) result.notes.push(`The outline is not on the element: ${JSON.stringify(shown)} vs ${JSON.stringify(nowRect)}`);
    const before = folders();
    await page.keyboard.press('Enter');
    await chrome.saveTo(page);
    const told = await chrome.outcome(page);
    result.told = told.text;
    await sleep(600);
    const added = [...folders()].filter((f) => !before.has(f));
    if (added.length !== 1) {
      fail(`Expected one new save, found ${added.length} (${told.text})`);
      await page.screenshot({ path: join(OUT, `fail-${target.id}.png`) }).catch(() => undefined);
      await page.keyboard.press('Escape').catch(() => undefined);
      await page.keyboard.press('Escape').catch(() => undefined);
      continue;
    }
    const dir = join(spaceDir, added[0]);
    result.folder = dir;
    const save = JSON.parse(readFileSync(join(dir, 'save.json'), 'utf8'));
    result.saved = { kind: save.kind, title: save.title, box: save.box ?? null, files: save.files ?? {} };

    // 3. What landed in the library, against what was meant.
    // The box: size, and where it is when the save says.
    const box = save.box ?? {};
    const sizeOk = near(box.width ?? -1, meant.rect.width, 1.5) && near(box.height ?? -1, meant.rect.height, 1.5);
    const hasPlace = ['x', 'y', 'scrollX', 'scrollY', 'viewportWidth', 'viewportHeight'].every((k) => typeof box[k] === 'number');
    const fixed = meant.position === 'fixed' || meant.position === 'sticky';
    const placeOk =
      hasPlace &&
      (fixed
        ? near(box.x, meant.rect.x, 2) && near(box.y, meant.rect.y, 2)
        : near(box.x + box.scrollX, meant.page.x, 2) && near(box.y + box.scrollY, meant.page.y, 2));
    result.checks.box = {
      ok: sizeOk && placeOk,
      size: sizeOk,
      place: hasPlace ? placeOk : 'save.json has no position',
      saved: box,
      meant: { ...meant.page, viewport: meant.viewport, scroll: meant.scroll },
    };

    // The root element of code/index.html.
    const htmlPath = join(dir, 'code', 'index.html');
    if (existsSync(htmlPath)) {
      const part = save.kind === 'section' || save.kind === 'motion';
      const root = await savedRoot(readFileSync(htmlPath, 'utf8'), meant.depth, part);
      // Live counters tick between the two readings: digits do not count.
      const digits = (t) => (t ?? '').replace(/\d/g, '0');
      const textOk = root && (digits(root.text) === digits(meant.text) || (root.text && digits(meant.fullText).includes(digits(root.text).slice(0, 40))) || (!root.text && !meant.text));
      // cv-N classes are added on purpose: the computed CSS (used when the page's CSS is on another origin) targets them.
      const ownClasses = normalise((root?.classes ?? '').replace(/(^|\s)cv-\d+(?=\s|$)/g, ' '));
      const ok = Boolean(root && root.tag === meant.tag && root.id === meant.id && ownClasses === normalise(meant.classes) && textOk);
      if (root && ownClasses !== normalise(root.classes)) result.notes.push('code/index.html adds cv-N classes, the hooks of the computed CSS');
      result.checks.code = { ok, saved: root, meant: { tag: meant.tag, id: meant.id, classes: meant.classes, text: meant.text } };
      if (root && root.text !== meant.text && textOk) result.notes.push('code/index.html leaves hidden text out; the text it keeps is the element’s');
    } else result.checks.code = { ok: mode === 'image' || mode === 'icon', saved: null, note: 'no code/index.html' };

    // preview.webp against the element screenshot, the shadow margin cut away.
    const previewPath = join(dir, 'preview.webp');
    const preview = existsSync(previewPath) ? readFileSync(previewPath).toString('base64') : null;
    if (preview) {
      const size = await imageSize(checker, preview, 'image/webp');
      const k = size.width / (meant.rect.width + meant.pad.x * 2);
      const crop = { x: meant.pad.x * k, y: meant.pad.y * k, w: size.width - 2 * meant.pad.x * k, h: size.height - 2 * meant.pad.y * k };
      let cmp = await compare(checker, { ref, refType: 'image/png', saved: preview, savedType: 'image/webp', savedCrop: crop });
      let against = 'element screenshot';
      // An image save previews the original file: compare with that file too.
      if (meant.image?.src) {
        const file = await fetchFile(meant.image.src);
        if (file) {
          const vsFile = await compare(checker, { ref: file.b64, refType: file.type || 'image/jpeg', saved: preview, savedType: 'image/webp' });
          if (vsFile.similarity > cmp.similarity) {
            cmp = vsFile;
            against = 'original file';
          }
          const imageFile = readdirSync(dir).find((f) => f.startsWith('image.'));
          if (imageFile) {
            const same = createHash('sha256').update(readFileSync(join(dir, imageFile))).digest('hex') === createHash('sha256').update(Buffer.from(file.b64, 'base64')).digest('hex');
            result.checks.imageFile = { ok: same, file: imageFile, note: same ? 'the same bytes as the page serves' : 'differs from the file at currentSrc' };
          } else result.checks.imageFile = { ok: false, file: null, note: 'no image.<ext>' };
        }
      }
      const shapeOk = Math.abs(cmp.savedAspect / cmp.refAspect - 1) <= 0.04;
      const min = target.loose ? 0.8 : 0.9;
      // A flat picture against a busy one is a mismatch even when the average colour is close.
      const sameDetail = Math.abs(cmp.refStd - cmp.savedStd) <= Math.max(6, 0.5 * Math.max(cmp.refStd, cmp.savedStd));
      const pixelsOk = cmp.similarity >= min && sameDetail && (cmp.ncc >= (target.loose ? 0.3 : 0.6) || (cmp.refStd < 8 && cmp.savedStd < 8));
      result.checks.preview = { ok: shapeOk && pixelsOk, against, size, shape: round(cmp.savedAspect / cmp.refAspect, 3), similarity: round(cmp.similarity, 3), ncc: round(cmp.ncc, 3) };
    } else result.checks.preview = { ok: false, note: 'no preview.webp' };

    // screenshot.png: the visible page, and the box cut out of it is the element.
    const shotPath = join(dir, 'screenshot.png');
    const shot = existsSync(shotPath) ? readFileSync(shotPath).toString('base64') : null;
    let drawn = null;
    if (shot) {
      const size = await imageSize(checker, shot, 'image/png');
      const scale = hasPlace ? size.width / box.viewportWidth : meant.dpr;
      const isPage = hasPlace
        ? near(size.width / scale, box.viewportWidth, 2) && near(size.height / scale, box.viewportHeight, 2)
        : near(size.width / meant.dpr, meant.viewport.width, 2) && near(size.height / meant.dpr, meant.viewport.height, 2);
      const check = { size, isVisiblePage: isPage };
      if (hasPlace) {
        drawn = { x: box.x, y: box.y, width: box.width, height: box.height, scale };
        // The part of the box inside the screenshot, against the same part of the element screenshot.
        const x0 = Math.max(0, box.x);
        const y0 = Math.max(0, box.y);
        const x1 = Math.min(box.viewportWidth, box.x + box.width);
        const y1 = Math.min(box.viewportHeight, box.y + box.height);
        if (x1 - x0 >= 8 && y1 - y0 >= 8) {
          const refSize = await imageSize(checker, ref, 'image/png');
          const rk = refSize.width / box.width;
          const cmp = await compare(checker, {
            ref,
            refType: 'image/png',
            refCrop: { x: (x0 - box.x) * rk, y: (y0 - box.y) * rk, w: (x1 - x0) * rk, h: (y1 - y0) * rk },
            saved: shot,
            savedType: 'image/png',
            savedCrop: { x: x0 * scale, y: y0 * scale, w: (x1 - x0) * scale, h: (y1 - y0) * scale },
          });
          check.similarity = round(cmp.similarity, 3);
          check.ncc = round(cmp.ncc, 3);
          // Under a fixed header the screenshot shows the header over the element, as the page did.
          const min = target.loose || target.find === 'under-header' ? 0.75 : 0.88;
          const sameDetail = Math.abs(cmp.refStd - cmp.savedStd) <= Math.max(6, 0.5 * Math.max(cmp.refStd, cmp.savedStd));
          check.boxOnElement = cmp.similarity >= min && sameDetail && (cmp.ncc >= (target.loose || target.find === 'under-header' ? 0.2 : 0.5) || (cmp.refStd < 8 && cmp.savedStd < 8));
        } else check.boxOnElement = false;
      }
      check.ok = isPage && check.boxOnElement === true;
      result.checks.screenshot = check;
    } else result.checks.screenshot = { ok: false, note: 'no screenshot.png' };

    const picture = await sideBySide(checker, { title: `${target.id}: ${target.what}`, ref, refType: 'image/png', preview, shot, box: drawn });
    result.sideBySide = join(SHOTS, `${String(results.length).padStart(2, '0')}-${target.id}.png`);
    writeFileSync(result.sideBySide, Buffer.from(picture, 'base64'));

    result.ok = Object.values(result.checks).every((c) => c.ok);
    const flag = (c) => (c === undefined ? '  ' : c.ok ? 'ok' : 'NO');
    console.log(
      `${result.ok ? 'ok  ' : 'FAIL'} ${target.id.padEnd(22)} picker ${flag(result.checks.picker)} box ${flag(result.checks.box)} code ${flag(result.checks.code)} preview ${flag(result.checks.preview)} ${result.checks.preview.similarity ?? ''} screenshot ${flag(result.checks.screenshot)} ${result.checks.screenshot.similarity ?? ''}`,
    );
    for (const n of result.notes) console.log(`       ${n}`);
  } catch (e) {
    fail(e.message.split('\n')[0]);
    await page?.screenshot({ path: join(OUT, `fail-${target.id}.png`) }).catch(() => undefined);
  } finally {
    // Leave nothing open for the next target.
    await page?.keyboard.press('Escape').catch(() => undefined);
    await page?.keyboard.press('Escape').catch(() => undefined);
    await sleep(500);
  }
}

writeFileSync(join(OUT, 'accuracy.json'), `${JSON.stringify({ chrome: chrome.browser.version(), host: HOST, results }, null, 2)}\n`);
console.log(`\n${results.filter((r) => r.ok).length} of ${results.length} targets saved exactly. Report: ${join(OUT, 'accuracy.json')}, pictures: ${SHOTS}`);
await chrome.close();
process.exit(results.every((r) => r.ok) ? 0 : 1);
