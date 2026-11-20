// One shadow root on the page holds everything CreativeVault draws, so page
// CSS cannot touch it and it cannot touch the page.

import { h, nextFrame, prefersReducedMotion } from '../../ui/dom';
import { expandRect, overlaps, shadowExtents } from '../../shared/crop';
import type { Rect } from '../../shared/messages';
import { planShot, shownBoxes, type ShotItem } from './shotPlan';
import { OVERLAY_CSS } from './styles';

export class Overlay {
  readonly host: HTMLDivElement;
  readonly root: ShadowRoot;
  /** Highlight, labels, hints: never catch the mouse. */
  readonly passive: HTMLDivElement;
  /** Bars, pickers, cards, panels. */
  readonly layer: HTMLDivElement;
  /**
   * Takes the pointer while picking, so the page never enters its hover
   * state and never sees the clicks. Transparent, and kept hit testable
   * while the rest is hidden for a screenshot.
   */
  readonly shield: HTMLDivElement;
  private readonly live: HTMLDivElement;

  constructor() {
    this.host = document.createElement('div');
    this.host.setAttribute('data-creativevault', '');
    this.host.style.cssText = [
      'all: initial',
      'position: fixed',
      'inset: 0',
      'z-index: 2147483647',
      'pointer-events: none',
      'display: block',
      'contain: strict',
    ]
      .map((d) => `${d} !important`)
      .join(';');
    // Closed: the page cannot read the user's spaces, counts or licence state
    // from our UI. Only the test build keeps it open for its assertions.
    this.root = this.host.attachShadow({ mode: __TEST_HOOKS__ ? 'open' : 'closed' });
    const style = document.createElement('style');
    style.textContent = OVERLAY_CSS;
    this.passive = h('div', { class: 'cv-passive-layer' });
    this.layer = h('div', { class: 'cv-layer' });
    this.live = h('div', { class: 'cv-visually-hidden', role: 'status', 'aria-live': 'polite' });
    this.shield = h('div', { class: 'cv-shield', 'aria-hidden': 'true', hidden: true });
    this.root.append(style, this.passive, this.shield, this.layer, this.live);
  }

  mount() {
    if (!this.host.isConnected) (document.documentElement ?? document.body).appendChild(this.host);
  }

  unmount() {
    this.host.remove();
  }

  /** Says something to screen readers. */
  announce(text: string) {
    this.live.textContent = '';
    // A new text node after a frame so repeated messages are read again.
    requestAnimationFrame(() => {
      this.live.textContent = text;
    });
  }

  /** Is this event from inside our UI? */
  owns(event: Event): boolean {
    return event.composedPath().includes(this.host);
  }

  /**
   * Is this event on the shield, so really meant for the page under it?
   * Listeners on the window cannot see inside a closed root, so ask the root
   * what is under the pointer.
   */
  onShield(event: Event): boolean {
    if (this.shield.hidden || !this.owns(event)) return false;
    if (event.composedPath()[0] === this.shield) return true;
    if (!('clientX' in event)) return false;
    const e = event as MouseEvent;
    // Return or Space on one of our buttons clicks it at 0, 0 with no clicks
    // counted: it is on that button, never on the shield, which takes no focus.
    if (e.type === 'click' && e.detail === 0) return false;
    return this.root.elementFromPoint(e.clientX, e.clientY) === this.shield;
  }

  showShield() {
    this.shield.hidden = false;
  }

  hideShield() {
    this.shield.hidden = true;
  }

  /** The topmost page element at a point, looking through our own UI. */
  pageElementAt(x: number, y: number): Element | null {
    return this.pageElementsAt(x, y)[0] ?? null;
  }

  /** Every page element at a point, top first, without our own UI. */
  pageElementsAt(x: number, y: number): Element[] {
    return document.elementsFromPoint(x, y).filter((el) => el !== this.host);
  }

  /** Undoes what hideForShot() moved, while a capture runs. */
  private moved: (() => void)[] = [];

