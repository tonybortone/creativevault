// Content side of screenshots: scrolls the part into view, moves or hides
// our UI where a capture would see it (and only for that capture) and asks
// the background to capture. A picture of the whole window has all of our UI
// out of it, so a save takes its pictures before its card comes on screen. A part taller than the window is drawn whole
// by Chrome in one render, with nothing scrolled; when Chrome will not lend
// its debugger, it is stitched screen by screen instead.
//
// A part gives two images and a box. preview.webp is the element alone,
// without the fixed headers or banners that cover it. screenshot.png is the
// visible tab as it was at that moment, headers and all, and the box says
// where the element is on it (SaveBox), so the app can outline it there.

import { rectInTop, styleOf } from './frames';
import { centredClip, cornerRadii, expandRect, noInsets, overlaps, pageClip, shadowExtents, symmetric, type Insets } from '../shared/crop';
import { CAPTURE_GAP_MS, TAB_LEFT, type Corners, type PlacedBox, type Rect, type ShotReply, type ToBackground, type ViewReply } from '../shared/messages';
import { nextFrame, wait } from '../ui/dom';
import { send as toBackground } from './instance';
import { columnOf } from './ui/shotPlan';

const MAX_HEIGHT = 12000; // CSS pixels; taller parts are cut at this height.
const SETTLE_MS = 120;
/** Content in a tall part that loads when scrolled to gets this long to load before the one render capture. */
const LOAD_MS = 1500;
/** Between the steps of the scroll through: a frame to paint, and a moment for loaders to start. */
const STEP_MS = 60;

function send<T>(message: ToBackground): Promise<T> {
  return toBackground<T>(message);
}

async function settle() {
  await nextFrame();
  await nextFrame();
  await wait(SETTLE_MS);
}

/**
 * Makes a tall part's content load before the one render capture, which
 * itself never scrolls. Pictures and frames marked loading="lazy" turn eager;
 * then the part is scrolled through once, a window at a time, for loaders
 * that watch the scroll (an IntersectionObserver swapping in a picture), and
 * put back exactly where it was, so whatever moves with the scroll moves
 * back. Waits for those pictures and frames, for a moment at most. Returns
 * the undo for the loading attributes.
 */
async function loadTallPart(part: Element, isLeft: () => boolean): Promise<() => void> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  const lazy = [...part.querySelectorAll<HTMLImageElement | HTMLIFrameElement>('img[loading="lazy"], iframe[loading="lazy"]')];
  const had = lazy.map((e) => e.getAttribute('loading'));
  const frames = lazy
    .filter((e): e is HTMLIFrameElement => e instanceof HTMLIFrameElement)
    .map((f) => new Promise<void>((resolve) => f.addEventListener('load', () => resolve(), { once: true })));
  for (const e of lazy) e.setAttribute('loading', 'eager');
  const undo = () =>
    lazy.forEach((e, i) => {
      const value = had[i];
      if (value === null || value === undefined) e.removeAttribute('loading');
      else e.setAttribute('loading', value);
    });

  const r = rectInTop(part);
  const bottom = startY + Math.min(r.bottom, r.top + MAX_HEIGHT);
  const last = bottom - window.innerHeight;
  if (last > startY) {
    const step = Math.max(200, Math.round(window.innerHeight * 0.9));
    for (let y = startY + step; !isLeft(); y += step) {
      scrollToY(Math.min(y, last), startX);
      await nextFrame();
      await wait(STEP_MS);
      if (y >= last) break;
    }
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
  }
  const pictures = [...part.querySelectorAll('img')].filter((img) => !img.complete).map((img) => img.decode().catch(() => undefined));
  await Promise.race([Promise.all([...pictures, ...frames]), wait(LOAD_MS)]);
  await settle();
  return undo;
}

function scrollToY(y: number, x: number = window.scrollX) {
  window.scrollTo({ left: x, top: y, behavior: 'instant' as ScrollBehavior });
}

/**
 * Fixed and sticky elements that would cover the part: for a part, those
 * outside it; for the whole page, all of them.
 */
