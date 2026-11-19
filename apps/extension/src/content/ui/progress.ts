// Capture progress card: parts tick off as they land, 34 ticks fill left to
// right (blue while saving, green at 100). A fast save never shows it: it
// appears only when a save takes longer than half a second. When the save
// lands it becomes the receipt toast: the real preview, "Saved to <space>",
// what was kept, a few of its colours, Copy for AI and Open. The toast stays
// while the pointer or focus is on it. Errors say what happened in the
// headline and what to do under it.

import { h, prefersReducedMotion, svg, wait } from '../../ui/dom';
import { icon, type IconName } from '../../ui/icons';

const TICKS = 34;

export type PartKind = 'section' | 'fonts' | 'colours' | 'motion' | 'image' | 'page' | 'link' | 'prompt' | 'code' | 'results';

const PART_ICON: Record<PartKind, IconName> = {
  section: 'layout',
  fonts: 'type',
  colours: 'droplet',
  motion: 'play',
  image: 'image',
  page: 'layers',
  link: 'link',
  prompt: 'type',
  code: 'code',
  results: 'image',
};

/** What the saved toast shows: the real preview, else what the save holds. */
export type SavedThumb =
  | { kind: 'image' | 'icon' | 'favicon'; src: string }
  | { kind: 'colours'; hexes: string[] }
  | { kind: 'font'; family: string }
  /** A prompt: its first words. */
  | { kind: 'text'; text: string }
  /** Code: its language. */
  | { kind: 'code'; language: string }
  | null;

