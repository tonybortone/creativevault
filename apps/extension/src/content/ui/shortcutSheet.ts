// Every keyboard shortcut, by where it works: the small sheet ? shows over
// the page, and the same list in How it works. Esc, the close button or a
// click beside the sheet closes it.

import { KEY_NAMES, SHORTCUTS, type Shortcut, type ShortcutGroup } from '../keys';
import { icon } from '../../ui/icons';
import { h, svg } from '../../ui/dom';

function keyCap(key: string): HTMLElement {
  const name = KEY_NAMES[key];
  return h('kbd', { class: 'cv-kbd', ...(name ? { 'aria-label': name, title: name } : {}) }, key);
}

function shortcutRow(s: Shortcut): HTMLElement {
  const keys: (HTMLElement | string)[] = [];
  s.keys.forEach((combo, i) => {
    if (i) keys.push(h('span', { class: 'cv-keys-join' }, s.join === 'to' ? 'to' : 'or'));
    combo.forEach((k) => keys.push(keyCap(k)));
  });
  return h('li', { class: 'cv-keys-row' }, h('span', { class: 'cv-keys-caps' }, ...keys), h('span', { class: 'cv-keys-text' }, s.text));
}

/** The shortcuts as a list of groups, each with its title. */
export function shortcutList(groups: ShortcutGroup[] = SHORTCUTS): HTMLElement {
  return h(
    'div',
    { class: 'cv-keys-groups' },
    ...groups.map((g) => h('section', { class: 'cv-keys-group', 'aria-label': g.title }, h('h3', { class: 'cv-keys-title' }, g.title), h('ul', { class: 'cv-keys-list' }, ...g.shortcuts.map(shortcutRow)))),
  );
}

/** The sheet over the page. The focus starts on its close button. */
export function shortcutSheet(onClose: () => void): HTMLDivElement {
  const titleId = 'cv-keys-title';
  const close = h('button', { type: 'button', class: 'cv-close', 'aria-label': 'Close', 'data-testid': 'cv-keys-close' }, svg(icon('x', 16))) as HTMLButtonElement;
  close.addEventListener('click', (e) => e.isTrusted && onClose());
  const sheet = h(
    'div',
    { class: 'cv-keys-sheet', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': titleId, 'data-testid': 'cv-keys' },
    h('div', { class: 'cv-keys-head' }, h('h2', { id: titleId }, 'Keyboard shortcuts'), close),
    shortcutList(),
    h('p', { class: 'cv-fineprint' }, 'Keys never work while you type in a field of the page.'),
  );
  const scrim = h('div', { class: 'cv-scrim cv-keys-scrim' }, sheet) as HTMLDivElement;
  scrim.addEventListener('keydown', (e) => {
    if (!e.isTrusted) return;
    if (e.key === 'Escape' || e.key === '?') {
      e.preventDefault();
      e.stopPropagation();
      onClose();
    } else if (e.key === 'Tab') {
      // The close button is the one stop.
      e.preventDefault();
      close.focus({ preventScroll: true });
    }
  });
  scrim.addEventListener('mousedown', (e) => {
    if (e.target === scrim && e.isTrusted) onClose();
  });
  queueMicrotask(() => close.focus({ preventScroll: true }));
  return scrim;
}
