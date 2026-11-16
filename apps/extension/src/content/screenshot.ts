// Content side of screenshots: scrolls the part into view, hides our UI,
// asks the background to capture, and stitches tall parts screen by screen.
//
// A part gives two images and a box. preview.webp is the element alone,
// without the fixed headers or banners that cover it. screenshot.png is the
// visible tab as it was at that moment, headers and all, and the box says
// where the element is on it (SaveBox), so the app can outline it there.

import { centredClip, cornerRadii, expandRect, noInsets, overlaps, shadowExtents, symmetric, type Insets } from '../shared/crop';
import { TAB_LEFT, type Corners, type PlacedBox, type Rect, type ShotReply, type ToBackground, type ViewReply } from '../shared/messages';
import { nextFrame, wait } from '../ui/dom';

const MAX_HEIGHT = 12000; // CSS pixels; taller parts are cut at this height.
const SETTLE_MS = 120;

function send<T>(message: ToBackground): Promise<T> {
  return chrome.runtime.sendMessage(message) as Promise<T>;
}

async function settle() {
  await nextFrame();
  await nextFrame();
  await wait(SETTLE_MS);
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

/**
 * Hides the page's own scrollbars while a capture runs, so none is drawn into
 * a picture: an overlay scrollbar shows over the page while it scrolls, which
 * a stitched capture does screen by screen. Only overlay scrollbars, which
 * take no room. Hiding a classic one would widen the page and move the part
 * being captured, and a classic one sits outside the part anyway. Set on the
 * <html> element's own style, which a page's Content Security Policy allows.
 * Returns the undo. Exported for tests.
 */
export function hidePageScrollbars(doc: Document = document, win: Window = window): () => void {
  const root = doc.documentElement;
  if (!root) return () => {};
  const overlay = win.innerWidth - root.clientWidth <= 0 && win.innerHeight - root.clientHeight <= 0;
  if (!overlay) return () => {};
  const hadStyle = root.hasAttribute('style');
  const value = root.style.getPropertyValue('scrollbar-width');
  const priority = root.style.getPropertyPriority('scrollbar-width');
  root.style.setProperty('scrollbar-width', 'none', 'important');
  return () => {
    if (value) root.style.setProperty('scrollbar-width', value, priority);
    else root.style.removeProperty('scrollbar-width');
    // The page as it was: no empty style attribute left on a page that had none.
    if (!hadStyle && root.style.length === 0) {
      // Read it first: Chrome writes a changed inline style back to the attribute
      // lazily, and removed before that, an empty attribute would come back.
      root.getAttribute('style');
      root.removeAttribute('style');
    }
  };
}

/** Where the element is in the window now, which is where it is on a capture taken now (SaveBox). */
export function placeOnView(el: Element): PlacedBox {
  const r = el.getBoundingClientRect();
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
  hide: () => Promise<void>;
  show: () => void;
  onProgress?: (fraction: number) => void;
}

/**
 * Screenshot of an element. Parts that fit the window are captured once;
 * taller parts are captured screen by screen and stitched (two captures a
 * second is Chrome's limit, so a very tall part takes a few seconds).
 */
/**
 * What the preview crops to: the border box plus the reach of its box
 * shadow, and the corner radii to cut out when no shadow paints outside it.
 */
export function cropFor(el: Element): { pad: Insets; radii?: Corners } {
  const cs = getComputedStyle(el);
  // Even on opposite sides, so the element is centred in its preview.
  const pad = symmetric(shadowExtents(cs.boxShadow));
  const r = el.getBoundingClientRect();
  if (!noInsets(pad)) return { pad };
  const radii = cornerRadii([cs.borderTopLeftRadius, cs.borderTopRightRadius, cs.borderBottomRightRadius, cs.borderBottomLeftRadius], r.width, r.height);
  return { pad, radii: radii.some((v) => v > 0) ? radii : undefined };
}

export async function screenshotElement(el: Element, options: ShotOptions): Promise<ShotReply> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  const vh = window.innerHeight;
  const vw = window.innerWidth;
  const wholePage = el === document.documentElement || el === document.body;
  // The element alone: its border box and its shadow, nothing of the page around.
  const { pad, radii } = wholePage ? { pad: { top: 0, right: 0, bottom: 0, left: 0 }, radii: undefined } : cropFor(el);
  const borderBox = () => {
    const b = el.getBoundingClientRect();
    return { x: b.left, y: b.top, width: b.width, height: b.height };
  };
  const boxOf = () => expandRect(borderBox(), pad);
  const docTop = boxOf().y + window.scrollY;
  const fullHeight = boxOf().height;
  const height = Math.min(fullHeight, MAX_HEIGHT);
  const hidden: { el: HTMLElement; value: string; priority: string }[] = [];
  const hideFloating = () => {
    for (const f of floatingElements(el, wholePage)) {
      hidden.push({ el: f, value: f.style.getPropertyValue('visibility'), priority: f.style.getPropertyPriority('visibility') });
      f.style.setProperty('visibility', 'hidden', 'important');
    }
  };
  let stitching = false;
  // Hidden even for a moment means the user went to another tab: the capture
  // stops there. A hidden tab also pauses animation frames, so a check at one
  // point in time would miss it.
  let left = document.visibilityState !== 'visible';
  const onVisibility = () => {
    if (document.visibilityState !== 'visible') left = true;
  };
  document.addEventListener('visibilitychange', onVisibility);

  /** The visible tab as it is now, with the box of the element on it. */
  const view = async (): Promise<{ screenshot?: string; bytes: number; box: PlacedBox } | typeof TAB_LEFT> => {
    const box = placeOnView(el);
    const reply = await send<ViewReply>({ type: 'shot:view' });
    if (!reply.ok && reply.error === TAB_LEFT) return TAB_LEFT;
    return reply.ok ? { screenshot: reply.screenshot, bytes: reply.bytes, box } : { bytes: 0, box };
  };

  const showScrollbars = hidePageScrollbars();
  try {
    await options.hide();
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
      const box = placeOnView(el);
      // Nothing fixed over the part: one capture is both the screenshot and the preview.
      if (!covering(floatingElements(el, false), boxOf()).length) {
        const shot = await send<ShotReply>({ type: 'shot:single', clip: clip(), dpr: window.devicePixelRatio, viewportWidth: vw, radii, view: true });
        return shot.ok ? { ...shot, box } : shot;
      }
      // A fixed or sticky header over the part: the screenshot shows the page
      // as it is, then the preview is taken without it.
      const page = await view();
      if (page === TAB_LEFT || left) return { ok: false, error: TAB_LEFT };
      hideFloating();
      // Let the page paint without them before the capture.
      await nextFrame();
      await nextFrame();
      const shot = await send<ShotReply>({ type: 'shot:single', clip: clip(), dpr: window.devicePixelRatio, viewportWidth: vw, radii });
      return shot.ok ? { ...shot, screenshot: page.screenshot, bytes: shot.bytes + page.bytes, box: page.box } : shot;
    }

    // A part taller than the window: the screenshot shows its top, as the
    // stitch starts there, unless some of it is in view already.
    let page: Awaited<ReturnType<typeof view>> | null = null;
    if (!wholePage) {
      const r0 = boxOf();
      if (r0.y >= vh || r0.y + r0.height <= 0) {
        scrollToY(docTop);
        await settle();
      }
      page = await view();
      if (page === TAB_LEFT) return { ok: false, error: TAB_LEFT };
      // A fixed or sticky site header would sit over the part in every slice.
      hideFloating();
      await nextFrame();
      await nextFrame();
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
      const part = await send<{ ok: boolean; error?: string }>({
        type: 'shot:part',
        clip: { x: clipX, y: viewTop, width, height: sliceHeight },
        destY: y,
        viewportWidth: vw,
      });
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
    for (const h of hidden) {
      if (h.value) h.el.style.setProperty('visibility', h.value, h.priority);
      else h.el.style.removeProperty('visibility');
    }
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    showScrollbars();
    options.show();
  }
}

