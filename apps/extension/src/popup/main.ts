// Toolbar popup: start the picker, a few more ways to save, and a calm
// state for pages Chrome keeps to itself. Links to the app show only when the
// app can open them; when it can't, the popup says what to do instead.

import { describeHostError, type AppTarget } from '@creativevault/core';
import type { AppOpenReply, PopupAction, PopupState, ToBackground } from '../shared/messages';
import { DERIVED_TOKENS } from '../ui/tokens';
import { appIconSvg, icon, type IconName } from '../ui/icons';
import { h, plural, svg } from '../ui/dom';
import { pickerShortcut } from '../shared/shortcut';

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

/**
 * True when CreativeVault is on this Mac, so a link to it opens: it answered,
 * or it is there but did not answer this time. Not when it is missing, or when
 * this copy of the extension is not the one it lets in.
 */
function appThere(state: PopupState): boolean {
  return state.host.ok || !['not_installed', 'other_copy'].includes(state.host.error.code);
}

/** Opens a CreativeVault link through the app; if it can't, says what to do. */
async function openApp(tabId: number, target: AppTarget) {
  const reply = await send<AppOpenReply>({ type: 'popup:open', tabId, target }).catch(() => undefined);
  if (reply?.ok) return window.close();
  showProblem('CreativeVault didn’t open', 'Open it from your Applications folder.');
}

// The main button picks a section; these are the other ways, each one action.
const ACTIONS: { id: string; title: string; text: string; icon: IconName; tone: string; action: PopupAction }[] = [
  { id: 'motion', title: 'Motion', text: 'The timing of an animation', icon: 'play', tone: 'purple', action: { action: 'pick', mode: 'motion' } },
  { id: 'images', title: 'Image or icon', text: 'Pick one picture or icon', icon: 'image', tone: 'green', action: { action: 'pick', mode: 'image' } },
  { id: 'found', title: 'Fonts and colours', text: 'Every font and colour on this page', icon: 'droplet', tone: 'pink', action: { action: 'found', focus: 'fonts' } },
  { id: 'page', title: 'Whole page', text: 'A full page screenshot with its code', icon: 'layers', tone: 'orange', action: { action: 'page' } },
  { id: 'link', title: 'Link', text: 'Just bookmark this page', icon: 'link', tone: 'teal', action: { action: 'link' } },
];

