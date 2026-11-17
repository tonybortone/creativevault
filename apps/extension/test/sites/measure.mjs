// What the runs on real pages measure, shared by accuracy.mjs and
// notion-hero.mjs: what is meant (read from the element on the page), where
// the pointer goes and how many times ↑ is pressed to reach it, the picker's
// outline, and picture sizes, crops and likeness worked out in a blank page of
// the same Chrome. The functions passed to page.evaluate are self contained.

/** What was meant, read from the element on the page. */
export function describe(el) {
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
export function hideFloating(el) {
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
export function showFloating() {
  for (const [f, value, priority] of window.__cvAccuracyHidden ?? []) {
    if (value) f.style.setProperty('visibility', value, priority);
    else f.style.removeProperty('visibility');
  }
  window.__cvAccuracyHidden = [];
}

/** The pointer spot and the number of ↑ presses that reach the element, as the picker sees the page. */
export function planPick(el, { mode, point }) {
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
export function outline() {
  const root = document.querySelector('[data-creativevault]')?.shadowRoot;
  const b = root?.querySelector('[data-testid="cv-highlight"]');
  if (!b?.isConnected) return null;
  const r = b.getBoundingClientRect();
  const label = root.querySelector('[data-testid="cv-label"]')?.textContent ?? '';
  return { x: r.left, y: r.top, width: r.width, height: r.height, label };
}

export const near = (a, b, tolerance) => Math.abs(a - b) <= tolerance;
export const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;
export const normalise = (s) => (s ?? '').replace(/\s+/g, ' ').trim();

// Image work happens in a blank page of the same Chrome. -----------------------

export async function imageSize(checker, b64, type) {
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
export async function compare(checker, input) {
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
export async function cropTo(checker, b64, rect, viewport) {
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
