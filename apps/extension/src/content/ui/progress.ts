// Capture progress card: parts tick off as they land, 34 ticks fill left to
// right (blue while saving, green at 100). When the save lands the card
// settles into a small toast: the real preview and "Saved to <space>".
// Errors replace the body with a banner that says what to do.

import { formatBytes, h, prefersReducedMotion, svg, wait } from '../../ui/dom';
import { icon, type IconName } from '../../ui/icons';

const TICKS = 34;

export type PartKind = 'section' | 'fonts' | 'colours' | 'motion' | 'image' | 'page' | 'link';

const PART_ICON: Record<PartKind, IconName> = {
  section: 'layout',
  fonts: 'type',
  colours: 'droplet',
  motion: 'play',
  image: 'image',
  page: 'layers',
  link: 'link',
};

/** What the saved toast shows: the real preview, else what the save holds. */
export type SavedThumb =
  | { kind: 'image' | 'icon' | 'favicon'; src: string }
  | { kind: 'colours'; hexes: string[] }
  | { kind: 'font'; family: string }
  | null;

function thumbFor(thumb: SavedThumb): HTMLElement | null {
  if (!thumb) return null;
  const box = h('span', { class: 'cv-saved-thumb', 'data-kind': thumb.kind, 'aria-hidden': 'true' });
  if (thumb.kind === 'colours') {
    box.append(h('span', { class: 'cv-chips' }, ...thumb.hexes.slice(0, 4).map((hex) => h('span', { style: `background:${hex}` }))));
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

export class ProgressCard {
  readonly el: HTMLDivElement;
  private readonly headline = h('div', { class: 'cv-headline' }, 'Saving');
  private readonly sub = h('div', { class: 'cv-sub' }, '');
  private readonly percent = h('span', {}, '0%');
  private readonly ticks: HTMLDivElement[];
  private readonly parts = new Map<string, HTMLLIElement>();
  private readonly partList = h('ul', { class: 'cv-parts' });
  private readonly titleRow: HTMLDivElement;
  private readonly body: HTMLDivElement;
  private value = 0;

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
      { style: 'display:contents' },
      h('div', { class: 'cv-progress-row' }, h('span', {}, 'Progress'), this.percent),
      h('div', { class: 'cv-ticks', 'aria-hidden': 'true' }, ...this.ticks),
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
  }

  setSubtitle(text: string) {
    this.sub.textContent = text;
  }

  /** 0 to 100. */
  setProgress(value: number) {
    this.value = Math.max(this.value, Math.min(100, Math.round(value)));
    this.percent.textContent = `${this.value}%`;
    const on = Math.round((this.value / 100) * TICKS);
    this.ticks.forEach((t, i) => (i < on ? t.setAttribute('data-on', '') : t.removeAttribute('data-on')));
  }

  partDone(id: string, label?: string) {
    const li = this.parts.get(id);
    if (!li) return;
    li.setAttribute('data-done', '');
    if (label) li.children[1]!.textContent = label;
  }

  removePart(id: string) {
    this.parts.get(id)?.remove();
    this.parts.delete(id);
  }

  saved(input: { space: string; parts: number; bytes: number; thumb?: SavedThumb }) {
    this.setProgress(100);
    for (const id of this.parts.keys()) this.partDone(id);
    this.el.setAttribute('data-state', 'saved');
    this.headline.textContent = `Saved to ${input.space}`;
    this.sub.textContent = `${input.parts} ${input.parts === 1 ? 'part' : 'parts'} · ${formatBytes(input.bytes)}`;
    const thumb = thumbFor(input.thumb ?? null);
    if (thumb) this.titleRow.prepend(thumb);
  }

  error(title: string, detail: string, retry?: () => void) {
    this.el.setAttribute('data-state', 'error');
    this.el.setAttribute('role', 'alert');
    this.headline.textContent = 'Not saved';
    this.sub.textContent = '';
    const actions = h(
      'div',
      { class: 'cv-actions' },
      h('button', { type: 'button', class: 'cv-btn cv-btn-secondary', onclick: (e: Event) => e.isTrusted && this.onClose() }, 'Close'),
      retry ? h('button', { type: 'button', class: 'cv-btn cv-btn-primary', onclick: (e: Event) => e.isTrusted && retry() }, 'Try again') : null,
    );
    this.body.replaceChildren(banner('error', title, detail), actions);
    (actions.lastElementChild as HTMLButtonElement | null)?.focus({ preventScroll: true });
  }

  /** Fades out and removes itself. */
  async leave(after = 1200) {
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
    h('div', { class: 'cv-banner-text' }, h('div', { class: 'cv-banner-title' }, title), h('div', { class: 'cv-banner-detail' }, detail)),
  );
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