function head(state: PopupState): HTMLElement {
  return h(
    'header',
    { class: 'head' },
    svg(appIconSvg(26)),
    h('h1', {}, 'CreativeVault'),
    appThere(state)
      ? h('button', { type: 'button', class: 'icon-button', 'aria-label': 'Open CreativeVault settings', onclick: () => void openApp(state.tabId, 'settings') }, svg(icon('settings', 16)))
      : '',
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

/**
 * The banner when saving cannot work yet: what is wrong, and the one next
 * step that fixes it, with a button for it when one can do it.
 */
function hostWarning(state: PopupState & { host: { ok: false } }): HTMLElement {
  const code = state.host.error.code;
  const words = describeHostError({ code, message: '' });
  const action =
    code === 'other_copy'
      ? h('button', { type: 'button', class: 'link', onclick: () => chrome.tabs.create({ url: 'chrome://extensions' }) }, 'Open Chrome extensions')
      : appThere(state) && !code.startsWith('update_extension')
        ? h('button', { type: 'button', class: 'link', onclick: () => void openApp(state.tabId, 'library') }, 'Open CreativeVault')
        : null;
  return h(
    'div',
    { class: 'banner', 'data-tone': 'warn', role: 'status', 'data-testid': 'host-warning' },
    svg(icon('info', 20)),
    h('div', { class: 'text' }, h('strong', {}, words.title), h('span', {}, words.detail), action ?? ''),
  );
}

/** Before anyone picks: the free saves are used, so picking would end in an error. */
function freeSavesUsed(): HTMLElement {
  const words = describeHostError({ code: 'trial_ended', message: '' });
  return h(
    'div',
    { class: 'banner', 'data-tone': 'warn', role: 'status', 'data-testid': 'host-warning' },
    svg(icon('info', 20)),
    h('div', { class: 'text' }, h('strong', {}, words.title), h('span', {}, words.detail)),
  );
}

/**
 * Pages Chrome keeps to itself. Nothing went wrong, so the state is calm: an
 * info banner, never red. Right after installing, the page in front is
 * usually chrome://extensions: there it says CreativeVault is ready.
 */
function renderCannotCapture(state: PopupState, shortcut: string | null) {
  const ready = state.firstRun || /^chrome:\/\/extensions/.test(state.url);
  const [title, ...rest] = (state.reason ?? 'This page can’t be captured.').split('. ');
  const where = shortcut ? `Open any website and press ${shortcut}, or click this icon there.` : 'Open any website and click this icon there.';
  const banner = h(
    'div',
    { class: 'banner', 'data-tone': 'info', role: 'status', 'data-testid': 'cannot-capture' },
    svg(icon('info', 20)),
    ready
      ? h('div', { class: 'text' }, h('strong', {}, 'CreativeVault is ready'), h('span', {}, where))
      : h('div', { class: 'text' }, h('strong', {}, title!.replace(/\.$/, '')), h('span', {}, rest.join('. '))),
  );
  const open = appThere(state) ? h('button', { type: 'button', class: 'button secondary', onclick: () => void openApp(state.tabId, 'library') }, 'Open library') : '';
  if (ready) {
    app.replaceChildren(head(state), banner, h('p', { class: 'hint tip' }, 'Pin it: click the puzzle piece, then the pin next to CreativeVault.'), open);
    return;
  }
  app.replaceChildren(
    head(state),
    banner,
    h('h2', { class: 'section-title' }, 'What you can do'),
    h(
      'ul',
      { class: 'todo' },
      h('li', {}, svg(icon('crosshair', 16)), shortcut ? ['Open any normal website and press ', h('kbd', {}, shortcut)] : 'Open any normal website and click Pick something on this page'),
      h('li', {}, svg(icon('download', 16)), 'Drop a screenshot on the CreativeVault window'),
      h('li', {}, svg(icon('link', 16)), 'To keep this page, copy its link and use File › Add a Post in the app'),
    ),
    open,
  );
}

async function run(tabId: number, action: PopupAction) {
  const reply = await send<{ ok: boolean; error?: string }>({ type: 'popup:run', tabId, ...action });
  if (reply?.ok) return window.close();
  // The details are for the console; the banner says what to do.
  console.warn('CreativeVault:', reply?.error ?? 'The page did not answer.');
  showProblem('Can’t start on this page', 'Reload the page, then try again.');
}

function showProblem(title: string, detail: string) {
  app.querySelector('[data-testid="run-error"]')?.remove();
  app.prepend(
    h(
      'div',
      { class: 'banner', role: 'alert', 'data-testid': 'run-error' },
      svg(icon('x-circle', 20)),
      h('div', { class: 'text' }, h('strong', {}, title), h('span', {}, detail)),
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
    head(state),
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
    h('h2', { class: 'section-title' }, 'More ways to save'),
    h(
      'ul',
      { class: 'actions', 'aria-label': 'More ways to save' },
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
      appThere(state) ? h('button', { type: 'button', class: 'link', onclick: () => void openApp(state.tabId, 'library') }, 'Open library ↗') : '',
    ),
  );
  if (!state.host.ok) app.insertBefore(hostWarning(state as PopupState & { host: { ok: false } }), pick);
  else if (state.host.freeSavesLeft === 0) app.insertBefore(freeSavesUsed(), pick);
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
  if (state.firstRun && state.host.ok) {
    // First time, with the app ready: start picking at once. The page says
    // "Hover anything, click to save it"; How it works stays behind its link.
    const reply = await send<{ ok: boolean }>({ type: 'popup:run', tabId, action: 'pick', mode: 'section' });
    if (reply?.ok) return window.close();
  }
  renderReady(state, shortcut);
}

void main();
