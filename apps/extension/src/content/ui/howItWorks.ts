// First run: "Save anything you see on the web" in three steps.

import { appIconSvg, folderIcon, icon, illustrations } from '../../ui/icons';
import { h, svg } from '../../ui/dom';

/** `keys` is the picker shortcut as the user set it, or null when none is set. */
export function howItWorks(keys: string | null, onTry: () => void, onSkip: () => void): HTMLDivElement {
  const titleId = 'cv-how-title';
  const step = (n: number, title: string, text: string, illus: HTMLElement) =>
    h(
      'div',
      { class: 'cv-step' },
      illus,
      h('div', { class: 'cv-step-title' }, h('span', { class: 'cv-step-num', 'aria-hidden': 'true' }, String(n)), h('h3', { style: 'margin:0;font:inherit' }, title)),
      h('p', { class: 'cv-step-text' }, text),
    );

  const point = h(
    'div',
    { class: 'cv-illus', 'aria-hidden': 'true' },
    h('div', { class: 'cv-mini-cards' }, h('div', { class: 'cv-mini-card' }), h('div', { class: 'cv-mini-card', 'data-active': '' }), h('div', { class: 'cv-mini-card' })),
    svg(illustrations.cursorArrow, 'cv-mini-cursor'),
  );
  const click = h(
    'div',
    { class: 'cv-illus', 'aria-hidden': 'true' },
    // A drawing of the step, not a real space: no made up space names.
    h('div', { class: 'cv-mini-space' }, svg(folderIcon('blue')), 'Choose a space'),
    h('div', { class: 'cv-mini-bar' }, h('span', {}, 'Section'), h('span', {}, 'Motion'), h('span', {}, 'Fonts')),
  );
  const stripes = ['--cv-surface-inverse', '--cv-accent-indigo-solid', '--cv-accent-pink-solid', '--cv-accent-yellow-solid', '--cv-surface-raised'];
  const use = h(
    'div',
    { class: 'cv-illus', 'aria-hidden': 'true' },
    h(
      'div',
      { class: 'cv-thumbs' },
      h('div', { class: 'cv-thumb' }, svg(illustrations.previewSection, '')),
      h('div', { class: 'cv-thumb' }, svg(illustrations.previewAnimation, '')),
      h('div', { class: 'cv-thumb' }, h('div', { class: 'cv-stripes' }, ...stripes.map((v) => h('span', { style: `background: var(${v})` })))),
    ),
    h('div', { class: 'cv-copy-chip' }, svg(icon('code', 16)), 'Copy for AI'),
  );

  const skip = h('button', { type: 'button', class: 'cv-btn cv-btn-secondary' }, 'Skip');
  const tryIt = h('button', { type: 'button', class: 'cv-btn cv-btn-primary', 'data-testid': 'cv-try' }, svg(icon('mouse-pointer', 16)), 'Try it on this page');
  skip.addEventListener('click', (e) => e.isTrusted && onSkip());
  tryIt.addEventListener('click', (e) => e.isTrusted && onTry());

  const shortcut = (key: string, text: string) => h('div', { class: 'cv-shortcut' }, h('kbd', { class: 'cv-kbd' }, key), text);

  const dialog = h(
    'div',
    { class: 'cv-dialog', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': titleId, 'data-testid': 'cv-how' },
    svg(appIconSvg(48)),
    h('h2', { id: titleId }, 'Save anything you see on the web'),
    h('p', { class: 'cv-lead' }, 'CreativeVault adds a small helper to Chrome. Three steps, and it is in your library.'),
    h(
      'div',
      { class: 'cv-steps' },
      step(1, 'Point', 'Hover any part of a page. It lights up in blue.', point),
      step(2, 'Click', 'Pick what to keep and the space it goes to.', click),
      step(3, 'Use it', 'Find it in your library with its code, ready for your AI.', use),
    ),
    h('div', { class: 'cv-shortcuts' }, ...(keys ? [shortcut(keys, 'start')] : []), shortcut('↑', 'bigger part'), shortcut('↓', 'smaller part'), shortcut('Esc', 'stop')),
    h('div', { class: 'cv-buttons' }, skip, tryIt),
    h('p', { class: 'cv-fineprint' }, 'Works on most websites. Chrome’s own pages and some protected videos can’t be captured.'),
  );

  const scrim = h('div', { class: 'cv-scrim' }, dialog);
  scrim.addEventListener('keydown', (e) => {
    if (!e.isTrusted) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      onSkip();
    }
    if (e.key === 'Tab') {
      // Keep focus inside the dialog.
      e.preventDefault();
      const order = [skip, tryIt];
      const i = order.indexOf(e.composedPath()[0] as HTMLButtonElement);
      order[(i + (e.shiftKey ? -1 : 1) + order.length) % order.length]!.focus();
    }
  });
  scrim.addEventListener('mousedown', (e) => {
    if (e.target === scrim && e.isTrusted) onSkip();
  });
  queueMicrotask(() => tryIt.focus({ preventScroll: true }));
  return scrim;
}
