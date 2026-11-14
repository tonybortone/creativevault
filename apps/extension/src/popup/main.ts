// Toolbar popup: start the picker, one click saves, and the Can't capture
// state for pages Chrome keeps to itself.

import { describeHostError } from '@creativevault/core';
import type { PopupAction, PopupState, ToBackground } from '../shared/messages';
import { DERIVED_TOKENS } from '../ui/tokens';
import { appIconSvg, icon, type IconName } from '../ui/icons';
import { h, plural, svg } from '../ui/dom';
import { pickerShortcut } from '../shared/shortcut';

/** The Mac app registers this scheme to open the library. */
export const LIBRARY_URL = 'creativevault://open';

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

function openLibrary() {
  void chrome.tabs.create({ url: LIBRARY_URL });
  window.close();
}

const ACTIONS: { id: string; title: string; text: string; icon: IconName; tone: string; action: PopupAction }[] = [
  { id: 'section', title: 'Section', text: 'A block of the page, with its code', icon: 'layout', tone: 'blue', action: { action: 'pick', mode: 'section' } },
  { id: 'motion', title: 'Motion', text: 'The timing of an animation', icon: 'play', tone: 'purple', action: { action: 'pick', mode: 'motion' } },
  { id: 'fonts', title: 'Fonts', text: 'Every font this page uses', icon: 'type', tone: 'indigo', action: { action: 'found', focus: 'fonts' } },
  { id: 'colours', title: 'Colours', text: 'The whole colour palette', icon: 'droplet', tone: 'pink', action: { action: 'found', focus: 'colours' } },
  { id: 'images', title: 'Images and icons', text: 'Pictures and SVG icons on the page', icon: 'image', tone: 'green', action: { action: 'pick', mode: 'image' } },
  { id: 'page', title: 'Whole page', text: 'A full page screenshot with its code', icon: 'layers', tone: 'orange', action: { action: 'page' } },
  { id: 'link', title: 'Link', text: 'Just bookmark this page', icon: 'link', tone: 'teal', action: { action: 'link' } },
];

function head(): HTMLElement {
  return h(
    'header',
    { class: 'head' },
    svg(appIconSvg(26)),
    h('h1', {}, 'CreativeVault'),
    h('button', { type: 'button', class: 'icon-button', 'aria-label': 'Open CreativeVault settings', onclick: openLibrary }, svg(icon('settings', 16))),
  );
}

function hostStatus(state: PopupState): { tone: 'ok' | 'warn'; text: string } {
  if (state.host.ok) return { tone: 'ok', text: 'Ready to capture' };
  const code = state.host.error.code;
  if (code === 'not_installed') return { tone: 'warn', text: 'App not found' };
  if (code === 'not_allowed' || code === 'other_copy') return { tone: 'warn', text: 'App not connected' };
  if (code === 'library_missing') return { tone: 'warn', text: 'Setup not finished' };
  if (code.startsWith('update_')) return { tone: 'warn', text: 'Update needed' };
  return { tone: 'warn', text: 'App not answering' };
}

/** The banner when saving cannot work yet: what is wrong, and the one next step that fixes it. */
function hostWarning(code: string): HTMLElement {
  const words = describeHostError({ code, message: '' });
  const extensions =
    code === 'other_copy'
      ? h('button', { type: 'button', class: 'link', onclick: () => chrome.tabs.create({ url: 'chrome://extensions' }) }, 'Open Chrome extensions')
      : null;
  return h(
    'div',
    { class: 'banner', 'data-tone': 'warn', role: 'status', 'data-testid': 'host-warning' },
    svg(icon('info', 20)),
    h('div', { class: 'text' }, h('strong', {}, words.title), h('span', {}, words.detail), extensions ?? ''),
  );
}

function renderCannotCapture(state: PopupState, shortcut: string | null) {
  const [title, ...rest] = (state.reason ?? 'This page can’t be captured.').split('. ');
  app.replaceChildren(
    h(
      'div',
      { class: 'banner', role: 'alert', 'data-testid': 'cannot-capture' },
      svg(icon('x-circle', 20)),
      h('div', { class: 'text' }, h('strong', {}, title!.replace(/\.$/, '')), h('span', {}, rest.join('. '))),
    ),
    h('h2', { class: 'section-title' }, 'What you can do'),
    h(
      'ul',
      { class: 'todo' },
      h(
        'li',
        {},
        svg(icon('crosshair', 16)),
        shortcut ? ['Open any normal website and press ', h('kbd', {}, shortcut)] : 'Open any normal website and click Pick something on this page',
      ),
      h('li', {}, svg(icon('download', 16)), 'Drop a screenshot on the CreativeVault window'),
      h('li', {}, svg(icon('link', 16)), 'Paste a link in the app to keep it as a bookmark'),
    ),
    h('button', { type: 'button', class: 'button secondary', onclick: openLibrary }, 'Open library'),
  );
}

