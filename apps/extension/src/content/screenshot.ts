// Content side of screenshots: scrolls the part into view, hides our UI,
// asks the background to capture, and stitches tall parts screen by screen.

import type { Rect, ShotReply, ToBackground } from '../shared/messages';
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

function scrollToY(y: number) {
  window.scrollTo({ left: window.scrollX, top: y, behavior: 'instant' as ScrollBehavior });
}

/** Fixed and sticky elements outside the part, hidden after the first screen of a stitch. */
function floatingElements(part: Element): HTMLElement[] {
  const out: HTMLElement[] = [];
  for (const el of document.body?.querySelectorAll<HTMLElement>('*') ?? []) {
    if (el.hasAttribute('data-creativevault') || part.contains(el) || el.contains(part)) continue;
    const pos = getComputedStyle(el).position;
    if (pos === 'fixed' || pos === 'sticky') out.push(el);
  }
  return out;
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
export async function screenshotElement(el: Element, options: ShotOptions): Promise<ShotReply> {
  const startX = window.scrollX;
  const startY = window.scrollY;
  const vh = window.innerHeight;
  const vw = window.innerWidth;
  const docTop = el.getBoundingClientRect().top + window.scrollY;
  const fullHeight = el.getBoundingClientRect().height;
  const height = Math.min(fullHeight, MAX_HEIGHT);
  const hidden: { el: HTMLElement; value: string; priority: string }[] = [];

  await options.hide();
  try {
    if (height <= vh) {
      const r0 = el.getBoundingClientRect();
      if (r0.top < 0 || r0.bottom > vh) {
        scrollToY(Math.max(0, docTop - Math.max(0, (vh - height) / 2)));
        await settle();
      }
      const r = el.getBoundingClientRect();
      const clip = clipToViewport({ x: r.left, y: r.top, width: r.width, height: r.height }, vw, vh);
      options.onProgress?.(1);
      return await send<ShotReply>({ type: 'shot:single', clip, dpr: window.devicePixelRatio, viewportWidth: vw });
    }

    const rect = el.getBoundingClientRect();
    const left = Math.max(0, rect.left);
    const width = Math.min(rect.right, vw) - left;
    await send({ type: 'shot:begin', width, height, dpr: window.devicePixelRatio });
    let y = 0;
    let first = true;
    while (y < height) {
      scrollToY(docTop + y);
      await settle();
      const viewTop = docTop + y - window.scrollY; // where the next slice starts in the window
      const sliceHeight = Math.min(vh - viewTop, height - y);
      if (sliceHeight <= 0) break;
      const r = el.getBoundingClientRect();
      const part = await send<{ ok: boolean; error?: string }>({
        type: 'shot:part',
        clip: { x: Math.max(0, r.left), y: viewTop, width, height: sliceHeight },
        destY: y,
        viewportWidth: vw,
      });
      if (!part.ok) return { ok: false, error: part.error ?? 'Capture failed' };
      y += sliceHeight;
      options.onProgress?.(y / height);
      if (first) {
        first = false;
        for (const f of floatingElements(el)) {
          hidden.push({ el: f, value: f.style.getPropertyValue('visibility'), priority: f.style.getPropertyPriority('visibility') });
          f.style.setProperty('visibility', 'hidden', 'important');
        }
      }
    }
    return await send<ShotReply>({ type: 'shot:end' });
  } finally {
    for (const h of hidden) {
      if (h.value) h.el.style.setProperty('visibility', h.value, h.priority);
      else h.el.style.removeProperty('visibility');
    }
    window.scrollTo({ left: startX, top: startY, behavior: 'instant' as ScrollBehavior });
    options.show();
  }
}

/** The visible window, as a screenshot of the page for link saves. */
export async function screenshotViewport(options: ShotOptions): Promise<ShotReply> {
  await options.hide();
  try {
    return await send<ShotReply>({
      type: 'shot:single',
      clip: { x: 0, y: 0, width: window.innerWidth, height: window.innerHeight },
      dpr: window.devicePixelRatio,
      viewportWidth: window.innerWidth,
    });
  } finally {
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
