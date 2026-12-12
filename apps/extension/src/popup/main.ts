// The mini popup: CreativeVault, How it works and Settings, one Start
// capturing button with the shortcut, and one line for the status and the
// library. Every kind of capture lives in the bar on the page. When saving
// cannot work, the button gives way to one line saying why, with at most one
// action (view.ts decides which). Until the person agrees, it shows the
// consent screen instead, and nothing reads a page. The same page opened as
// popup/index.html?consent, in a tab of its own, is the consent screen alone.

import type { AppTarget } from '@creativevault/core';
import type { AppOpenReply, ConsentOpenReply, ConsentReply, PopupAction, PopupState, ToBackground, WorkerBuildReply } from '../shared/messages';
import { DERIVED_TOKENS } from '../ui/tokens';
import { appIconSvg, icon, phosphor, type PhosphorName } from '../ui/icons';
import { h, svg } from '../ui/dom';
import { pickerShortcut } from '../shared/shortcut';
import { getSettings, consented } from '../shared/storage';
import { consentView, popupView, updatedView, type ConsentView, type NoteAction, type PopupView } from './view';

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
 * The popup's window, before the person agrees. Without populate Chrome gives no tabs with it,
 * so nothing about the page in front is read.
 */
async function currentWindowId(): Promise<number | null> {
  const win = await chrome.windows.getCurrent().catch(() => undefined);
  return win?.id ?? null;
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

function head(state: PopupState | null, view: PopupView | null): HTMLElement {
  return h(
    'header',
    { class: 'head' },
    svg(appIconSvg(20)),
    h('h1', {}, 'CreativeVault'),
    state && view?.help ? h('button', { type: 'button', class: 'icon-button', 'aria-label': 'How it works', 'data-testid': 'how-it-works', onclick: () => run(state.tabId, { action: 'howItWorks' }) }, svg(icon('help', 16))) : '',
    state && view?.app ? h('button', { type: 'button', class: 'icon-button', 'aria-label': 'CreativeVault settings', onclick: () => void openApp(state.tabId, 'settings') }, svg(icon('settings', 16))) : '',
  );
}

/** True when Chrome runs the background of another build than this popup's (updatedView). One from before worker:build gives no reply. */
async function oldBackground(): Promise<boolean> {
  const reply = await send<WorkerBuildReply | undefined>({ type: 'worker:build' }).catch(() => undefined);
  return reply?.build !== __BUILD_ID__;
}

function renderUpdated() {
  const view = updatedView();
  app.replaceChildren(
    head(null, null),
    h(
      'section',
      { class: 'card', 'aria-labelledby': 'updated-title', 'data-testid': 'updated' },
      h('h2', { class: 'consent-title', id: 'updated-title' }, view.title),
      h('div', { class: 'note' }, h('p', { class: 'note-text' }, view.text), h('p', { class: 'note-hint' }, view.hint)),
      h('button', { type: 'button', class: 'button primary agree', 'data-testid': 'finish-update', onclick: () => chrome.runtime.reload() }, view.action),
    ),
  );
  app.querySelector<HTMLElement>('[data-testid="finish-update"]')?.focus();
}

/** The consent screen's icon for each point. */
function pointIcon(name: ConsentView['points'][number]['icon']): HTMLElement {
  return svg(name === 'mouse-pointer' ? icon('mouse-pointer', 16) : phosphor(name, 16));
}

/** True once the person agreed. Read here, before the popup asks anything about the tab or the app. */
async function agreed(): Promise<boolean> {
  return consented(await getSettings().catch(() => ({ consent: null })));
}

/**
 * What the extension reads and keeps, and where it goes, with Agree and Not
 * now. Nothing is focused as it opens, so a stray Return never agrees.
 */
function renderConsent(onAgree: () => Promise<void>, onDecline: () => void) {
  const view = consentView();
  const agree = h('button', { type: 'button', class: 'button primary agree', 'data-testid': 'consent-agree' }, view.agree) as HTMLButtonElement;
  agree.addEventListener('click', () => {
    const hadFocus = document.activeElement === agree;
    agree.disabled = true;
    void onAgree().finally(() => {
      agree.disabled = false;
      // Still on screen means Agree failed: give back the focus Chrome took when it was disabled.
      if (hadFocus && agree.isConnected && document.activeElement === document.body) agree.focus();
    });
  });
  app.replaceChildren(
    head(null, null),
    h(
      'section',
      { class: 'card consent', 'aria-labelledby': 'consent-title', 'data-testid': 'consent' },
      h('h2', { class: 'consent-title', id: 'consent-title' }, view.title),
      h('ul', { class: 'consent-points' }, ...view.points.map((point) => h('li', {}, pointIcon(point.icon), h('span', {}, point.text)))),
      h(
        'a',
        {
          class: 'link',
          href: view.privacy.url,
          target: '_blank',
          rel: 'noopener noreferrer',
          'data-testid': 'privacy-policy',
          onclick: (event: Event) => {
            event.preventDefault();
            void chrome.tabs.create({ url: view.privacy.url });
          },
        },
        view.privacy.label,
        svg(phosphor('arrow-up-right', 14), 'cv-icon link-out'),
      ),
      h('p', { class: 'consent-question', id: 'consent-question' }, view.question),
      h(
        'div',
        { class: 'consent-actions', role: 'group', 'aria-labelledby': 'consent-question' },
        h('button', { type: 'button', class: 'button secondary', 'data-testid': 'consent-decline', onclick: onDecline }, view.decline),
        agree,
      ),
    ),
  );
}

/**
 * Stores the person's Agree; null when the background did not answer. From the popup, with its
 * window and what the shortcut or the menu asked for (consent:open), so that can go on there.
 */
async function agreeToConsent(from: { windowId: number | null; pending: string | null } | null = null): Promise<ConsentReply | null> {
  const message: ToBackground = { type: 'consent:agree' };
  if (from?.windowId != null) message.windowId = from.windowId;
  if (from?.pending) message.pending = from.pending;
  const reply = await send<ConsentReply>(message).catch(() => undefined);
  return reply?.ok === true ? reply : null;
}

/** After Agree, when nothing starts by itself: one line on what to do next, and Close. */
function allSet(text: string, close: () => void) {
  app.replaceChildren(
    head(null, null),
    h(
      'section',
      { class: 'card', 'aria-label': 'CreativeVault is ready', 'data-testid': 'consent-done' },
      h('p', { class: 'site-title' }, 'You’re all set'),
      h('p', { class: 'note-text' }, text),
      h('button', { type: 'button', class: 'button secondary', 'data-testid': 'consent-close', onclick: close }, 'Close'),
    ),
  );
  app.querySelector<HTMLElement>('[data-testid="consent-close"]')?.focus();
}

/** Not now: forgets what the shortcut or the menu asked for, then closes. */
async function declineConsent(close: () => void) {
  await send({ type: 'consent:decline' }).catch(() => undefined);
  close();
}

/** Closes the consent screen's own tab (opened when Chrome would not open the popup). */
async function closeTab() {
  const tab = await chrome.tabs.getCurrent().catch(() => undefined);
  if (tab?.id !== undefined) await chrome.tabs.remove(tab.id).catch(() => undefined);
  else window.close();
}

/** popup/index.html?consent in a tab: the consent screen, then a line on how to start. */
async function consentPage() {
  document.documentElement.dataset.page = 'tab';
  const shortcut = await pickerShortcut().catch(() => null);
  renderConsent(
    async () => {
      // From here nothing runs by itself: the page in front is this tab.
      if (!(await agreeToConsent())) return showProblem('That didn’t work. Try again.');
      allSet(
        shortcut ? `Go back to the page and press ${shortcut}, or click CreativeVault in Chrome’s toolbar.` : 'Go back to the page and click CreativeVault in Chrome’s toolbar.',
        () => void closeTab(),
      );
    },
    () => void declineConsent(() => void closeTab()),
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
    view.app
      ? h(
          'footer',
          { class: 'footer' },
          h(
            'button',
            { type: 'button', class: 'link', 'data-testid': 'open-library', onclick: () => void openApp(state.tabId, 'library') },
            svg(phosphor('folder-simple', 16)),
            'Open library',
            svg(phosphor('arrow-up-right', 14), 'cv-icon link-out'),
          ),
        )
      : '',
  );
  // Focus lands on the one action for the keyboard; its ring shows once a key is pressed.
  (app.querySelector<HTMLElement>('[data-testid="pick"], [data-testid="note-action"]') ?? null)?.focus();
}

// No focus ring on the button that is focused as the popup opens, only once the keyboard is used.
document.documentElement.dataset.quietFocus = '';
addEventListener('keydown', () => delete document.documentElement.dataset.quietFocus, { once: true });

async function main(): Promise<void> {
  app.replaceChildren(h('p', { class: 'loading' }, 'Loading…'));
  // First of all: an old background answers nothing this popup asks, not even Agree.
  if (await oldBackground()) {
    app.removeAttribute('aria-busy');
    return renderUpdated();
  }
  if (new URLSearchParams(location.search).has('consent')) {
    app.removeAttribute('aria-busy');
    return consentPage();
  }
  // Nothing from the tab or the app is read before the person agrees: only the window's id, so
  // what the shortcut or the menu asked for (which this screen takes) goes on there after Agree.
  if (!(await agreed())) {
    const [windowId, open] = await Promise.all([currentWindowId(), send<ConsentOpenReply>({ type: 'consent:open' }).catch(() => null)]);
    app.removeAttribute('aria-busy');
    // Agree goes on as if the popup had just opened: on the first run, with the app ready, picking starts.
    return renderConsent(
      async (): Promise<void> => {
        const reply = await agreeToConsent({ windowId, pending: open?.pending ?? null });
        if (!reply) return showProblem('That didn’t work. Try again.');
        // The shortcut or the menu opened this popup, and what it asked for has started on the page.
        if (reply.ran) return window.close();
        // The menu's selection was in a frame, which only a new click on the menu can read.
        if (open?.again) return allSet('Right click the text you selected and choose Save selection to CreativeVault again.', () => window.close());
        return main();
      },
      () => void declineConsent(() => window.close()),
    );
  }
  const tabId = await targetTabId();
  if (tabId === null) {
    app.replaceChildren(h('p', { class: 'loading' }, 'Open a website to start.'));
    return;
  }
  const [state, shortcut] = await Promise.all([send<PopupState>({ type: 'popup:state', tabId }), pickerShortcut()]);
  app.removeAttribute('aria-busy');
  if (state.capturable && state.firstRun && state.host.ok) {
    // First time, with the app ready: start capturing at once. How it works stays behind the "?".
    const reply = await send<{ ok: boolean }>({ type: 'popup:run', tabId, action: 'pick', mode: 'section' });
    if (reply?.ok) return window.close();
  }
  render(state, shortcut);
}

void main();