/**
 * The visible tab with the element in it, for screenshot.png and the box,
 * when the preview comes from a file (an image's original, an icon's SVG).
 */
export async function screenshotView(el: Element, options: ShotOptions): Promise<{ ok: true; screenshot?: string; bytes: number; box: PlacedBox } | { ok: false; error: string }> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  const showScrollbars = hidePageScrollbars();
  try {
    await options.hide();
    const r = el.getBoundingClientRect();
    // Picked a moment ago, so normally in view; if the page moved it away, bring it back.
    if (r.bottom <= 0 || r.top >= window.innerHeight || r.right <= 0 || r.left >= window.innerWidth) {
      el.scrollIntoView({ block: 'center', inline: 'center', behavior: 'instant' as ScrollBehavior });
      await settle();
    }
    const box = placeOnView(el);
    const reply = await send<ViewReply>({ type: 'shot:view' });
    if (!reply.ok) return reply.error === TAB_LEFT ? reply : { ok: true, bytes: 0, box };
    return { ok: true, screenshot: reply.screenshot, bytes: reply.bytes, box };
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
    await options.hide();
    return await send<ShotReply>({
      type: 'shot:single',
      clip: { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight },
      dpr: window.devicePixelRatio,
      viewportWidth: window.innerWidth,
    });
  } finally {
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
