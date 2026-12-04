// Capture progress card: one bar that fills from 0 to 100 percent while the
// save runs, and parts that tick off as they land. The bar takes at least
// FILL.min ms, fast at first and gentle at the end, and never reaches the end
// before the save has: a slow save creeps toward FILL.cap and completes when
// it is done. Then a short success moment (the bar turns green, a check draws
// in), and the card becomes the receipt toast: the real preview, "Saved to
// <space>", what was kept, a few of its colours, Copy for AI and Open. The
// toast stays while the pointer or focus is on it. Errors stop the bar and
// say what happened in the headline and what to do under it. Under reduced
// motion the bar does not animate: the card shows saving, then saved.
// The part rows tick off as the bar passes their share of it, so a list
// never says done while the bar is still near the start.

import { h, prefersReducedMotion, svg, wait } from '../../ui/dom';
import { icon, phosphor, type IconName } from '../../ui/icons';
import { fontSampleStyle } from './fontSample';

/** The save fill, in ms and percent. */
export const FILL = {
  /** The shortest a fill takes, start to full, however fast the save. */
  min: 1200,
  /** The shortest finish, from where the bar is when the save lands to full. */
  finish: 360,
  /** Where a save still running creeps toward, never past. */
  cap: 90,
  /** How fast it creeps: about two thirds of the cap after this long. */
  tau: 800,
  /** The success moment, before the card becomes the receipt. */
  success: 400,
  /** Esc or Done once the save has landed: the rest of the fill takes this long… */
  hurry: 200,
  /** …and the success moment this long, so the receipt still shows, soon. */
  hurrySuccess: 240,
  /** How fast the bar still moves as it reaches full, as a share of its average speed. */
  endSpeed: 0.4,
} as const;

/** Where the bar is `t` ms into a save that is still running: fast at first, slowing toward the cap. */
export function creep(t: number): number {
  return FILL.cap * (1 - Math.exp(-Math.max(0, t) / FILL.tau));
}

/** How long the bar takes from where it is to full, for a save that landed `doneAt` ms in. */
export function finishMs(doneAt: number): number {
  return Math.max(FILL.finish, FILL.min - doneAt);
}

/** When the bar is full, in ms from the start, for a save that landed `doneAt` ms in. */
export function fullAt(doneAt: number): number {
  return doneAt + finishMs(doneAt);
}

/**
 * Ease out: quick to start and slower at the end, but still moving as it
 * arrives (FILL.endSpeed), so it never seems stuck just short of full.
 */
export function easeOut(x: number): number {
  const k = FILL.endSpeed;
  return k * x + (1 - k) * (1 - (1 - x) ** 2);
}

/** Where a part's row ticks off: part `i` of `n` once the bar passes this, in percent. */
export function partShare(i: number, n: number): number {
  return (100 * (i + 1)) / (n + 1);
}

/**
 * The bar, 0 to 100, `t` ms after the save started. `doneAt` is when the
 * save landed, or null while it runs. Continuous, never falling back, and
 * 100 only from fullAt(doneAt) on.
 */
export function fillAt(t: number, doneAt: number | null): number {
  if (doneAt === null || t <= doneAt) return creep(t);
  const from = creep(doneAt);
  const x = Math.min(1, (t - doneAt) / finishMs(doneAt));
  return from + (100 - from) * easeOut(x);
}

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
    box.append(h('span', { class: 'cv-aa-tile', style: fontSampleStyle(thumb.family) }, 'Aa'));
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
  /** One more line for the sub text, such as no motion found. */
  note?: string | null;
  swatches: string[];
  thumb?: SavedThumb;
  /** Opens the save in CreativeVault. False when nothing could open it. */
  open?: () => Promise<boolean>;
  /** Copies the save as Markdown for an AI. False when the clipboard refused. */
  copy?: () => Promise<boolean>;
  /** Said in the sub text after a copy that could not take everything, such as an animation's video. */
  copied?: string | null;
  /** The preview will fly into the thumbnail: it stays empty until it lands. */
  landing?: boolean;
}

/** How long a receipt with buttons stays once the pointer and focus have left it. */
export const RECEIPT_MS = 8000;
const EASE = 'cubic-bezier(0.22, 1, 0.36, 1)';

