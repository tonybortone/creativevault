// "Save to" picker: one panel with the search at the top, the list of spaces
// under it and the keys at the bottom. Type to filter, ↑ ↓ to move, Enter to
// save, Esc to go back. Matched letters turn bold.
// A name no space has yet gets a last row, New space “name”, that makes it.
// While the search is empty, 1 to 9 save to the space in that row and N
// starts a new space, whose name the search then takes; once it has text,
// every key types. A key that starts a word of a space's name always types,
// so a search for "2025 Moodboard" or "Nav bars" finds it rather than saving
// somewhere else at the first key. Keys typed in a field of the page (one
// that took the focus back) only type into the search.

import { SPACE_COLOURS, type Space } from '@creativevault/core';

/** What Save to shows above the search for a selection or a code block (save-kinds 3.5). */
export interface PickerHeader {
  kind: 'prompt' | 'code';
  /** PROMPT · MIDJOURNEY, CODE · TYPESCRIPT · 24 LINES */
  label: string;
  /** What a screen reader says for the header: Saving a prompt for Midjourney. */
  spoken: string;
  /** Two lines of a prompt, three of code. */
  excerpt: string;
  /** Selections can switch between Prompt and Code; a picked code block cannot. */
  canSwitch: boolean;
  /** thumbs: data:image URLs; null while one is still on its way (an empty tile). */
  results?: { thumbs: (string | null)[]; checked: boolean };
  onKind?: (kind: 'prompt' | 'code') => void;
  onResults?: (checked: boolean) => void;
  onPickInstead?: () => void;
}
import { icon } from '../../ui/icons';
import { h, matchParts, svg } from '../../ui/dom';
import { inField } from '../keys';

/** Does a word of one of these names start with this key? Then it is typing, never a shortcut. */
export function startsAWord(names: string[], key: string): boolean {
  const k = key.toLowerCase();
  return names.some((name) => name.toLowerCase().split(/[^\p{L}\p{N}]+/u).some((word) => word.startsWith(k)));
}

/** The numbers that pick, as the line under the list says them: 1 to 3, 1, 3 or 2. */
export function numbersSaid(keys: number[]): string {
  return numberParts(keys).join('');
}

/**
 * One result's thumbnail: a data:image URL as a picture, anything else as an empty tile. The page
 * never loads a picture's own address for it (that request would carry the site's cookies).
 */
export function thumbTile(src: string | null): HTMLElement {
  return src && /^data:image\//i.test(src) ? h('img', { src, alt: '' }) : h('span', { class: 'cv-thumb-empty' });
}

/** numbersSaid in parts: the numbers, and the words between them. */
function numberParts(keys: number[]): string[] {
  if (keys.length > 1 && keys.at(-1)! - keys[0]! === keys.length - 1) return [String(keys[0]), ' to ', String(keys.at(-1))];
  return keys.flatMap((n, i) => (i ? [', ', String(n)] : [String(n)]));
}

/** A key cap in the panel. Its letter is in the text, so the line still reads as words. */
const cap = (key: string) => h('kbd', { class: 'cv-picker-key' }, key);

let uid = 0;

export class SpacePicker {
  readonly el: HTMLDivElement;
  private readonly input: HTMLInputElement;
  private readonly list: HTMLUListElement;
  private readonly footer: HTMLDivElement;
  private readonly listBox: HTMLDivElement;
  private spaces: Space[] = [];
  private filtered: Space[] = [];
  /** The New space row: the name to make, '' to ask for one, null when there is none. */
  private newName: string | null = null;
  private active = 0;
  private readonly id = `cv-spaces-${++uid}`;
  private readonly searchRow: HTMLDivElement;
  private readonly clear: HTMLButtonElement;
  private head: HTMLDivElement | null = null;
  private header: PickerHeader | null = null;
  private staggered = false;
  /** N was pressed: the search names a new space. */
  private naming = false;
  /** The panel's top is held where it was, so the search stays put while the rows under it filter. */
  private pinned = false;