function floatingElements(part: Element, wholePage: boolean): HTMLElement[] {
  const out: HTMLElement[] = [];
  for (const el of document.body?.querySelectorAll<HTMLElement>('*') ?? []) {
    if (el.hasAttribute('data-creativevault')) continue;
    if (!wholePage && (part.contains(el) || el.contains(part))) continue;
    const pos = getComputedStyle(el).position;
    if (pos === 'fixed' || pos === 'sticky') out.push(el);
  }
  return out;
}

/** Captures holding the page's scrollbar hidden, and how to put it back when the last one ends. */
let scrollbarHolds = 0;
let restoreScrollbars: (() => void) | null = null;

/**
 * Removes an inline style property, and the style attribute with it when the
 * element had none before. The attribute is read first: Chrome writes a
 * changed inline style back to the attribute lazily, and removed before that,
 * an empty style="" would come back.
 */
function restoreStyle(el: Element & ElementCSSInlineStyle, property: string, value: string, priority: string, hadStyle: boolean) {
  if (value) el.style.setProperty(property, value, priority);
  else el.style.removeProperty(property);
  if (!hadStyle && el.style.length === 0) {
    el.getAttribute('style');
    el.removeAttribute('style');
  }
}

/**
 * Hides the page's own scrollbars while a capture runs, so none is drawn into
 * a picture: an overlay scrollbar shows over the page while it scrolls, which
 * a stitched capture does screen by screen. Only overlay scrollbars, which
 * take no room; a classic one sits beside the page, and every clip stops at
 * the page's edge (pageSize). Set on the <html> element's own style, which a
 * page's Content Security Policy allows. Captures that overlap share one hold:
 * the first records the page's own value and the last one put it back.
 * Returns the undo, which does nothing after its first call. Exported for tests.
 */
export function hidePageScrollbars(doc: Document = document, win: Window = window): () => void {
  const root = doc.documentElement;
  if (!root) return () => {};
  if (scrollbarHolds === 0) {
    const overlay = win.innerWidth - root.clientWidth <= 0 && win.innerHeight - root.clientHeight <= 0;
    if (!overlay) return () => {};
    const hadStyle = root.hasAttribute('style');
    const value = root.style.getPropertyValue('scrollbar-width');
    const priority = root.style.getPropertyPriority('scrollbar-width');
    root.style.setProperty('scrollbar-width', 'none', 'important');
    restoreScrollbars = () => restoreStyle(root, 'scrollbar-width', value, priority, hadStyle);
  }
  scrollbarHolds++;
  let released = false;
  return () => {
    if (released) return;
    released = true;
    scrollbarHolds--;
    if (scrollbarHolds === 0) {
      restoreScrollbars?.();
      restoreScrollbars = null;
    }
  };
}

/**
 * The part of the window the page shows: the window without a classic
 * scrollbar (documentElement.clientWidth and clientHeight). Every clip stops
 * there, so a classic scrollbar never enters a picture. A capture's bitmap is
 * still the whole window, so its scale comes from innerWidth (viewportWidth).
 */
export function pageSize(doc: Document = document, win: Window = window): { width: number; height: number } {
  // In quirks mode the body, not <html>, is the page's scroller.
  const root = doc.compatMode === 'BackCompat' ? (doc.body ?? doc.documentElement) : doc.documentElement;
  const width = root?.clientWidth || win.innerWidth;
  const height = root?.clientHeight || win.innerHeight;
  return { width: Math.min(width, win.innerWidth), height: Math.min(height, win.innerHeight) };
}

/** Where the element is in the window now, which is where it is on a capture taken now (SaveBox). */
export function placeOnView(el: Element): PlacedBox {
  // In the top window, also for a picture inside a frame from this site.
  const r = rectInTop(el);
  return {
    x: r.left,
    y: r.top,
    width: r.width,
    height: r.height,
    scrollX: window.scrollX,
    scrollY: window.scrollY,
    viewportWidth: window.innerWidth,
    viewportHeight: window.innerHeight,
  };
}

/**
 * The part of an area, in page coordinates, that is the page: never wider
 * than its content or the window's page area (pageSize), so a classic
 * scrollbar beside the page is never in it.
 */