  /**
   * Readies our UI for one screenshot and waits until the page repainted.
   * With `avoid`, the rectangles of the window the capture saves, only what
   * would be in them leaves: a card or bar moves just clear of them, the
   * rest hides, and everything else stays on screen (shotPlan.ts). Without
   * it, all of our UI hides. Anything that comes on screen during the
   * capture stays hidden until it ends. Resolves to where the UI left on
   * screen paints. The shield stays: it is transparent, and while it covers
   * the page the element under the pointer never shows its hover state in
   * the capture.
   */
  async hideForShot(avoid?: Rect[]): Promise<Rect[]> {
    this.showAfterShot();
    const layers = [this.passive, this.layer];
    const children = avoid ? layers.flatMap((l) => [...l.children] as HTMLElement[]) : [];
    if (avoid) {
      const view = { width: window.innerWidth, height: window.innerHeight };
      // Measured twice, a frame apart: the outline and its label glide on a spring, and
      // one on its way may be over the part by the time the capture is taken.
      const before = children.map(shotItem);
      await nextFrame();
      const items = children.map((el, i) => settled(before[i]!, shotItem(el), el.parentElement === this.passive, view));
      planShot(items, avoid, view).forEach((place, i) => {
        const el = children[i]!;
        if (place.do === 'hide') return;
        el.setAttribute('data-shot', place.do);
        if (place.do === 'move') this.moved.push(moveBy(el, place.dx, place.dy));
      });
    }
    for (const layer of layers) layer.setAttribute('data-shooting', '');
    await nextFrame();
    await nextFrame();
    if (!avoid) return [];
    // Anything that came into the capture since, all the same, leaves it.
    const kept = children.filter((el) => el.hasAttribute('data-shot'));
    const now = kept.map(shotItem);
    let late = false;
    kept.forEach((el, i) => {
      if (!avoid.some((a) => overlaps(now[i]!.paint, a))) return;
      el.removeAttribute('data-shot');
      late = true;
    });
    if (late) {
      await nextFrame();
      await nextFrame();
    }
    const view = { width: window.innerWidth, height: window.innerHeight };
    const stay = now.filter((_, i) => kept[i]!.hasAttribute('data-shot'));
    return shownBoxes(stay, stay.map(() => ({ do: 'keep' })), view);
  }

  showAfterShot() {
    for (const undo of this.moved.splice(0)) undo();
    for (const layer of [this.passive, this.layer]) {
      layer.removeAttribute('data-shooting');
      for (const child of layer.children) child.removeAttribute('data-shot');
    }
  }

  clear() {
    this.passive.replaceChildren();
    this.layer.replaceChildren();
  }

  /**
   * Fades out what is on screen now (160 ms) and removes it, all but `keep`.
   * What a new flow adds meanwhile stays. When nothing is left and `idle()`
   * says so, the overlay leaves the page.
   */
  fadeAway(idle: () => boolean, keep?: Element | null) {
    const nodes = ([...this.passive.children, ...this.layer.children] as HTMLElement[]).filter((n) => n !== keep);
    for (const n of nodes) leaving(n, '');
    window.setTimeout(() => {
      for (const n of nodes) if (n.hasAttribute('data-closing')) n.remove();
      if (!this.passive.children.length && !this.layer.children.length && idle()) this.unmount();
    }, prefersReducedMotion() ? 120 : 160);
  }

  /**
   * The bar out: a copy of it, which no one can click or find, drops and
   * fades (160 ms) where it was, while the bar itself is off the page at
   * once, ready to come back.
   */
  dropOut(el: HTMLElement) {
    if (!el.isConnected) return;
    const ghost = el.cloneNode(true) as HTMLElement;
    el.remove();
    if (prefersReducedMotion()) return;
    for (const n of [ghost, ...ghost.querySelectorAll('[data-testid]')]) n.removeAttribute('data-testid');
    ghost.setAttribute('aria-hidden', 'true');
    ghost.removeAttribute('role');
    ghost.setAttribute('inert', '');
    // No entrance for the copy: it starts where the bar was.
    ghost.style.animation = 'none';
    this.passive.append(ghost);
    void ghost.offsetWidth;
    ghost.setAttribute('data-closing', 'drop');
    window.setTimeout(() => ghost.remove(), 200);
  }