async function run(tabId: number, action: PopupAction) {
  const reply = await send<{ ok: boolean; error?: string }>({ type: 'popup:run', tabId, ...action });
  if (reply?.ok) window.close();
  else renderError(reply?.error ?? 'This page did not answer.');
}

function renderError(detail: string) {
  const existing = app.querySelector('[data-testid="run-error"]');
  existing?.remove();
  app.prepend(
    h(
      'div',
      { class: 'banner', role: 'alert', 'data-testid': 'run-error' },
      svg(icon('x-circle', 20)),
      h('div', { class: 'text' }, h('strong', {}, 'Could not start on this page'), h('span', {}, `Reload the page and try again. (${detail})`)),
    ),
  );
}

function renderReady(state: PopupState, shortcut: string | null) {
  const status = hostStatus(state);
  const favicon = state.favicon
    ? h('img', { class: 'favicon', src: state.favicon, alt: '' })
    : h('span', { class: 'favicon', 'aria-hidden': 'true' });
  favicon.addEventListener('error', () => favicon.replaceWith(h('span', { class: 'favicon', 'aria-hidden': 'true' })));

  const pick = h(
    'button',
    { type: 'button', class: 'button primary', 'data-testid': 'pick', onclick: () => run(state.tabId, { action: 'pick', mode: 'section' }) },
    svg(icon('mouse-pointer', 16)),
    'Pick something on this page',
  );

  // Only what the app reports: nothing when it is licensed or not connected.
  const freeLeft = state.host.ok && typeof state.host.freeSavesLeft === 'number' ? `${plural(state.host.freeSavesLeft, 'free save', 'free saves')} left` : '';

  app.replaceChildren(
    head(),
    h(
      'div',
      { class: 'site' },
      favicon,
      h('span', { class: 'domain' }, state.domain),
      h('span', { class: 'status', 'data-tone': status.tone, 'data-testid': 'status' }, status.text),
    ),
    pick,
    h(
      'p',
      { class: 'hint', style: 'margin:0' },
      'Hover anything, click to save it. Shortcut',
      shortcut ? h('kbd', {}, shortcut) : h('button', { type: 'button', class: 'link', onclick: () => chrome.tabs.create({ url: 'chrome://extensions/shortcuts' }) }, 'Set one'),
    ),
    h('h2', { class: 'section-title' }, 'Or save in one click'),
    h(
      'ul',
      { class: 'actions', 'aria-label': 'Save in one click' },
      ...ACTIONS.map((a) =>
        h(
          'li',
          {},
          h(
            'button',
            { type: 'button', class: 'action', 'data-tone': a.tone, 'data-action': a.id, onclick: () => run(state.tabId, a.action) },
            h('span', { class: 'tile' }, svg(icon(a.icon, 16))),
            h('span', { class: 'text' }, h('strong', {}, a.title), h('span', {}, a.text)),
          ),
        ),
      ),
    ),
    h(
      'footer',
      { class: 'footer' },
      h('span', { class: 'left', 'data-testid': 'free-saves' }, freeLeft),
      h('button', { type: 'button', class: 'link', onclick: () => run(state.tabId, { action: 'howItWorks' }) }, 'How it works'),
      h('button', { type: 'button', class: 'link', onclick: openLibrary }, 'Open library ↗'),
    ),
  );
  if (!state.host.ok) app.insertBefore(hostWarning(state.host.error.code), pick);
  pick.focus();
}

async function main() {
  app.replaceChildren(h('p', { class: 'loading' }, 'Loading…'));
  const tabId = await targetTabId();
  if (tabId === null) {
    app.replaceChildren(h('p', { class: 'loading' }, 'Open a website to start.'));
    return;
  }
  const [state, shortcut] = await Promise.all([send<PopupState>({ type: 'popup:state', tabId }), pickerShortcut()]);
  app.removeAttribute('aria-busy');
  if (!state.capturable) return renderCannotCapture(state, shortcut);
  if (state.firstRun) {
    // First time: show How it works on the page itself.
    const reply = await send<{ ok: boolean }>({ type: 'popup:run', tabId, action: 'howItWorks' });
    if (reply?.ok) return window.close();
  }
  renderReady(state, shortcut);
}

void main();
