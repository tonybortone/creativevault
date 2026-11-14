// "Save to" picker: a search pill and the list of spaces. Type to filter,
// ↑ ↓ to move, Enter to save, Esc to go back. Matched letters turn bold.
// A name no space has yet gets a last row, New space “name”, that makes it.

import type { Space } from '@creativevault/core';
import { folderIcon, icon } from '../../ui/icons';
import { h, matchParts, svg } from '../../ui/dom';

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
    const clear = h(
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
    );
    this.list = h('ul', { class: 'cv-options', role: 'listbox', id: this.id, 'aria-label': 'Spaces' });
    this.footer = h('div', { class: 'cv-list-footer' });
    this.listBox = h('div', { class: 'cv-list' }, this.list, this.footer);
    this.el = h(
      'div',
      { class: 'cv-picker', 'data-testid': 'cv-space-picker' },
      // A real label, not only the placeholder (WCAG 3.3.2).
      h('label', { class: 'cv-visually-hidden', for: inputId }, 'Save to space'),
      h('div', { class: 'cv-search' }, svg(icon('search', 16)), this.input, clear),
      this.listBox,
    );
    this.input.addEventListener('input', () => {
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
    this.render();
  }

  focus() {
    this.input.focus({ preventScroll: true });
  }

  /** Rows: the spaces that match, then New space when the name is new. */
  private get rows(): number {
    return this.filtered.length + (this.newName === null ? 0 : 1);
  }

  private render() {
    const typed = this.input.value.trim();
    const q = typed.toLowerCase();
    this.filtered = q ? this.spaces.filter((s) => s.name.toLowerCase().includes(q)) : this.spaces;
    const exists = this.spaces.some((s) => s.name.toLowerCase() === q);
    // A name no space has, not even in part, can become a space; an empty library asks for a name.
    this.newName = !this.onCreate || exists ? null : typed && !this.filtered.length ? typed.slice(0, 100) : !typed && !this.spaces.length ? '' : null;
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
          },
          svg(folderIcon(space.colour), 'cv-icon'),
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
      const words = current ? `↵  Save to ${current.name}` : this.newName ? `↵  Make “${this.newName}” and save there` : 'Type a name for the new space';
      this.footer.replaceChildren(h('span', {}, words));
      this.list.children[this.active]?.scrollIntoView({ block: 'nearest' });
    }
  }

  /**
   * A key pressed while the page holds focus, for example a site dialog
   * with a focus trap. Typing, arrows, Enter and Escape still reach the
   * picker. True when the key was used.
   */
  takeKey(e: KeyboardEvent): boolean {
    if (!e.isTrusted || e.metaKey || e.ctrlKey || e.altKey) return false;
    if (e.key.length === 1 || e.key === 'Backspace') {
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