export class ProgressCard {
  readonly el: HTMLDivElement;
  private readonly headline = h('div', { class: 'cv-headline' }, 'Saving');
  private readonly sub = h('div', { class: 'cv-sub' }, '');
  private readonly parts = new Map<string, HTMLLIElement>();
  private readonly partList = h('ul', { class: 'cv-parts' });
  private readonly titleRow: HTMLDivElement;
  private readonly body: HTMLDivElement;
  /** The track, the fill in it, and the check of the success moment. */
  private readonly meter: HTMLDivElement;
  private readonly fill: HTMLDivElement;
  private readonly check: HTMLSpanElement;
  /** The save's own progress, 0 to 100: what the bar shows under reduced motion. */
  private value = 0;
  /** What the bar shows, 0 to 100. */
  private shown = -1;
  /** When the bar started, by performance.now(); null until the card is on screen. */
  private startedAt: number | null = null;
  /** When the save landed, in ms from the start; null while it runs. */
  private doneAt: number | null = null;
  /** The receipt's keys while it shows: C and O. */
  private readonly keys = new Map<string, () => void>();
  /** The receipt still to show once the bar is full, and who waits for it. */
  private landing: { input: Receipt; resolve: (thumb: HTMLElement | null) => void } | null = null;
  /** Hurried by Esc or Done: the bar runs from `from` to full in FILL.hurry ms from `at`. */
  private rush: { at: number; from: number } | null = null;
  /** Esc or Done asked for the receipt sooner. */
  private hurried = false;
  /** When the success moment began, by performance.now(). */
  private fullSince = 0;
  /** Parts saved whose row has not ticked yet: it ticks once the bar passes its share. */
  private readonly waiting = new Set<string>();
  /** The track's width in px, read once, so the fill moves by whole device pixels. */
  private trackWidth = 0;
  private frame = 0;
  private finishTimer = 0;
  private mountTimer = 0;
  private layer: HTMLElement | null = null;
  /** Cancelled, or replaced by another flow's card: it never shows its receipt. */
  private gone = false;
  private failed = false;
  private held = 0;
  private closed: (() => void) | null = null;

  constructor(parts: Part[], private readonly onClose: () => void) {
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
    this.fill = h('div', { class: 'cv-meter-fill' }) as HTMLDivElement;
    this.meter = h(
      'div',
      { class: 'cv-meter', role: 'progressbar', 'aria-label': 'Saving', 'aria-valuemin': '0', 'aria-valuemax': '100', 'aria-valuenow': '0' },
      this.fill,
    ) as HTMLDivElement;
    // The check draws in from the left: a window that opens over it, by transform only.
    this.check = h(
      'span',
      { class: 'cv-meter-check', 'aria-hidden': 'true' },
      h('span', { class: 'cv-wipe' }, h('span', { class: 'cv-wipe-in' }, svg(phosphor('check', 16)))),
    ) as HTMLSpanElement;
    this.body = h('div', { class: 'cv-body' }, this.meter, this.partList);
    this.el = h(
      'div',
      {
        class: 'cv-card',
        role: 'status',
        // Quiet while it fills: the page says "Saved to <space>" once, as the
        // save lands, and the receipt speaks up for what changes after that.
        'aria-live': 'off',
        'data-testid': 'cv-progress',
        'data-state': 'saving',
      },
      (this.titleRow = h('div', { class: 'cv-title-row' }, h('div', { class: 'cv-title-text' }, this.headline, this.sub), this.check)),
      this.body,
    );
    this.draw(0);
    // Hovering or focusing the toast keeps it.
    this.el.addEventListener('pointerenter', () => this.held++);
    this.el.addEventListener('pointerleave', () => (this.held = Math.max(0, this.held - 1)));
    this.el.addEventListener('focusin', () => this.el.setAttribute('data-focused', ''));
    this.el.addEventListener('focusout', (e) => {
      if (!this.el.contains(e.relatedTarget as Node | null)) this.el.removeAttribute('data-focused');
    });
  }

  /** Shows the card after `delay` ms, or sooner when mountNow() or the save says so. */
  mountAfter(layer: HTMLElement, delay = 500) {
    this.layer = layer;
    if (delay <= 0) return this.mountNow();
    this.mountTimer = window.setTimeout(() => this.mountNow(), delay);
  }

  /**
   * Shows the card only when mountNow() or the save says so: for a save that
   * takes its pictures first, so the card is never on screen for a capture
   * that would have to hide it.
   */
  mountLater(layer: HTMLElement) {
    window.clearTimeout(this.mountTimer);
    this.layer = layer;
  }

