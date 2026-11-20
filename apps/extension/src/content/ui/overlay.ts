// One shadow root on the page holds everything CreativeVault draws, so page
// CSS cannot touch it and it cannot touch the page.

import { h, nextFrame, prefersReducedMotion } from '../../ui/dom';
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

  /**
   * Hides our UI for a screenshot and waits until the page repainted. The
   * shield stays: it is transparent, and while it covers the page the
   * element under the pointer never shows its hover state in the capture.
   */
  async hideForShot(): Promise<void> {
    // Opacity as well: a child that sets visibility: visible would still show.
    for (const layer of [this.passive, this.layer]) {
      layer.style.setProperty('visibility', 'hidden', 'important');
      layer.style.setProperty('opacity', '0', 'important');
    }
    await nextFrame();
    await nextFrame();
  }

  showAfterShot() {
    for (const layer of [this.passive, this.layer]) {
      layer.style.removeProperty('visibility');
      layer.style.removeProperty('opacity');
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