function thumbFor(thumb: SavedThumb): HTMLElement | null {
  if (!thumb) return null;
  const box = h('span', { class: 'cv-saved-thumb', 'data-kind': thumb.kind, 'aria-hidden': 'true' });
  if (thumb.kind === 'colours') {
    box.append(h('span', { class: 'cv-chips' }, ...thumb.hexes.slice(0, 4).map((hex) => h('span', { style: `background:${hex}` }))));
  } else if (thumb.kind === 'text') {
    box.append(h('span', { class: 'cv-text-tile' }, thumb.text.split(/\s+/).slice(0, 4).join(' ')));
  } else if (thumb.kind === 'code') {
    box.append(h('span', { class: 'cv-code-tile' }, svg(icon('code', 16)), h('span', {}, thumb.language)));
  } else if (thumb.kind === 'font') {
    box.append(h('span', { class: 'cv-aa-tile', style: `font-family: "${thumb.family.replace(/["\\]/g, '')}", system-ui` }, 'Aa'));
  } else {
    // Our own data URL, made from the capture or the site icon.
    if (!/^data:image\//.test(thumb.src)) return null;
    box.append(h('img', { src: thumb.src, alt: '' }));
  }
  return box;
}

export interface Part {
  id: string;
  kind: PartKind;
  label: string;
}

/** What the receipt says and offers. */
export interface Receipt {
  space: string;
  /** Code, 4 colours, 2 fonts… */
  parts: string[];
  /** One more line for the sub text: no motion found, free saves left. */
  note?: string | null;
  swatches: string[];
  thumb?: SavedThumb;
  /** Opens the save in CreativeVault. False when nothing could open it. */
  open?: () => Promise<boolean>;
  /** Copies the save as Markdown for an AI. False when the clipboard refused. */
  copy?: () => Promise<boolean>;
}

/** How long a receipt with buttons stays once the pointer and focus have left it. */
export const RECEIPT_MS = 8000;
const EASE = 'cubic-bezier(0.22, 1, 0.36, 1)';

export class ProgressCard {
  readonly el: HTMLDivElement;
  private readonly headline = h('div', { class: 'cv-headline' }, 'Saving');
  private readonly sub = h('div', { class: 'cv-sub' }, '');
  private readonly ticks: HTMLDivElement[];
  private readonly parts = new Map<string, HTMLLIElement>();
  private readonly partList = h('ul', { class: 'cv-parts' });
  private readonly titleRow: HTMLDivElement;
  private readonly body: HTMLDivElement;
  private value = 0;
  private mountTimer = 0;
  private layer: HTMLElement | null = null;
  private held = 0;
  private closed: (() => void) | null = null;

  constructor(parts: Part[], private readonly onClose: () => void) {
    this.ticks = Array.from({ length: TICKS }, () => h('div', { class: 'cv-tick' }));
    for (const part of parts) {
      const li = h(
        'li',
        { class: 'cv-part', 'data-kind': part.kind, 'data-part': part.id },
        svg(icon(PART_ICON[part.kind], 16)),
        h('span', {}, part.label),
        svg(icon('check', 16), 'cv-icon cv-done'),
      );
      this.parts.set(part.id, li);
      this.partList.append(li);
    }
    this.body = h(
      'div',
      { class: 'cv-body' },
      h('div', { class: 'cv-ticks', role: 'progressbar', 'aria-label': 'Saving', 'aria-valuemin': '0', 'aria-valuemax': '100', 'aria-valuenow': '0' }, ...this.ticks),
      this.partList,
    );
    this.el = h(
      'div',
      {
        class: 'cv-card',
        role: 'status',
        'aria-live': 'polite',
        'data-testid': 'cv-progress',
      },
      (this.titleRow = h('div', { class: 'cv-title-row' }, h('div', { class: 'cv-title-text' }, this.headline, this.sub))),
      this.body,
    );
    // Hovering or focusing the toast keeps it.
    this.el.addEventListener('pointerenter', () => this.held++);
    this.el.addEventListener('pointerleave', () => (this.held = Math.max(0, this.held - 1)));
    this.el.addEventListener('focusin', () => this.el.setAttribute('data-focused', ''));
    this.el.addEventListener('focusout', (e) => {
      if (!this.el.contains(e.relatedTarget as Node | null)) this.el.removeAttribute('data-focused');
    });
  }

  /** Shows the card after `delay` ms unless the save is done by then. */
  mountAfter(layer: HTMLElement, delay = 500) {
    this.layer = layer;
    if (delay <= 0) return this.mountNow();
    this.mountTimer = window.setTimeout(() => this.mountNow(), delay);
  }

  private mountNow() {
    window.clearTimeout(this.mountTimer);
    if (!this.el.isConnected && this.layer) this.layer.append(this.el);
  }

  /** Replaced or given up: it never shows, and goes if it is on screen. */
  cancel() {
    window.clearTimeout(this.mountTimer);
    this.layer = null;
    this.el.remove();
  }

  get mounted(): boolean {
    return this.el.isConnected;
  }

  setSubtitle(text: string) {
    this.sub.textContent = text;
  }

  /** 0 to 100. */
  setProgress(value: number) {
    this.value = Math.max(this.value, Math.min(100, Math.round(value)));
    const on = Math.round((this.value / 100) * TICKS);
    this.ticks.forEach((t, i) => (i < on ? t.setAttribute('data-on', '') : t.removeAttribute('data-on')));
    this.body.firstElementChild?.setAttribute('aria-valuenow', String(this.value));
  }

  /** Ticks a part off; `info` marks one that is saved but not as asked (no motion found). */
  partDone(id: string, label?: string, tone: 'done' | 'info' = 'done') {
    const li = this.parts.get(id);
    if (!li) return;
    li.setAttribute('data-done', '');
    if (tone === 'info') {
      li.setAttribute('data-tone', 'info');
      li.lastElementChild?.replaceWith(svg(icon('info', 16), 'cv-icon cv-done'));
    }
    if (label) li.children[1]!.textContent = label;
  }

  removePart(id: string) {
    this.parts.get(id)?.remove();
    this.parts.delete(id);
  }

  /**
   * The card becomes the receipt. A card on screen changes shape smoothly
   * (FLIP, 220 ms) while its content crossfades; a save that never showed
   * the card rises in as the toast. Returns the thumbnail, for the preview
   * to land in.
   */
  saved(input: Receipt): HTMLElement | null {
    window.clearTimeout(this.mountTimer);
    const wasShown = this.mounted;
    const first = wasShown ? this.el.getBoundingClientRect() : null;
    this.setProgress(100);
    for (const id of this.parts.keys()) if (!this.parts.get(id)!.hasAttribute('data-done')) this.partDone(id);
    this.el.setAttribute('data-state', 'saved');
    this.headline.textContent = `Saved to ${input.space}`;
    this.sub.textContent = [input.parts.join(' · '), input.note].filter(Boolean).join(' · ');
    const thumb = thumbFor(input.thumb ?? null);
    if (thumb) this.titleRow.prepend(thumb);
    const close = h(
      'button',
      { type: 'button', class: 'cv-close cv-close-small', 'aria-label': 'Close', onclick: (e: Event) => e.isTrusted && this.dismiss() },
      svg(icon('x', 12)),
    );
    this.titleRow.append(close);
    this.body.replaceChildren(this.receiptActions(input));
    this.mountNow();
    if (first && !prefersReducedMotion()) {
      const last = this.el.getBoundingClientRect();
      if (last.width > 0 && last.height > 0) {
        this.el.animate(
          [{ transform: `translate(${first.right - last.right}px, ${first.bottom - last.bottom}px) scale(${first.width / last.width}, ${first.height / last.height})` }, { transform: 'none' }],
          { duration: 220, easing: EASE },
        );
      }
    }
    if (wasShown) {
      for (const part of [this.titleRow, this.body]) part.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 220, easing: EASE });
    }
    return thumb;
  }

  private receiptActions(input: Receipt): HTMLDivElement {
    const dots = h(
      'div',
      { class: 'cv-dots', 'aria-hidden': 'true' },
      ...input.swatches.slice(0, 5).map((hex) => h('span', { class: 'cv-dot', style: `background:${hex}` })),
    );
    const actions = h('div', { class: 'cv-receipt-actions' }, dots);
    if (input.copy) {
      const copy = h('button', { type: 'button', class: 'cv-btn cv-btn-secondary cv-btn-small', 'data-testid': 'cv-copy-ai' }, 'Copy for AI');
      copy.addEventListener('click', (e) => {
        if (!e.isTrusted) return;
        void input.copy!().then((ok) => {
          copy.textContent = ok ? 'Copied' : 'Couldn’t copy';
          window.setTimeout(() => (copy.textContent = 'Copy for AI'), 1600);
        });
      });
      actions.append(copy);
    }
    if (input.open) {
      const open = h('button', { type: 'button', class: 'cv-btn cv-btn-primary cv-btn-small', 'data-testid': 'cv-open' }, 'Open');
      open.addEventListener('click', (e) => {
        if (!e.isTrusted) return;
        void input.open!().then((ok) => {
          if (ok) return this.dismiss();
          // Never a button that does nothing: say what to do instead.
          open.remove();
          this.sub.textContent = 'Open CreativeVault on your Mac to see it.';
        });
      });
      actions.append(open);
    }
    return actions;
  }

  /**
   * Waits until the toast has been left alone for `ms` (the pointer and
   * focus elsewhere), or until it is closed. Then it fades out.
   */
  async linger(ms = RECEIPT_MS) {
    let idle = 0;
    let last = performance.now();
    await new Promise<void>((resolve) => {
      this.closed = resolve;
      const tick = () => {
        if (!this.el.isConnected) return resolve();
        const now = performance.now();
        if (this.held || this.el.hasAttribute('data-focused')) idle = 0;
        else idle += now - last;
        last = now;
        if (idle >= ms) return resolve();
        window.setTimeout(tick, 100);
      };
      tick();
    });
    await this.leave(0);
  }

  /** Closes the toast now. */
  dismiss() {
    this.closed?.();
    this.closed = null;
    this.onClose();
  }

  error(title: string, detail: string, retry?: () => void) {
    window.clearTimeout(this.mountTimer);
    this.el.setAttribute('data-state', 'error');
    this.el.setAttribute('role', 'alert');
    // The headline says what happened; the banner under it says what to do.
    this.headline.textContent = title;
    this.sub.textContent = '';
    const actions = h(
      'div',
      { class: 'cv-actions' },
      h('button', { type: 'button', class: 'cv-btn cv-btn-secondary', onclick: (e: Event) => e.isTrusted && this.onClose() }, 'Close'),
      retry ? h('button', { type: 'button', class: 'cv-btn cv-btn-primary', onclick: (e: Event) => e.isTrusted && retry() }, 'Try again') : null,
    );
    this.body.replaceChildren(banner('error', '', detail), actions);
    this.mountNow();
    focusQuietly(actions.lastElementChild as HTMLButtonElement | null, this.el);
  }

  /** Fades out and removes itself. */
  async leave(after = 1200) {
    window.clearTimeout(this.mountTimer);
    await wait(after);
    this.el.setAttribute('data-leaving', '');
    await wait(prefersReducedMotion() ? 120 : 300);
    this.el.remove();
  }
}