export function onPage(area: Rect, doc: Document = document, win: Window = window): Rect {
  const root = doc.documentElement;
  const view = pageSize(doc, win);
  const width = Math.max(root?.scrollWidth ?? 0, view.width);
  const height = Math.max(root?.scrollHeight ?? 0, view.height);
  const x = Math.min(Math.max(0, area.x), width);
  const y = Math.min(Math.max(0, area.y), height);
  return { x, y, width: Math.max(0, Math.min(area.x + area.width, width) - x), height: Math.max(0, Math.min(area.y + area.height, height) - y) };
}

const PLACE = ['position', 'top', 'right', 'bottom', 'left'] as const;

/** Sets inline styles for a capture; the undo puts back exactly what the element had, attribute and all. */
function holdStyles(el: HTMLElement, values: Partial<Record<string, string>>): () => void {
  const hadStyle = el.hasAttribute('style');
  const before = Object.keys(values).map((p) => [p, el.style.getPropertyValue(p), el.style.getPropertyPriority(p)] as const);
  for (const [p, v] of Object.entries(values)) if (v !== undefined) el.style.setProperty(p, v, 'important');
  return () => {
    for (const [p, value, priority] of before) restoreStyle(el, p, value, priority, true);
    if (!hadStyle && el.style.length === 0) {
      el.getAttribute('style');
      el.removeAttribute('style');
    }
  };
}

/**
 * For an area taller than the window, with the page scrolled to the area's
 * top. Fixed elements are hidden: they would sit over the area or repeat down
 * it. A sticky element that belongs inside the area (its place in the page is
 * in it: a table head, a sidebar) is held where it shows now, so the one
 * render or the stitch draws it once, there, and leaves no gap; any other
 * sticky element is hidden. Holding it is position relative with offsets,
 * which takes the same room in the page. Returns the undo. Exported for tests.
 */
export function holdFloatingFor(area: Rect): () => void {
  const undo: (() => void)[] = [];
  const floating = floatingElements(document.documentElement, true).map((el) => {
    const cs = getComputedStyle(el);
    return { el, sticky: cs.position === 'sticky', bottom: parseFloat(cs.bottom), now: el.getBoundingClientRect() };
  });
  for (const { el, sticky, bottom, now } of floating) {
    if (sticky) {
      const release = holdStyles(el, { position: 'relative', top: 'auto', right: 'auto', bottom: 'auto', left: 'auto' });
      const own = el.getBoundingClientRect();
      const place = { x: own.x + window.scrollX, y: own.y + window.scrollY, width: own.width, height: own.height };
      const inside = overlaps(place, area) && own.width > 0 && own.height > 0;
      if (inside) {
        el.style.setProperty('top', `${stuckOffset(now.y - own.y, place, area, bottom)}px`, 'important');
        el.style.setProperty('left', `${now.x - own.x}px`, 'important');
        undo.push(release);
        continue;
      }
      release();
    }
    undo.push(holdStyles(el, { visibility: 'hidden' }));
  }
  return () => undo.splice(0).reverse().forEach((fn) => fn());
}

/**
 * How far a sticky element sits from its place in a window as tall as the
 * area, from how far it sits now (moved, with the page at the area's top).
 * Stuck by its top, it is where a window starting at the area puts it. Stuck
 * by its bottom, it was pulled up to the bottom of this shorter window: a
 * window as tall as the area pulls it up only as far as the area's bottom,
 * and not at all while its place is inside. Exported for tests.
 */
export function stuckOffset(moved: number, place: Rect, area: Rect, bottom: number): number {
  if (moved >= 0) return moved;
  if (!Number.isFinite(bottom)) return 0;
  return Math.max(moved, Math.min(0, area.y + area.height - bottom - (place.y + place.height)));
}

/** Fixed or sticky elements that are painted over this area of the window. */
function covering(floating: HTMLElement[], area: Rect): HTMLElement[] {
  return floating.filter((f) => {
    const cs = getComputedStyle(f);
    if (cs.visibility === 'hidden' || cs.display === 'none' || Number(cs.opacity) === 0) return false;
    const r = f.getBoundingClientRect();
    return overlaps({ x: r.left, y: r.top, width: r.width, height: r.height }, area);
  });
}

