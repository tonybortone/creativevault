// One shadow root on the page holds everything CreativeVault draws, so page
// CSS cannot touch it and it cannot touch the page.

import { h, nextFrame } from '../../ui/dom';
import { OVERLAY_CSS } from './styles';

export class Overlay {
  readonly host: HTMLDivElement;
  readonly root: ShadowRoot;
  /** Highlight, labels, hints: never catch the mouse. */
  readonly passive: HTMLDivElement;
  /** Bars, pickers, cards, panels. */
  readonly layer: HTMLDivElement;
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
    this.root = this.host.attachShadow({ mode: 'open' });
    const style = document.createElement('style');
    style.textContent = OVERLAY_CSS;
    this.passive = h('div', { class: 'cv-passive-layer' });
    this.layer = h('div', { class: 'cv-layer' });
    this.live = h('div', { class: 'cv-visually-hidden', role: 'status', 'aria-live': 'polite' });
    this.root.append(style, this.passive, this.layer, this.live);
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

  /** Hides everything for a screenshot and waits until the page repainted. */
  async hideForShot(): Promise<void> {
    this.host.style.setProperty('visibility', 'hidden', 'important');
    await nextFrame();
    await nextFrame();
  }

  showAfterShot() {
    this.host.style.setProperty('visibility', 'visible', 'important');
  }

  clear() {
    this.passive.replaceChildren();
    this.layer.replaceChildren();
  }
}