export function banner(tone: 'info' | 'error', title: string, detail: string): HTMLDivElement {
  return h(
    'div',
    { class: 'cv-banner', 'data-tone': tone },
    svg(icon(tone === 'error' ? 'x-circle' : 'info', 20)),
    h('div', { class: 'cv-banner-text' }, title ? h('div', { class: 'cv-banner-title' }, title) : null, detail ? h('div', { class: 'cv-banner-detail' }, detail) : null),
  );
}

/**
 * Gives a card's button the focus, so Return, Space and Tab work at once,
 * without the focus ring: the ring shows once a key is pressed, as in the
 * popup. Focused as the card appears, Chrome would otherwise ring it even
 * for a mouse user.
 */
export function focusQuietly(button: HTMLElement | null | undefined, card: HTMLElement) {
  if (!button) return;
  const win = card.ownerDocument.defaultView;
  card.setAttribute('data-quiet-focus', '');
  const ring = () => {
    card.removeAttribute('data-quiet-focus');
    win?.removeEventListener('keydown', ring, true);
  };
  win?.addEventListener('keydown', ring, true);
  button.focus({ preventScroll: true });
}

/** One line that asks nothing of the person: no button and no focus. The caller takes it away. */
export function lineCard(title: string): HTMLDivElement {
  return h('div', { class: 'cv-card', role: 'status', 'data-testid': 'cv-notice' }, banner('info', title, ''));
}

/** A small card for problems that happen before a save starts. */
export function noticeCard(title: string, detail: string, onClose: () => void, action?: { label: string; run: () => void }): HTMLDivElement {
  const card = h(
    'div',
    { class: 'cv-card', role: 'alert', 'data-testid': 'cv-notice' },
    banner('error', title, detail),
    h(
      'div',
      { class: 'cv-actions' },
      h('button', { type: 'button', class: 'cv-btn cv-btn-secondary', onclick: (e: Event) => e.isTrusted && onClose() }, 'Close'),
      action ? h('button', { type: 'button', class: 'cv-btn cv-btn-primary', onclick: (e: Event) => e.isTrusted && action.run() }, action.label) : null,
    ),
  );
  return card;
}