export interface ShotOptions {
  /**
   * Readies our UI for one capture that saves these rectangles of the
   * window: only what would be in them leaves the screen. With none, the
   * capture is the whole window and all of our UI leaves it.
   */
  hide: (avoid?: Rect[]) => Promise<void>;
  /** Puts our UI back after a capture. */
  show: () => void;
  onProgress?: (fraction: number) => void;
}

/** When the last capture of the visible tab answered. */
let lastCaptureAt = 0;

/**
 * One capture with our UI readied for it: only what would be in `avoid`
 * (window coordinates) leaves the screen, and only for the capture itself;
 * with no `avoid`, the capture is the whole window and all of it leaves.
 * Chrome's spacing between captures is waited out first, so nothing of ours
 * is out of view while the background waits. `paced` is false for the full
 * size capture, which goes through the debugger instead.
 */
async function captureWith<T>(options: ShotOptions, avoid: Rect[] | (() => Rect[]) | undefined, run: () => Promise<T>, paced = true): Promise<T> {
  const gap = lastCaptureAt + CAPTURE_GAP_MS - Date.now();
  if (paced && gap > 0) await wait(gap);
  try {
    // Measured after the wait, not before: the page may have moved meanwhile.
    const first = typeof avoid === 'function' ? avoid() : avoid;
    await options.hide(first);
    // And again once our UI left, which takes a few frames: a page still moving moves what leaves too.
    if (typeof avoid === 'function' && first) {
      const now = avoid();
      if (!sameRects(now, first)) await options.hide(now);
    }
    return await run();
  } finally {
    if (paced) lastCaptureAt = Date.now();
    options.show();
  }
}

/** The visible tab, for screenshot.png, with the box of the element on it. */
export interface WindowPicture {
  screenshot?: string;
  bytes: number;
  box: PlacedBox;
}

/** The visible tab as it is now, without our UI, with the box of the element on it. */
async function viewWith(el: Element, options: ShotOptions): Promise<WindowPicture | typeof TAB_LEFT> {
  // The box is measured as the picture is taken (after the wait between captures and once
  // our UI left), so it marks the part on that picture; taken once more when the part moved
  // while Chrome took it.
  let box = placeOnView(el);
  let reply: ViewReply = { ok: false, error: 'Capture failed' };
  for (let attempt = 0; attempt < 2; attempt++) {
    reply = await captureWith(options, undefined, () => {
      box = placeOnView(el);
      return send<ViewReply>({ type: 'shot:view' });
    });
    if (!reply.ok || sameRect(placeOnView(el), box)) break;
  }
  if (!reply.ok) return reply.error === TAB_LEFT ? TAB_LEFT : { bytes: 0, box: placeOnView(el) };
  return { screenshot: reply.screenshot, bytes: reply.bytes, box };
}

/** A rectangle of the page in window coordinates, at the scroll now. */
const inWindow = (r: Rect): Rect => ({ x: r.x - window.scrollX, y: r.y - window.scrollY, width: r.width, height: r.height });

/** The same rectangle, give or take half a pixel. */
const sameRect = (a: Rect, b: Rect) => Math.abs(a.x - b.x) < 0.5 && Math.abs(a.y - b.y) < 0.5 && Math.abs(a.width - b.width) < 0.5 && Math.abs(a.height - b.height) < 0.5;
const sameRects = (a: Rect[], b: Rect[]) => a.length === b.length && a.every((r, i) => sameRect(r, b[i]!));

/**
 * What the preview crops to: the border box plus the reach of its box
 * shadow, and the corner radii to cut out when no shadow paints outside it.
 */
export function cropFor(el: Element): { pad: Insets; radii?: Corners } {
  const cs = styleOf(el);
  // Even on opposite sides, so the element is centred in its preview.
  const pad = symmetric(shadowExtents(cs.boxShadow));
  const r = rectInTop(el);
  if (!noInsets(pad)) return { pad };
  const radii = cornerRadii([cs.borderTopLeftRadius, cs.borderTopRightRadius, cs.borderBottomRightRadius, cs.borderBottomLeftRadius], r.width, r.height);
  return { pad, radii: radii.some((v) => v > 0) ? radii : undefined };
}

