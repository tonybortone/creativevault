// The mini popup: CreativeVault, How it works and Settings, one Start
// capturing button with the shortcut, and one line for the status and the
// library. Every kind of capture lives in the bar on the page. When saving
// cannot work, the button gives way to one line saying why, with at most one
// action (view.ts decides which).

import type { AppTarget } from '@creativevault/core';
import type { AppOpenReply, PopupAction, PopupState, ToBackground } from '../shared/messages';
import { DERIVED_TOKENS } from '../ui/tokens';
import { appIconSvg, icon, phosphor, type PhosphorName } from '../ui/icons';
import { h, svg } from '../ui/dom';
import { pickerShortcut } from '../shared/shortcut';
import { popupView, type NoteAction, type PopupView } from './view';

const app = document.getElementById('app')!;
const derived = document.createElement('style');
derived.textContent = DERIVED_TOKENS(':root', ':root:not([data-theme="light"])', ':root[data-theme="dark"]');
document.head.append(derived);

function send<T>(message: ToBackground): Promise<T> {
  return chrome.runtime.sendMessage(message) as Promise<T>;
}

/** The tab the popup acts on. In the test build, ?tab= lets tests open the popup as a page. */
async function targetTabId(): Promise<number | null> {
  if (__TEST_HOOKS__) {
    const fromQuery = Number(new URLSearchParams(location.search).get('tab'));
    if (Number.isInteger(fromQuery) && fromQuery > 0) return fromQuery;
  }
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  return tab?.id ?? null;
}

/** Opens a CreativeVault link through the app; if it can't, says what to do. */
async function openApp(tabId: number, target: AppTarget) {
  const reply = await send<AppOpenReply>({ type: 'popup:open', tabId, target }).catch(() => undefined);
  if (reply?.ok) return window.close();
  showProblem('CreativeVault didn’t open. Open it from your Applications folder.');
}

async function run(tabId: number, action: PopupAction) {
  const reply = await send<{ ok: boolean; error?: string }>({ type: 'popup:run', tabId, ...action });
  if (reply?.ok) return window.close();
  // The details are for the console; the line says what to do.
  console.warn('CreativeVault:', reply?.error ?? 'The page did not answer.');
  showProblem('Can’t start on this page. Reload it, then try again.');
}

function showProblem(text: string) {
  app.querySelector('[data-testid="run-error"]')?.remove();
  app.querySelector('.card')?.append(h('p', { class: 'problem', role: 'alert', 'data-testid': 'run-error' }, text));
}

/** The status line's icon for its tone (Phosphor, as on the page). */
const STATUS_ICON: Record<PopupView['status']['tone'], PhosphorName> = { ok: 'check-circle', warn: 'warning', info: 'info' };

function head(state: PopupState, view: PopupView): HTMLElement {
  return h(
    'header',
    { class: 'head' },
    svg(appIconSvg(20)),
    h('h1', {}, 'CreativeVault'),
    view.help ? h('button', { type: 'button', class: 'icon-button', 'aria-label': 'How it works', 'data-testid': 'how-it-works', onclick: () => run(state.tabId, { action: 'howItWorks' }) }, svg(icon('help', 16))) : '',
    view.app ? h('button', { type: 'button', class: 'icon-button', 'aria-label': 'CreativeVault settings', onclick: () => void openApp(state.tabId, 'settings') }, svg(icon('settings', 16))) : '',
  );
}

/** The first letter of the site, when it has no icon (or the icon does not load). */
function monogram(title: string): HTMLElement {
  return h('span', { class: 'monogram', 'aria-hidden': 'true' }, (title.replace(/^www\./, '')[0] ?? '·').toUpperCase());
}

/** The tile at the left of the card: the site's icon, the app icon, or an info mark. */
function mark(view: PopupView): HTMLElement {
  const tile = h('span', { class: 'mark', 'data-mark': view.site.mark });
  if (view.site.mark === 'app') tile.append(svg(appIconSvg(32)));
  else if (view.site.mark === 'info') tile.append(svg(icon('info', 16)));
  else if (view.site.favicon) {
    const img = h('img', { src: view.site.favicon, alt: '', width: '16', height: '16', referrerpolicy: 'no-referrer' }) as HTMLImageElement;
    img.addEventListener('error', () => img.replaceWith(monogram(view.site.title)), { once: true });
    tile.append(img);
  } else tile.append(monogram(view.site.title));
  return tile;
}