  /** Shows the card now, if it is meant to show and is not yet on screen. The bar starts here. */
  mountNow() {
    window.clearTimeout(this.mountTimer);
    if (this.gone || this.el.isConnected || !this.layer) return;
    this.layer.append(this.el);
    this.start();
  }

  /**
   * The same save goes on with more parts: this card takes the place of
   * `before`, and its bar goes on from where that one was, with no new
   * entrance. A card not yet shown keeps its pending start.
   */
  continueFrom(before: ProgressCard, layer: HTMLElement, delay: number) {
    this.layer = layer;
    if (before.el.isConnected && before.startedAt !== null) {
      this.startedAt = before.startedAt;
      this.el.setAttribute('data-instant', '');
      before.el.replaceWith(this.el);
      before.stopFill();
      before.gone = true;
      this.start();
    } else {
      before.cancel();
      this.mountAfter(layer, delay);
    }
  }

  /** Still saving: on screen or about to be, with no receipt and no error yet. */
  get saving(): boolean {
    return !this.gone && !this.failed && this.doneAt === null;
  }

  /** The save has landed and the bar is on its way to the receipt, which is not up yet. */
  get pending(): boolean {
    return this.landing !== null && !this.gone;
  }

  /**
   * Esc or Done before the receipt is up: the bar runs on to full in
   * FILL.hurry ms and the success moment is shorter, so the person still
   * sees where the save went, without the wait.
   */
  hurry() {
    if (!this.landing || this.hurried || this.gone || this.startedAt === null || this.doneAt === null) return;
    this.hurried = true;
    window.clearTimeout(this.finishTimer);
    if (this.el.getAttribute('data-fill') === 'full') {
      const left = FILL.success - (performance.now() - this.fullSince);
      this.finishTimer = window.setTimeout(() => this.land(), Math.max(0, Math.min(left, FILL.hurrySuccess)));
      return;
    }
    const now = performance.now() - this.startedAt;
    const left = fullAt(this.doneAt) - now;
    if (left > FILL.hurry) {
      this.rush = { at: now, from: Math.max(0, this.shown) };
      this.start();
    }
    this.finishTimer = window.setTimeout(() => this.full(FILL.hurrySuccess), Math.max(0, Math.min(left, FILL.hurry)));
  }

  /** Replaced or given up: it never shows, and goes if it is on screen. */
  cancel() {
    window.clearTimeout(this.mountTimer);
    this.stopFill();
    this.gone = true;
    this.landing?.resolve(null);
    this.landing = null;
    this.layer = null;
    this.el.remove();
  }

  get mounted(): boolean {
    return this.el.isConnected;
  }

  setSubtitle(text: string) {
    this.sub.textContent = text;
  }

  /** The save's own progress, 0 to 100. The bar follows it only under reduced motion; otherwise it runs on time. */
  setProgress(value: number) {
    this.value = Math.max(this.value, Math.min(100, Math.round(value)));
    if (prefersReducedMotion()) this.draw(this.value);
  }

  /**
   * A part is saved; `info` marks one that is saved but not as asked (no
   * motion found). Its row ticks off once the bar has passed its share, at
   * once under reduced motion.
   */
  partDone(id: string, label?: string, tone: 'done' | 'info' = 'done') {
    const li = this.parts.get(id);
    if (!li) return;
    if (!li.hasAttribute('data-done')) {
      this.waiting.add(id);
      if (prefersReducedMotion()) this.tickParts(100);
      else this.tickParts(this.shown);
    }
    if (tone === 'info') {
      li.setAttribute('data-tone', 'info');
      li.lastElementChild?.replaceWith(svg(icon('info', 16), 'cv-icon cv-done'));
    }
    if (label) li.children[1]!.textContent = label;
  }

  removePart(id: string) {
    this.parts.get(id)?.remove();
    this.parts.delete(id);
    this.waiting.delete(id);
  }

  /** Ticks off the waiting rows whose share the bar has passed. */
  private tickParts(value: number) {
    if (!this.waiting.size) return;
    const ids = [...this.parts.keys()];
    for (const id of [...this.waiting]) {
      if (value < partShare(ids.indexOf(id), ids.length)) continue;
      this.waiting.delete(id);
      this.parts.get(id)?.setAttribute('data-done', '');
    }
  }

