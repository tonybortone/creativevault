// "Found on this page": every font and colour the page uses, ticked by
// default, saved as one font save and one colours save.

import type { FontEntry, PaletteEntry, Space } from '@creativevault/core';
import { folderIcon, icon } from '../../ui/icons';
import { h, plural, svg } from '../../ui/dom';
import { SpacePicker } from './spacePicker';
import { fontSampleStyle } from './fontSample';

export interface FoundSelection {
  fonts: FontEntry[];
  colours: PaletteEntry[];
  space: Space;
}

function weightsLabel(font: FontEntry): string {
  return `${font.usage} · ${plural(font.weights.length, 'weight')}`;
}

export class FoundPanel {
  readonly el: HTMLElement;
  private readonly fontsOn: boolean[];
  private readonly coloursOn: boolean[];
  private readonly saveButton: HTMLButtonElement;
  private readonly spaceButton: HTMLButtonElement;
  private readonly saveTo: HTMLDivElement;
  private space: Space | null = null;
  private spaces: Space[] = [];
  /** The site icon in the header: an empty tile until showIcon. */
  private icon: HTMLElement = h('span', { class: 'cv-favicon' });
  private picker: SpacePicker | null = null;

  constructor(
    private readonly input: { domain: string; fonts: FontEntry[]; colours: PaletteEntry[]; focus: 'fonts' | 'colours' },
    private readonly onSave: (selection: FoundSelection) => void,
    private readonly onClose: () => void,
    /** Makes a space from the New space row; null when it could not. */
    private readonly createSpace?: (name: string) => Promise<Space | null>,
  ) {
    this.fontsOn = input.fonts.map(() => true);
    this.coloursOn = input.colours.map(() => true);

    const fontRows = input.fonts.map((font, i) => {
      const row = h(
        'button',
        { type: 'button', class: 'cv-font-row', role: 'checkbox', 'aria-checked': 'true', 'data-family': font.family },
        h('span', { class: 'cv-check' }, svg(icon('check', 14))),
        h('span', { class: 'cv-aa', 'aria-hidden': 'true', style: fontSampleStyle(font.family, font.weights) }, 'Aa'),
        h('span', { class: 'cv-font-text' }, h('strong', {}, font.family), h('span', {}, weightsLabel(font))),
      );
      row.addEventListener('click', (e) => {
        if (!e.isTrusted) return;
        this.fontsOn[i] = !this.fontsOn[i];
        row.setAttribute('aria-checked', String(this.fontsOn[i]));
        this.update();
      });
      return row;
    });

    const swatches = input.colours.map((colour, i) => {
      const b = h(
        'button',
        {
          type: 'button',
          class: 'cv-swatch',
          'aria-pressed': 'true',
          'aria-label': `${colour.name} ${colour.hex}, ${colour.role}`,
          title: `${colour.hex} · ${colour.role}`,
          'data-hex': colour.hex,
          style: `background-color: ${colour.hex}`,
        },
        h('span', { class: 'cv-tickmark' }, svg(icon('check', 10))),
      );
      b.addEventListener('click', (e) => {
        if (!e.isTrusted) return;
        this.coloursOn[i] = !this.coloursOn[i];
        b.setAttribute('aria-pressed', String(this.coloursOn[i]));
        this.update();
      });
      return b;
    });

    this.spaceButton = h(
      'button',
      { type: 'button', class: 'cv-space-button', 'aria-haspopup': 'listbox', 'aria-expanded': 'false', disabled: true },
      'Loading…',
    );
    this.spaceButton.addEventListener('click', (e) => e.isTrusted && this.togglePicker());
    this.saveTo = h('div', { class: 'cv-save-to' }, h('span', {}, 'Save to'), this.spaceButton);
    this.saveButton = h('button', { type: 'button', class: 'cv-btn cv-btn-primary cv-btn-block', 'data-testid': 'cv-found-save' }, 'Save');
    this.saveButton.addEventListener('click', (e) => {
      if (!e.isTrusted || !this.space) return;
      this.onSave({
        fonts: input.fonts.filter((_, i) => this.fontsOn[i]),
        colours: input.colours.filter((_, i) => this.coloursOn[i]),
        space: this.space,
      });
    });

    const close = h('button', { type: 'button', class: 'cv-close', 'aria-label': 'Close' }, svg(icon('x', 16)));
    close.addEventListener('click', (e) => e.isTrusted && this.onClose());

    const titleId = 'cv-found-title';
    this.el = h(
      'aside',
      { class: 'cv-panel', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': titleId, 'data-testid': 'cv-found', 'data-entering': '' },
      h(
        'div',
        { class: 'cv-panel-head' },
        this.icon,
        h('div', { class: 'cv-panel-title' }, h('strong', { id: titleId }, `Found on ${input.domain}`), h('span', {}, 'Pick what to keep')),
        close,
      ),
      h(
        'section',
        { class: 'cv-group', 'aria-label': 'Fonts' },
        h('h3', { class: 'cv-group-title' }, `Fonts · ${input.fonts.length}`),
        ...(fontRows.length ? fontRows : [h('p', { class: 'cv-empty-note' }, 'No fonts found on this page.')]),
      ),
      h(
        'section',
        { class: 'cv-group', 'aria-label': 'Colours' },
        h('h3', { class: 'cv-group-title' }, `Colours · ${input.colours.length}`),
        // Each swatch with its hex under it, so what will be saved reads at a glance.
        h('div', { class: 'cv-swatches' }, ...swatches.map((b, i) => h('span', { class: 'cv-swatch-item' }, b, h('span', { class: 'cv-swatch-hex', 'aria-hidden': 'true' }, input.colours[i]!.hex)))),
      ),
      h('div', { class: 'cv-spacer' }),
      this.saveTo,
      this.saveButton,
    );
    this.el.addEventListener('keydown', (e) => {
      if (!e.isTrusted) return;
      if (e.key === 'Escape') {
        e.stopPropagation();
        if (this.picker) this.closePicker();
        else this.onClose();
      } else if (e.key === 'Tab') {
        // A modal dialog: Tab and Shift Tab loop inside it (WCAG 2.4.3).
        const order = this.focusable();
        if (!order.length) return;
        e.preventDefault();
        e.stopPropagation();
        const i = order.indexOf(e.composedPath()[0] as HTMLElement);
        const next = i < 0 ? (e.shiftKey ? order.length - 1 : 0) : (i + (e.shiftKey ? -1 : 1) + order.length) % order.length;
        order[next]!.focus({ preventScroll: true });
      }
    });
    requestAnimationFrame(() => requestAnimationFrame(() => this.el.removeAttribute('data-entering')));
    this.update();
    queueMicrotask(() => (input.focus === 'colours' ? swatches[0] : fontRows[0])?.focus({ preventScroll: true }));
  }

  private focusable(): HTMLElement[] {
    return [...this.el.querySelectorAll<HTMLElement>('button:not([disabled]), input:not([disabled])')].filter((el) => el.getClientRects().length > 0);
  }

  setSpaces(spaces: Space[], preferred: string | null) {
    this.spaces = spaces;
    this.space = spaces.find((s) => s.folder === preferred) ?? spaces[0] ?? null;
    this.renderSpace();
    this.update();
  }

  setSpacesError(message: string) {
    this.spaceButton.textContent = message;
    this.spaceButton.disabled = true;
  }

  private renderSpace() {
    if (!this.space) {
      // No spaces yet: the button opens Save to with its New space row.
      this.spaceButton.textContent = this.createSpace ? 'New space…' : 'No spaces';
      this.spaceButton.disabled = !this.createSpace;
      return;
    }
    this.spaceButton.disabled = false;
    this.spaceButton.replaceChildren(svg(folderIcon(this.space.colour)), this.space.name, svg(icon('chevron-down', 16), 'cv-icon cv-chevron'));
    this.spaceButton.setAttribute('aria-label', `Save to ${this.space.name}. Change space`);
  }

  private togglePicker() {
    if (this.picker) return this.closePicker();
    this.picker = new SpacePicker(
      (space) => {
        this.space = space;
        this.renderSpace();
        this.closePicker();
        this.update();
      },
      () => this.closePicker(),
      this.createSpace
        ? (name) =>
            void this.createSpace!(name).then((space) => {
              if (!space) return;
              if (!this.spaces.some((s) => s.folder === space.folder)) this.spaces = [...this.spaces, space];
              this.space = space;
              this.renderSpace();
              this.closePicker();
              this.update();
            })
        : undefined,
    );
    this.picker.el.classList.add('cv-popover');
    this.picker.el.style.position = 'absolute';
    this.picker.setSpaces(this.spaces, this.space?.folder ?? null);
    this.saveTo.append(this.picker.el);
    this.spaceButton.setAttribute('aria-expanded', 'true');
    this.picker.focus();
  }

  private closePicker() {
    this.picker?.el.remove();
    this.picker = null;
    this.spaceButton.setAttribute('aria-expanded', 'false');
    this.spaceButton.focus({ preventScroll: true });
  }


  /**
   * Shows the site icon: our own data URL, which the background fetched without the site's
   * cookies. Never the site's address, which the page would fetch with them.
   */
  showIcon(src: string) {
    if (!/^data:image\//.test(src) || !this.icon.isConnected) return;
    const img = h('img', { class: 'cv-favicon', src, alt: '' });
    this.icon.replaceWith(img);
    this.icon = img;
  }
  private update() {
    const fonts = this.fontsOn.filter(Boolean).length;
    const colours = this.coloursOn.filter(Boolean).length;
    const what = [fonts ? plural(fonts, 'font') : '', colours ? plural(colours, 'colour') : ''].filter(Boolean).join(' and ');
    this.saveButton.textContent = what ? `Save ${what}` : 'Pick something to save';
    this.saveButton.disabled = !what || !this.space;
  }
}