/** The shortcut as separate key caps, read out as one shortcut. */
function keys(shortcut: string): HTMLElement {
  // formatShortcut puts a space between keys: "⌃ ⇧ C", or "Ctrl Shift C" elsewhere.
  return h('span', { class: 'keys', role: 'img', 'aria-label': `Shortcut ${shortcut}` }, ...shortcut.split(' ').filter(Boolean).map((k) => h('kbd', {}, k)));
}

function noteAction(state: PopupState, action: NoteAction): HTMLElement | string {
  if (!action) return '';
  const onclick =
    action.does === 'open-extensions'
      ? () => void chrome.tabs.create({ url: 'chrome://extensions' })
      : action.does === 'open-extension-details'
        ? () => void chrome.tabs.create({ url: `chrome://extensions/?id=${chrome.runtime.id}` })
        : () => void openApp(state.tabId, 'library');
  return h('button', { type: 'button', class: 'button secondary', 'data-testid': 'note-action', onclick }, action.label);
}

function render(state: PopupState, shortcut: string | null) {
  const view = popupView(state, shortcut);
  const main =
    view.main.kind === 'start'
      ? h(
          'button',
          { type: 'button', class: 'button primary', 'data-testid': 'pick', onclick: () => run(state.tabId, { action: 'pick', mode: 'section' }) },
          h('span', { class: 'label' }, svg(icon('mouse-pointer', 16)), 'Start capturing'),
          view.main.shortcut ? keys(view.main.shortcut) : '',
        )
      : h(
          'div',
          { class: 'note', role: 'status', 'data-testid': view.main.testid },
          h('p', { class: 'note-text' }, view.main.text),
          view.main.hint ? h('p', { class: 'note-hint' }, view.main.hint) : '',
          noteAction(state, view.main.action),
        );

  app.replaceChildren(
    head(state, view),
    h(
      'section',
      { class: 'card', 'aria-label': 'This page' },
      h(
        'div',
        { class: 'site' },
        mark(view),
        h(
          'div',
          { class: 'site-text' },
          h('p', { class: 'site-title', 'data-testid': 'site' }, view.site.title),
          h('p', { class: 'status', 'data-tone': view.status.tone, 'data-testid': 'status' }, svg(phosphor(STATUS_ICON[view.status.tone], 14)), view.status.text),
        ),
      ),
      main,
    ),
    view.app || view.freeSaves
      ? h(
          'footer',
          { class: 'footer' },
          view.app
            ? h(
                'button',
                { type: 'button', class: 'link', 'data-testid': 'open-library', onclick: () => void openApp(state.tabId, 'library') },
                svg(phosphor('folder-simple', 16)),
                'Open library',
                svg(phosphor('arrow-up-right', 14), 'cv-icon link-out'),
              )
            : '',
          view.freeSaves ? h('span', { class: 'free', 'data-testid': 'free-saves' }, view.freeSaves) : '',
        )
      : '',
  );
  // Focus lands on the one action for the keyboard; its ring shows once a key is pressed.
  (app.querySelector<HTMLElement>('[data-testid="pick"], [data-testid="note-action"]') ?? null)?.focus();
}

// No focus ring on the button that is focused as the popup opens, only once the keyboard is used.
document.documentElement.dataset.quietFocus = '';
addEventListener('keydown', () => delete document.documentElement.dataset.quietFocus, { once: true });

async function main() {
  app.replaceChildren(h('p', { class: 'loading' }, 'Loading…'));
  const tabId = await targetTabId();
  if (tabId === null) {
    app.replaceChildren(h('p', { class: 'loading' }, 'Open a website to start.'));
    return;
  }
  const [state, shortcut] = await Promise.all([send<PopupState>({ type: 'popup:state', tabId }), pickerShortcut()]);
  app.removeAttribute('aria-busy');
  if (state.capturable && state.firstRun && state.host.ok && state.host.freeSavesLeft !== 0) {
    // First time, with the app ready: start capturing at once. How it works stays behind the "?".
    const reply = await send<{ ok: boolean }>({ type: 'popup:run', tabId, action: 'pick', mode: 'section' });
    if (reply?.ok) return window.close();
  }
  render(state, shortcut);
}

void main();