  /** The bar starts with the card on screen (once). */
  private start() {
    if (this.startedAt === null) this.startedAt = performance.now();
    if (prefersReducedMotion()) return this.draw(this.value);
    cancelAnimationFrame(this.frame);
    const tick = () => {
      if (this.startedAt === null || this.failed || this.gone) return;
      const t = performance.now() - this.startedAt;
      const rush = this.rush;
      this.draw(rush ? rush.from + (100 - rush.from) * easeOut(Math.min(1, (t - rush.at) / FILL.hurry)) : fillAt(t, this.doneAt));
      if (this.shown < 100) this.frame = requestAnimationFrame(tick);
    };
    tick();
  }

  private stopFill() {
    cancelAnimationFrame(this.frame);
    window.clearTimeout(this.finishTimer);
  }

  /**
   * The bar at `value` percent: one transform by whole device pixels (a
   * fractional one shows a seam), and the number for assistive tech.
   */
  private draw(value: number) {
    const v = Math.max(0, Math.min(100, value));
    if (v === this.shown) return;
    this.shown = v;
    if (!this.trackWidth && this.meter.isConnected) this.trackWidth = this.meter.clientWidth;
    if (this.trackWidth > 0) {
      const dpr = window.devicePixelRatio || 1;
      const px = Math.round(((v - 100) / 100) * this.trackWidth * dpr) / dpr;
      this.fill.style.transform = `translateX(${px === 0 ? 0 : px}px)`;
    } else this.fill.style.transform = `translateX(${(v - 100).toFixed(2)}%)`;
    this.meter.setAttribute('aria-valuenow', String(Math.floor(v)));
    this.tickParts(v);
  }

  /**
   * The save landed. The bar runs on to full (at least FILL.min ms from its
   * start), turns green with a check, and the card becomes the receipt.
   * Resolves with the receipt's thumbnail, for the preview to land in, once
   * the receipt is on screen; null when the card went meanwhile. Under
   * reduced motion the receipt shows at once.
   */
  saved(input: Receipt): Promise<HTMLElement | null> {
    window.clearTimeout(this.mountTimer);
    if (this.gone || this.landing) return Promise.resolve(null);
    // Every part is in; the rows still waiting tick off as the bar passes them.
    for (const [id, li] of this.parts) if (!li.hasAttribute('data-done')) this.waiting.add(id);
    this.value = 100;
    // A save that never showed the card shows it now, and its bar fills from 0.
    this.mountNow();
    if (!this.layer && !this.el.isConnected) return Promise.resolve(null);
    this.el.setAttribute('data-landed', '');
    if (prefersReducedMotion() || this.startedAt === null) {
      this.doneAt = 0;
      this.draw(100);
      this.tickParts(100);
      return Promise.resolve(this.receipt(input));
    }
    this.doneAt = performance.now() - this.startedAt;
    const left = fullAt(this.doneAt) - this.doneAt;
    // Timers, not frames, decide when: a tab in the background has no frames.
    return new Promise((resolve) => {
      this.landing = { input, resolve };
      this.finishTimer = window.setTimeout(() => this.full(FILL.success), left);
    });
  }

  /** The bar is full: it turns green, the check draws in, and after `ms` the receipt shows. */
  private full(ms: number) {
    if (this.went()) return this.land();
    cancelAnimationFrame(this.frame);
    this.draw(100);
    this.el.setAttribute('data-fill', 'full');
    this.headline.textContent = 'Saved';
    this.fullSince = performance.now();
    this.finishTimer = window.setTimeout(() => this.land(), ms);
  }

  /** The success moment is over: the receipt, unless the card went meanwhile. */
  private land() {
    const landing = this.landing;
    this.landing = null;
    landing?.resolve(this.went() ? null : this.receipt(landing.input));
  }

  /** Taken off the screen by another flow (faded out, or removed) after it showed. */
  private went(): boolean {
    return this.gone || this.el.hasAttribute('data-closing') || !this.el.isConnected;
  }