/**
 * Screenshot of an element. Parts that fit the window are captured once.
 * A taller part is drawn whole by Chrome in one capture through its
 * debugger, so nothing on the page moves while it is taken; when Chrome will
 * not lend the debugger, it is captured screen by screen and stitched (two
 * captures a second is Chrome's limit, so a very tall part takes a few
 * seconds). The whole page is always stitched: it keeps its header once, in
 * its first screen. With `given`, the window picture taken before (for
 * screenshot.png), only the preview is captured here.
 */
export async function screenshotElement(el: Element, options: ShotOptions, given?: WindowPicture): Promise<ShotReply> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  // Bounds of every clip: the page area. viewportWidth (the bitmap's scale) stays the whole window.
  let { width: vw, height: vh } = pageSize();
  let windowWidth = window.innerWidth;
  const wholePage = el === document.documentElement || el === document.body;
  // The element alone: its border box and its shadow, nothing of the page around.
  const { pad, radii } = wholePage ? { pad: { top: 0, right: 0, bottom: 0, left: 0 }, radii: undefined } : cropFor(el);
  const borderBox = () => {
    const b = rectInTop(el);
    return { x: b.left, y: b.top, width: b.width, height: b.height };
  };
  const boxOf = () => expandRect(borderBox(), pad);
  const docTop = boxOf().y + window.scrollY;
  const fullHeight = boxOf().height;
  const height = Math.min(fullHeight, MAX_HEIGHT);
  const hidden: { el: HTMLElement; value: string; priority: string; hadStyle: boolean }[] = [];
  const hideFloating = () => {
    for (const f of floatingElements(el, wholePage)) {
      hidden.push({ el: f, value: f.style.getPropertyValue('visibility'), priority: f.style.getPropertyPriority('visibility'), hadStyle: f.hasAttribute('style') });
      f.style.setProperty('visibility', 'hidden', 'important');
    }
  };
  const showFloating = () => {
    for (const h of hidden.splice(0)) restoreStyle(h.el, 'visibility', h.value, h.priority, h.hadStyle);
  };
  let restoreLazy = () => {};
  let stitching = false;
  // Hidden even for a moment means the user went to another tab: the capture
  // stops there. A hidden tab also pauses animation frames, so a check at one
  // point in time would miss it.
  let left = document.visibilityState !== 'visible';
  const onVisibility = () => {
    if (document.visibilityState !== 'visible') left = true;
  };
  document.addEventListener('visibilitychange', onVisibility);

  const view = async () => given ?? viewWith(el, options);

  const showScrollbars = hidePageScrollbars();
  try {
    if (!wholePage && height <= vh) {
      const r0 = boxOf();
      // Off to a side: bring it in, centred, when the page scrolls that way.
      const b0 = borderBox();
      const outX = b0.x < 0 || b0.x + b0.width > vw;
      if (r0.y < 0 || r0.y + r0.height > vh || outX) {
        const left = outX ? Math.max(0, window.scrollX + b0.x - Math.max(0, (vw - b0.width) / 2)) : window.scrollX;
        scrollToY(Math.max(0, docTop - Math.max(0, (vh - height) / 2)), left);
        await settle();
      }
      options.onProgress?.(1);
      const clip = () => centredClip(borderBox(), pad, { width: vw, height: vh });
      /**
       * One capture of the part, cut where it is as the picture is taken: the
       * crop and the box are measured after the wait between captures and
       * after our UI left, never before (a feed may scroll meanwhile). When
       * the part moved while Chrome took the picture, it is taken once more.
       */
      const shoot = async (avoidPart: boolean, view: boolean): Promise<ShotReply> => {
        let shot: ShotReply = { ok: false, error: 'Capture failed' };
        for (let attempt = 0; attempt < 2; attempt++) {
          let at = clip();
          let box = placeOnView(el);
          shot = await captureWith(options, avoidPart ? () => [clip()] : undefined, () => {
            at = clip();
            box = placeOnView(el);
            return send<ShotReply>({ type: 'shot:single', clip: at, dpr: window.devicePixelRatio, viewportWidth: windowWidth, radii, ...(view ? { view: true } : {}) });
          });
          if (!shot.ok || left) return shot;
          shot = { ...shot, box };
          if (sameRect(clip(), at)) return shot;
        }
        return shot;
      };
      // Nothing fixed over the part: one capture is both the screenshot and the preview.
      if (!covering(floatingElements(el, false), boxOf()).length) {
        // Only the UI over the part leaves this capture, so screenshot.png comes from it only when none of ours is left on screen.
        const shot = await shoot(Boolean(given), !given);
        if (!shot.ok || !given) return shot;
        return { ...shot, ...(given.screenshot ? { screenshot: given.screenshot, bytes: shot.bytes + given.bytes } : {}), box: given.box };
      }
      // A fixed or sticky header over the part: the screenshot shows the page
      // as it is, then the preview is taken without it.
      const page = await view();
      if (page === TAB_LEFT || left) return { ok: false, error: TAB_LEFT };
      hideFloating();
      // Let the page paint without them before the capture.
      await nextFrame();
      await nextFrame();
      const shot = await shoot(true, false);
      return shot.ok ? { ...shot, ...(page.screenshot ? { screenshot: page.screenshot, bytes: shot.bytes + page.bytes } : {}), box: page.box } : shot;
    }

    // A part taller than the window: the screenshot shows it as the person
    // saw it, or its top when none of it is in view.
    let page: Awaited<ReturnType<typeof view>> | null = null;
    if (!wholePage) {
      const r0 = boxOf();
      if (r0.y >= vh || r0.y + r0.height <= 0) {
        scrollToY(docTop);
        await settle();
      }
      page = await view();
      if (page === TAB_LEFT) return { ok: false, error: TAB_LEFT };
      // A fixed or sticky site header would sit over the part.
      hideFloating();
      // What loads when scrolled to loads now; the page is back where it was after.
      restoreLazy = await loadTallPart(el, () => left);
      // Then Chrome draws the part whole, in one render at the window size the person saw.
      if (left) return { ok: false, error: TAB_LEFT };
      const clip = pageClip(borderBox(), pad, { x: window.scrollX, y: window.scrollY }, { width: vw, height: vh }, MAX_HEIGHT);
      const full = await captureWith(options, [columnOf(inWindow(clip))], () => send<ShotReply>({ type: 'shot:full', clip, dpr: window.devicePixelRatio, radii }), false);
      if (left || (!full.ok && full.error === TAB_LEFT)) return { ok: false, error: TAB_LEFT };
      if (full.ok) {
        options.onProgress?.(1);
        return { ...full, ...(page.screenshot ? { screenshot: page.screenshot, bytes: full.bytes + page.bytes } : {}), box: page.box };
      }
      // DevTools or another client is on the tab, or Chrome would not lend its debugger: stitch, without a word.
      // Its debugging bar may still show from a capture that failed, so the window is measured again.
      ({ width: vw, height: vh } = pageSize());
      windowWidth = window.innerWidth;
    }

    // Across, the same centred cut as a part that fits; down, the stitch covers it all.
    const across = centredClip(borderBox(), pad, { width: vw, height: vh });
    // Not called left: that name is the "went to another tab" flag the loop checks.
    const clipX = across.x;
    const width = across.width;
    // A whole page previews its first screen, like a visitor first sees it,
    // and keeps the stitched page as its screenshot.
    await send({ type: 'shot:begin', width, height, dpr: window.devicePixelRatio, radii, previewHeight: wholePage ? vh : undefined, whole: wholePage });
    stitching = true;
    let y = 0;
    let first = true;
    while (y < height) {
      // The user went to another tab: stop, never stitch what is in front instead.
      if (left) return { ok: false, error: TAB_LEFT };
      scrollToY(docTop + y);
      await settle();
      if (left) return { ok: false, error: TAB_LEFT };
      const viewTop = docTop + y - window.scrollY; // where the next slice starts in the window
      const sliceHeight = Math.min(vh - viewTop, height - y);
      if (sliceHeight <= 0) break;
      const slice = { x: clipX, y: viewTop, width, height: sliceHeight };
      const part = await captureWith(options, [slice], () =>
        send<{ ok: boolean; error?: string }>({ type: 'shot:part', clip: slice, destY: y, viewportWidth: windowWidth }),
      );
      if (!part.ok) return { ok: false, error: part.error ?? 'Capture failed' };
      y += sliceHeight;
      options.onProgress?.(y / height);
      if (first) {
        first = false;
        // The whole page keeps its header once, in its first screen, like a visitor sees it.
        if (wholePage) hideFloating();
      }
    }
    stitching = false;
    const shot = await send<ShotReply>({ type: 'shot:end' });
    if (!shot.ok || !page) return shot;
    return { ...shot, ...(page.screenshot ? { screenshot: page.screenshot, bytes: shot.bytes + page.bytes } : {}), box: page.box };
  } finally {
    document.removeEventListener('visibilitychange', onVisibility);
    // A failed slice still ends the stitch, so the worker drops its large canvas.
    if (stitching) void send({ type: 'shot:cancel' }).catch(() => undefined);
    showFloating();
    restoreLazy();
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    showScrollbars();
    options.show();
  }
}