  /** One element out: it fades and shrinks a little (160 ms), then goes. */
  fadeOut(el: HTMLElement) {
    leaving(el, 'shrink');
    window.setTimeout(() => el.remove(), prefersReducedMotion() ? 120 : 160);
  }
}

/** Marks UI on its way out: no longer part of the page's UI for queries or screen readers. */
function leaving(el: HTMLElement, how: string) {
  el.setAttribute('data-closing', how);
  el.removeAttribute('data-testid');
  el.setAttribute('aria-hidden', 'true');
  el.removeAttribute('role');
}

/** Where a piece of our UI is and paints, with all it holds: a menu or tip may stand outside its box. */
function shotItem(el: HTMLElement): ShotItem {
  let rect: Rect | null = null;
  let paint: Rect | null = null;
  for (const node of [el, ...el.querySelectorAll<HTMLElement>('*')]) {
    const r = node.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) continue;
    const own = { x: r.left, y: r.top, width: r.width, height: r.height };
    rect = rect ? union(rect, own) : own;
    const reach = expandRect(own, shadowExtents(getComputedStyle(node).boxShadow));
    paint = paint ? union(paint, reach) : reach;
  }
  const none = { x: 0, y: 0, width: 0, height: 0 };
  return { rect: rect ?? none, paint: paint ?? none, movable: el.matches('.cv-card, .cv-bar') };
}

/**
 * An item as it may be during the capture, from two measures a frame apart.
 * Still, as it is. Moving: a card or bar in its entrance paints over all it
 * may reach meanwhile; an outline or label on its way to a part is taken as
 * anywhere in the window, so it leaves the capture.
 */
function settled(a: ShotItem, b: ShotItem, passive: boolean, view: { width: number; height: number }): ShotItem {
  const dx = Math.abs(a.rect.x - b.rect.x) + Math.abs(a.rect.width - b.rect.width);
  const dy = Math.abs(a.rect.y - b.rect.y) + Math.abs(a.rect.height - b.rect.height);
  if (dx + dy < 0.5) return b;
  if (passive) return { ...b, paint: { x: 0, y: 0, ...view }, movable: false };
  const reach = Math.ceil(4 * Math.max(dx, dy));
  return { ...b, paint: expandRect(union(a.paint, b.paint), { top: reach, right: reach, bottom: reach, left: reach }) };
}

function union(a: Rect, b: Rect): Rect {
  const x = Math.min(a.x, b.x);
  const y = Math.min(a.y, b.y);
  return { x, y, width: Math.max(a.x + a.width, b.x + b.width) - x, height: Math.max(a.y + a.height, b.y + b.height) - y };
}

/**
 * Moves an element aside at once, on top of its own translate, with no
 * transition either way. Returns the undo, which puts back exactly what
 * its style attribute held.
 */
function moveBy(el: HTMLElement, dx: number, dy: number): () => void {
  const hadStyle = el.hasAttribute('style');
  const before = (['translate', 'transition'] as const).map((p) => [p, el.style.getPropertyValue(p), el.style.getPropertyPriority(p)] as const);
  const [tx = 0, ty = 0] = (getComputedStyle(el).translate || '')
    .split(/\s+/)
    .map((v) => Number.parseFloat(v))
    .map((v) => (Number.isFinite(v) ? v : 0));
  el.style.setProperty('transition', 'none', 'important');
  el.style.setProperty('translate', `${tx + dx}px ${ty + dy}px`, 'important');
  return () => {
    el.style.removeProperty('translate');
    const [, value, priority] = before[0]!;
    if (value) el.style.setProperty('translate', value, priority);
    // Back in place before the transitions return, so it does not glide.
    void el.offsetWidth;
    el.style.removeProperty('transition');
    const [, tValue, tPriority] = before[1]!;
    if (tValue) el.style.setProperty('transition', tValue, tPriority);
    if (!hadStyle && el.style.length === 0) {
      el.getAttribute('style');
      el.removeAttribute('style');
    }
  };
}