  /**
   * The card becomes the receipt: it changes shape smoothly (FLIP, 220 ms)
   * while its content crossfades. Returns the thumbnail.
   */
  private receipt(input: Receipt): HTMLElement | null {
    this.stopFill();
    const first = this.el.isConnected ? this.el.getBoundingClientRect() : null;
    this.el.removeAttribute('data-fill');
    this.el.setAttribute('data-state', 'saved');
    this.check.remove();
    this.headline.textContent = `Saved to ${input.space}`;
    this.sub.textContent = [input.parts.join(' · '), input.note].filter(Boolean).join(' · ');
    const thumb = thumbFor(input.thumb ?? null);
    // Empty until the preview lands in it (liftAndLand), so it never shows twice.
    if (thumb && input.landing && !prefersReducedMotion()) thumb.setAttribute('data-landing', '');
    if (thumb) this.titleRow.prepend(thumb);
    const close = h(
      'button',
      { type: 'button', class: 'cv-close cv-close-small', 'aria-label': 'Close', onclick: (e: Event) => e.isTrusted && this.dismiss() },
      svg(icon('x', 12)),
    );
    this.titleRow.append(close);
    this.body.replaceChildren(this.receiptActions(input));
    if (first && !prefersReducedMotion()) {
      const last = this.el.getBoundingClientRect();
      if (last.width > 0 && last.height > 0 && first.width > 0) {
        this.el.animate?.(
          [{ transform: `translate(${first.right - last.right}px, ${first.bottom - last.bottom}px) scale(${first.width / last.width}, ${first.height / last.height})` }, { transform: 'none' }],
          { duration: 220, easing: EASE },
        );
      }
      for (const part of [this.titleRow, this.body]) part.animate?.([{ opacity: 0 }, { opacity: 1 }], { duration: 220, easing: EASE });
    }
    // The receipt speaks for itself from now on (Copied, Open CreativeVault…), not for what it just became.
    window.setTimeout(() => this.el.getAttribute('data-state') === 'saved' && this.el.setAttribute('aria-live', 'polite'), 100);
    return thumb;
  }

  /** The pointer or the focus is on the card. */
  get engaged(): boolean {
    return this.held > 0 || this.el.hasAttribute('data-focused');
  }

  /**
   * C copies the save for AI and O opens it, as their buttons do, while the
   * receipt shows. True when the key was used.
   */
  takeKey(key: string): boolean {
    if (this.el.getAttribute('data-state') !== 'saved' || !this.el.isConnected) return false;
    const run = this.keys.get(key.toLowerCase());
    if (!run) return false;
    run();
    return true;
  }

  private receiptActions(input: Receipt): HTMLDivElement {
    this.keys.clear();
    const dots = h(
      'div',
      { class: 'cv-dots', 'aria-hidden': 'true' },
      ...input.swatches.slice(0, 5).map((hex) => h('span', { class: 'cv-dot', style: `background:${hex}` })),
    );
    const actions = h('div', { class: 'cv-receipt-actions' }, dots);
    if (input.copy) {
      const copy = h('button', { type: 'button', class: 'cv-btn cv-btn-secondary cv-btn-small', 'data-testid': 'cv-copy-ai', 'aria-keyshortcuts': 'C', title: 'Copy for AI (C)' }, 'Copy for AI');
      const run = () =>
        void input.copy!().then((ok) => {
          copy.textContent = ok ? 'Copied' : 'Couldn’t copy';
          if (ok && input.copied) this.sub.textContent = input.copied;
          window.setTimeout(() => (copy.textContent = 'Copy for AI'), 1600);
        });
      copy.addEventListener('click', (e) => e.isTrusted && run());
      this.keys.set('c', run);
      actions.append(copy);
    }
    if (input.open) {
      const open = h('button', { type: 'button', class: 'cv-btn cv-btn-primary cv-btn-small', 'data-testid': 'cv-open', 'aria-keyshortcuts': 'O', title: 'Open in CreativeVault (O)' }, 'Open');
      const run = () =>
        void input.open!().then((ok) => {
          if (ok) return this.dismiss();
          // Never a button that does nothing: say what to do instead.
          open.remove();
          this.keys.delete('o');
          this.sub.textContent = 'Open CreativeVault on your Mac to see it.';
        });
      open.addEventListener('click', (e) => e.isTrusted && run());
      this.keys.set('o', run);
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
    // The bar stops where it is; the card says what happened instead.
    this.stopFill();
    this.failed = true;
    this.landing?.resolve(null);
    this.landing = null;
    this.el.removeAttribute('data-fill');
    // An alert speaks at once.
    this.el.removeAttribute('aria-live');
    this.check.remove();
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