/**
 * The visible tab with the element in it, for screenshot.png and the box,
 * when the preview comes from a file (an image's original, an icon's SVG).
 */
export async function screenshotView(el: Element, options: ShotOptions): Promise<({ ok: true } & WindowPicture) | { ok: false; error: string }> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  const showScrollbars = hidePageScrollbars();
  try {
    const r = rectInTop(el);
    // Picked a moment ago, so normally in view; if the page moved it away, bring it back.
    if (r.bottom <= 0 || r.top >= window.innerHeight || r.right <= 0 || r.left >= window.innerWidth) {
      el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' as ScrollBehavior });
      await settle();
    }
    const view = await viewWith(el, options);
    return view === TAB_LEFT ? { ok: false, error: TAB_LEFT } : { ok: true, ...view };
  } finally {
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    showScrollbars();
    options.show();
  }
}

/** The visible window, as a screenshot of the page for link saves. */
export async function screenshotViewport(options: ShotOptions): Promise<ShotReply> {
  const showScrollbars = hidePageScrollbars();
  try {
    const page = pageSize();
    const clip = { x: 0, y: 0, width: page.width, height: page.height };
    // The whole window: all of our UI leaves it.
    return await captureWith(options, undefined, () => send<ShotReply>({ type: 'shot:single', clip, dpr: window.devicePixelRatio, viewportWidth: window.innerWidth }));
  } finally {
    showScrollbars();
    options.show();
  }
}