  constructor(
    private readonly onPick: (space: Space) => void,
    private readonly onCancel: () => void,
    /** Makes a space with this name and saves there. Without it there is no New space row. */
    private readonly onCreate?: (name: string) => void,
  ) {
    const inputId = `${this.id}-input`;
    this.input = h('input', {
      id: inputId,
      type: 'text',
      role: 'combobox',
      'aria-expanded': 'true',
      'aria-controls': this.id,
      'aria-autocomplete': 'list',
      placeholder: 'Save to…',
      autocomplete: 'off',
      spellcheck: 'false',
    });
    const clear = (this.clear = h(
      'button',
      {
        type: 'button',
        class: 'cv-clear',
        'aria-label': 'Clear search',
        onclick: (e: Event) => {
          if (!e.isTrusted) return;
          this.input.value = '';
          this.render();
          this.input.focus();
        },
      },
      svg(icon('x', 12)),
    ));
    this.list = h('ul', { class: 'cv-options', role: 'listbox', id: this.id, 'aria-label': 'Spaces' });
    this.footer = h('div', { class: 'cv-list-footer' });
    this.listBox = h('div', { class: 'cv-list' }, this.list, this.footer);
    this.el = h(
      'div',
      { class: 'cv-picker', 'data-testid': 'cv-space-picker' },
      // A real label, not only the placeholder (WCAG 3.3.2).
      h('label', { class: 'cv-visually-hidden', for: inputId }, 'Save to space'),
      (this.searchRow = h(
        'div',
        { class: 'cv-search' },
        svg(icon('search', 16)),
        this.input,
        clear,
        // Esc goes back: a hint only, the key does it.
        h('kbd', { class: 'cv-picker-key cv-esc', 'aria-hidden': 'true' }, 'esc'),
      )),
      this.listBox,
    );
    // The header sits above the search in the page's order, so Tab follows the order of 3.5 here.
    this.el.addEventListener('keydown', (e) => this.onHeaderKey(e), true);
    this.input.addEventListener('input', () => {
      this.pin();
      this.active = 0;
      this.render();
    });
    this.input.addEventListener('keydown', (e) => this.onKey(e));
  }

  setSpaces(spaces: Space[], preferred: string | null) {
    this.spaces = [...spaces];
    if (preferred) {
      const i = this.spaces.findIndex((s) => s.folder === preferred);
      if (i > 0) this.spaces.unshift(...this.spaces.splice(i, 1));
    }
    this.active = 0;
    // The first rows arrive in a light stagger, once, as the picker opens; typing later redraws them at once.
    if (!this.staggered) {
      this.staggered = true;
      this.el.setAttribute('data-stagger', '');
      window.setTimeout(() => this.el.removeAttribute('data-stagger'), 400);
    }
    this.render();
  }

  focus() {
    this.input.focus({ preventScroll: true });
  }

  /** Draws the results' thumbnails again from the header's list, after one arrived from the background. */
  refreshThumbs() {
    const tiles = this.head?.querySelector('.cv-results-thumbs');
    const thumbs = this.header?.results?.thumbs;
    if (tiles && thumbs) tiles.replaceChildren(...thumbs.map(thumbTile));
  }

  /** Shows what is being saved above the search, or nothing. */
  setHeader(header: PickerHeader | null) {
    this.header = header;
    // A header of another height: the panel goes back to its place, whole, and the next key pins it again.
    this.unpin();
    this.head?.remove();
    this.head = null;
    if (!header) return;
    const chip = h('span', { class: 'cv-kind-chip', 'data-kind': header.kind }, svg(icon(header.kind === 'code' ? 'code' : 'type', 12)), header.label);
    const excerpt = h('p', { class: 'cv-excerpt', 'data-kind': header.kind }, header.excerpt);
    const rows: HTMLElement[] = [chip, excerpt];
    if (header.canSwitch) {
      const segment = (kind: 'prompt' | 'code', label: string) => {
        const on = header.kind === kind;
        const b = h('button', { type: 'button', class: 'cv-segment', role: 'radio', 'aria-checked': String(on), tabindex: on ? '0' : '-1', 'data-kind': kind }, label);
        b.addEventListener('click', (e) => e.isTrusted && kind !== header.kind && header.onKind?.(kind));
        return b;
      };
      rows.push(h('div', { class: 'cv-save-as' }, h('span', { id: `${this.id}-save-as` }, 'Save as'), h('div', { class: 'cv-segments', role: 'radiogroup', 'aria-labelledby': `${this.id}-save-as` }, segment('prompt', 'Prompt'), segment('code', 'Code'))));
    }
    if (header.results && header.kind === 'prompt') {
      const n = header.results.thumbs.length;
      const box = h('input', { type: 'checkbox', 'data-testid': 'cv-results' }) as HTMLInputElement;
      box.checked = header.results.checked;
      box.addEventListener('change', () => header.onResults?.(box.checked));
      rows.push(
        h(
          'label',
          { class: 'cv-results' },
          box,
          h('span', {}, n === 1 ? 'Add the picture from the page as a result' : `Add ${n} pictures from the page as results`),
          h('span', { class: 'cv-results-thumbs', 'aria-hidden': 'true' }, ...header.results.thumbs.map(thumbTile)),
        ),
      );
    }
    if (header.onPickInstead) {
      const pick = h('button', { type: 'button', class: 'cv-link', 'data-testid': 'cv-pick-instead' }, 'Pick something else');
      pick.addEventListener('click', (e) => e.isTrusted && header.onPickInstead?.());
      rows.push(pick);
    }
    this.head = h('div', { class: 'cv-picker-head', role: 'group', 'aria-label': header.spoken, 'data-testid': 'cv-picker-head' }, ...rows);
    this.el.insertBefore(this.head, this.searchRow);
  }

  /** The order Tab follows with a header: search, Clear search (when it shows), Save as, results, Pick something else. */
  private tabStops(): HTMLElement[] {
    const head = this.head;
    const stops: (HTMLElement | null | undefined)[] = [
      this.input,
      this.input.value ? this.clear : null,
      head?.querySelector<HTMLElement>('.cv-segment[aria-checked="true"]'),
      head?.querySelector<HTMLElement>('.cv-results input'),
      head?.querySelector<HTMLElement>('[data-testid="cv-pick-instead"]'),
    ];
    return stops.filter((s): s is HTMLElement => Boolean(s));
  }

  private onHeaderKey(e: KeyboardEvent) {
    if (!e.isTrusted || !this.head) return;
    const target = (e.composedPath?.()[0] ?? e.target) as HTMLElement;
    if (e.key === 'Tab') {
      const stops = this.tabStops();
      const at = stops.indexOf(target);
      if (at < 0) return;
      e.preventDefault();
      e.stopPropagation();
      stops[(at + (e.shiftKey ? -1 : 1) + stops.length) % stops.length]!.focus({ preventScroll: true });
      return;
    }
    if (!this.head.contains(target) && target !== this.clear) return;
    if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && target.classList.contains('cv-segment')) {
      e.preventDefault();
      e.stopPropagation();
      const kind = this.header?.kind === 'prompt' ? 'code' : 'prompt';
      this.header?.onKind?.(kind);
      this.head?.querySelector<HTMLElement>('.cv-segment[aria-checked="true"]')?.focus({ preventScroll: true });
      return;
    }
    if (target.dataset.testid === 'cv-pick-instead') {
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault();
        e.stopPropagation();
        this.header?.onPickInstead?.();
      }
      return;
    }
    // From Clear search, Save as and the results box, Return saves to the space that is lit.
    if (e.key === 'Enter') {
      e.preventDefault();
      e.stopPropagation();
      const space = this.filtered[this.active];
      if (space) this.onPick(space);
    } else if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      this.onCancel();
    }
  }

  /**
   * The panel opens from its bottom edge, where the bar was. The first key
   * that filters holds its top edge where it is instead, so the search at the
   * top stays put and the panel shrinks from the bottom as rows go. The top
   * is held as a distance from the bottom, so a window made shorter moves it
   * as it moves the bar. While held, the panel never reaches lower than the
   * edge it opened from: rows that come back (a search emptied after it was
   * held short) scroll in the list instead of running off the window.
   */
  private pin() {
    const parent = this.el.offsetParent as HTMLElement | null;
    if (this.pinned || !this.el.isConnected || !parent) return;
    this.pinned = true;
    const room = parent.clientHeight - this.el.offsetTop;
    const gap = parseFloat(getComputedStyle(this.el).bottom) || 0;
    this.el.style.top = `calc(100% - ${room}px)`;
    this.el.style.bottom = 'auto';
    this.el.style.maxHeight = `${Math.max(0, room - gap)}px`;
  }

  private unpin() {
    if (!this.pinned) return;
    this.pinned = false;
    this.el.style.removeProperty('top');
    this.el.style.removeProperty('bottom');
    this.el.style.removeProperty('max-height');
  }

  /** Rows: the spaces that match, then New space when the name is new. */
  private get rows(): number {
    return this.filtered.length + (this.newName === null ? 0 : 1);
  }

  private render() {
    // The search emptied: every row is back, so the panel goes back to its place, whole, rather than
    // stay held at a height it took while filtered. Naming a space keeps it held.
    if (!this.input.value && !this.naming) this.unpin();
    const typed = this.input.value.trim();
    const q = typed.toLowerCase();
    const exists = this.spaces.some((s) => s.name.toLowerCase() === q);
    if (this.naming) {
      // Naming a new space: only its row, or the space that already has that name.
      this.filtered = exists ? this.spaces.filter((s) => s.name.toLowerCase() === q) : [];
      this.newName = exists ? null : typed.slice(0, 100);
    } else {
      this.filtered = q ? this.spaces.filter((s) => s.name.toLowerCase().includes(q)) : this.spaces;
      // A name no space has, not even in part, can become a space; an empty library asks for a name.
      this.newName = !this.onCreate || exists ? null : typed && !this.filtered.length ? typed.slice(0, 100) : !typed && !this.spaces.length ? '' : null;
    }
    this.active = Math.min(this.active, Math.max(0, this.rows - 1));
    if (!this.rows) {
      this.list.replaceChildren(
        h('li', { class: 'cv-list-empty', role: 'presentation' }, this.spaces.length ? 'No space with that name.' : 'No spaces yet. In the app, click + next to Spaces.'),
      );
      this.input.removeAttribute('aria-activedescendant');
      this.footer.textContent = '';
      return;
    }
    const rows = this.filtered.map((space, i) => {
        const name = h('span', { class: 'cv-name' }, ...matchParts(space.name, q).map((p) => (p.match ? h('mark', {}, p.text) : p.text)));
        const li = h(
          'li',
          {
            id: `${this.id}-${i}`,
            class: 'cv-option',
            role: 'option',
            'aria-selected': String(i === this.active),
            'data-folder': space.folder,
            // While the search is empty, the number keys pick the first nine.
            'aria-keyshortcuts': this.digits().includes(i + 1) ? String(i + 1) : null,
          },
          h('span', { class: 'cv-space-dot', 'data-colour': (SPACE_COLOURS as readonly string[]).includes(space.colour) ? space.colour : 'neutral', 'aria-hidden': 'true' }),
          name,
          h('span', { class: 'cv-count', 'aria-label': `${space.count} saves` }, String(space.count)),
        );
        li.addEventListener('mousemove', () => {
          if (this.active !== i) {
            this.active = i;
            this.updateActive();
          }
        });
        li.addEventListener('click', (e) => {
          if (!e.isTrusted) return;
          this.onPick(space);
        });
        return li;
      });
    if (this.newName !== null) rows.push(this.newRow(rows.length));
    this.list.replaceChildren(...rows);
    this.updateActive();
  }

  /** New space “name”, or New space… with no name yet, which asks for one. */
  private newRow(i: number): HTMLLIElement {
    const name = this.newName ?? '';
    const li = h(
      'li',
      { id: `${this.id}-${i}`, class: 'cv-option cv-option-new', role: 'option', 'aria-selected': String(i === this.active), 'data-new': '' },
      svg(icon('plus', 16), 'cv-icon'),
      h('span', { class: 'cv-name' }, name ? `New space “${name}”` : 'New space…'),
    );
    li.addEventListener('mousemove', () => {
      if (this.active !== i) {
        this.active = i;
        this.updateActive();
      }
    });
    li.addEventListener('click', (e) => {
      if (!e.isTrusted) return;
      this.chooseNew();
    });
    return li;
  }

  private chooseNew() {
    if (this.newName) this.onCreate?.(this.newName);
    else this.focus();
  }

  private updateActive() {
    this.list.querySelectorAll('[role=option]').forEach((li, i) => li.setAttribute('aria-selected', String(i === this.active)));
    const current = this.filtered[this.active];
    const onNew = !current && this.newName !== null;
    if (current || onNew) {
      this.input.setAttribute('aria-activedescendant', `${this.id}-${this.active}`);
      const words = current ? `Save to ${current.name}` : this.newName ? `Make “${this.newName}” and save there` : 'Type a name for the new space';
      const digits = this.digits();
      const keys: (string | HTMLElement)[] = [];
      if (digits.length) keys.push(...numberParts(digits).map((p) => (/^\d$/.test(p) ? cap(p) : p)), ' picks');
      if (this.newKey()) keys.push(...(keys.length ? [' · '] : []), cap('N'), ' new space');
      this.footer.replaceChildren(
        h('span', { class: 'cv-list-save' }, ...(current || this.newName ? [cap('↵'), ' '] : []), words),
        ...(keys.length ? [h('span', { class: 'cv-list-keys' }, ...keys)] : []),
      );
      this.list.children[this.active]?.scrollIntoView({ block: 'nearest' });
    }
  }

  /** Do the number keys pick a row now? Only with the search empty, in the list of every space. */
  private numbered(): boolean {
    return !this.naming && !this.input.value && this.filtered.length > 0;
  }

  /** A key that starts a word of a space's name types. */
  private free(key: string): boolean {
    return !startsAWord(this.spaces.map((s) => s.name), key);
  }

  /** The numbers that pick a row now: 1 to 9, as many as there are rows, but those that start a name. */
  private digits(): number[] {
    if (!this.numbered()) return [];
    return Array.from({ length: Math.min(9, this.filtered.length) }, (_, i) => i + 1).filter((n) => this.free(String(n)));
  }

  /** Does N start a new space now? */
  private newKey(): boolean {
    return this.numbered() && Boolean(this.onCreate) && this.free('n');
  }

  /**
   * 1 to 9 and N with the search empty, and the way back from naming a new
   * space. True when the key was used.
   */
  private shortcut(e: KeyboardEvent, typing = false): boolean {
    if (e.metaKey || e.ctrlKey || e.altKey) return false;
    if (this.naming) {
      if (e.key === 'Escape' || (e.key === 'Backspace' && !this.input.value)) {
        this.leaveNaming();
        return true;
      }
      return false;
    }
    // Typed in a field of the page: a number or N is text there.
    if (typing) return false;
    const n = /^[1-9]$/.test(e.key) ? Number(e.key) : 0;
    if (n) {
      const space = this.filtered[n - 1];
      if (!space || !this.digits().includes(n)) return false;
      this.onPick(space);
      return true;
    }
    if (e.key.toLowerCase() === 'n' && this.newKey()) {
      this.pin();
      this.naming = true;
      this.input.placeholder = 'Name the new space';
      this.active = 0;
      this.render();
      return true;
    }
    return false;
  }

  private leaveNaming() {
    this.naming = false;
    this.input.value = '';
    this.input.placeholder = 'Save to…';
    this.active = 0;
    this.render();
  }

  /**
   * A key pressed while the page holds focus, for example a site dialog
   * with a focus trap. Typing, arrows, Enter and Escape still reach the
   * picker, and its number keys and N, but those only from a part of the
   * page that is not a field: typed in the page's field, they type into
   * the search. True when the key was used.
   */
  takeKey(e: KeyboardEvent): boolean {
    if (!e.isTrusted || e.metaKey || e.ctrlKey || e.altKey) return false;
    if (this.shortcut(e, inField(e))) {
      this.focus();
      return true;
    }
    if (e.key.length === 1 || e.key === 'Backspace') {
      this.pin();
      this.input.value = e.key === 'Backspace' ? this.input.value.slice(0, -1) : this.input.value + e.key;
      this.active = 0;
      this.render();
    } else if (['ArrowDown', 'ArrowUp', 'Enter', 'Escape'].includes(e.key)) {
      this.onKey(e, true);
    } else return false;
    this.focus();
    return true;
  }

  private onKey(e: KeyboardEvent, forwarded = false) {
    if (!e.isTrusted) return;
    if (!forwarded) e.stopPropagation();
    if (!forwarded && this.shortcut(e)) {
      e.preventDefault();
      return;
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      if (!this.rows) return;
      this.active = (this.active + (e.key === 'ArrowDown' ? 1 : -1) + this.rows) % this.rows;
      this.updateActive();
    } else if (e.key === 'Enter') {
      e.preventDefault();
      const space = this.filtered[this.active];
      if (space) this.onPick(space);
      else if (this.newName !== null) this.chooseNew();
    } else if (e.key === 'Escape') {
      e.preventDefault();
      this.onCancel();
    }
  }

  /**
   * Opens where the capture bar is, bottom centre: always the same spot, and
   * never over the part that was just picked.
   */
  placeAtBar() {
    this.el.setAttribute('data-place', 'bar');
  }
}