/**
 * An Area (extension-popup-area-recording 3): exactly the rectangle, in page
 * coordinates, as screenshot.png and the preview. The box is the area too:
 * its own viewport, scrolled to its corner, so it covers screenshot.png
 * whole. An area that fits the window is one capture as the person sees it;
 * a taller one is scrolled through once for what loads on scroll, then drawn
 * whole by Chrome with fixed and sticky elements hidden, or stitched when
 * Chrome will not lend its debugger.
 */
export async function screenshotArea(drawn: Rect, options: ShotOptions): Promise<ShotReply> {
  const area = onPage(drawn);
  const startX = window.scrollX;
  const startY = window.scrollY;
  const box: PlacedBox = {
    x: 0,
    y: 0,
    width: Math.round(area.width),
    height: Math.round(area.height),
    scrollX: Math.round(area.x),
    scrollY: Math.round(area.y),
    viewportWidth: Math.round(area.width),
    viewportHeight: Math.round(area.height),
  };
  let left = document.visibilityState !== 'visible';
  const onVisibility = () => {
    if (document.visibilityState !== 'visible') left = true;
  };
  document.addEventListener('visibilitychange', onVisibility);
  let showFloating = () => {};
  let stitching = false;
  const showScrollbars = hidePageScrollbars();
  const tabLeft: ShotReply = { ok: false, error: TAB_LEFT };
  try {
    const { width: vw, height: vh } = pageSize();
    const windowWidth = window.innerWidth;
    if (area.height <= vh && area.width <= vw) {
      // In view with the least scrolling, as the person framed it.
      let x = window.scrollX;
      let y = window.scrollY;
      if (area.y < y || area.y + area.height > y + vh) y = Math.max(0, area.y - (vh - area.height) / 2);
      if (area.x < x || area.x + area.width > x + vw) x = Math.max(0, area.x - (vw - area.width) / 2);
      if (x !== window.scrollX || y !== window.scrollY) {
        window.scrollTo({ left: x, top: y, behavior: 'instant' as ScrollBehavior });
        await settle();
      }
      if (left) return tabLeft;
      options.onProgress?.(1);
      // Cut where the area shows as the picture is taken. A page that scrolled
      // while the capture waited is put back first, as the person framed it;
      // one that moved while Chrome took the picture is taken once more.
      let shot: ShotReply = { ok: false, error: 'Capture failed' };
      for (let attempt = 0; attempt < 2; attempt++) {
        let at = inWindow(area);
        shot = await captureWith(options, () => [inWindow(area)], async () => {
          if (window.scrollX !== x || window.scrollY !== y) {
            window.scrollTo({ left: x, top: y, behavior: 'instant' as ScrollBehavior });
            await nextFrame();
            await nextFrame();
            await options.hide([inWindow(area)]);
          }
          at = inWindow(area);
          return send<ShotReply>({ type: 'shot:single', clip: at, dpr: window.devicePixelRatio, viewportWidth: windowWidth, whole: true });
        });
        if (!shot.ok || left || sameRect(inWindow(area), at)) break;
      }
      if (left) return tabLeft;
      return shot.ok ? { ...shot, box } : shot;
    }

    // Taller than the window: once through, for pictures and frames that load on scroll, then back.
    const step = Math.max(200, Math.round(vh * 0.9));
    for (let y = area.y; y < area.y + area.height - vh + step && !left; y += step) {
      scrollToY(Math.min(y, area.y + area.height - vh), window.scrollX);
      await nextFrame();
      await wait(60);
    }
    // At the area's top, sticky elements inside it show where they belong: held there.
    scrollToY(area.y, startX);
    await settle();
    showFloating = holdFloatingFor(area);
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    await settle();
    if (left) return tabLeft;
    const full = await captureWith(options, [columnOf(inWindow(area))], () => send<ShotReply>({ type: 'shot:full', clip: area, dpr: window.devicePixelRatio, whole: true }), false);
    if (left || (!full.ok && full.error === TAB_LEFT)) return tabLeft;
    if (full.ok) {
      options.onProgress?.(1);
      return { ...full, box };
    }

    // Chrome would not lend its debugger: the area screen by screen.
    const view = pageSize();
    const width = Math.min(area.width, view.width);
    const scrollLeft = area.x + width > window.scrollX + view.width || area.x < window.scrollX ? Math.max(0, area.x) : window.scrollX;
    await send({ type: 'shot:begin', width, height: area.height, dpr: window.devicePixelRatio, whole: true });
    stitching = true;
    let y = 0;
    while (y < area.height) {
      if (left) return tabLeft;
      window.scrollTo({ left: scrollLeft, top: area.y + y, behavior: 'instant' as ScrollBehavior });
      await settle();
      if (left) return tabLeft;
      const viewTop = area.y + y - window.scrollY;
      const slice = Math.min(view.height - viewTop, area.height - y);
      if (slice <= 0) break;
      const clip = { x: area.x - window.scrollX, y: viewTop, width, height: slice };
      const part = await captureWith(options, [clip], () =>
        send<{ ok: boolean; error?: string }>({ type: 'shot:part', clip, destY: y, viewportWidth: window.innerWidth }),
      );
      if (!part.ok) return { ok: false, error: part.error ?? 'Capture failed' };
      y += slice;
      options.onProgress?.(y / area.height);
    }
    stitching = false;
    const shot = await send<ShotReply>({ type: 'shot:end' });
    return shot.ok ? { ...shot, box } : shot;
  } finally {
    document.removeEventListener('visibilitychange', onVisibility);
    if (stitching) void send({ type: 'shot:cancel' }).catch(() => undefined);
    showFloating();
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    showScrollbars();
    options.show();
  }
}

export function clipToViewport(r: Rect, vw: number, vh: number): Rect {
  const x = Math.max(0, r.x);
  const y = Math.max(0, r.y);
  return {
    x,
    y,
    width: Math.max(1, Math.min(r.x + r.width, vw) - x),
    height: Math.max(1, Math.min(r.y + r.height, vh) - y),
  };
}
