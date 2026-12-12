// Service worker: routes messages, injects the content script on demand,
// takes screenshots and talks to the Mac app.

import { Recordings, chromeRecordingDeps } from './recording';
import { appLink, domainOf, versionMismatch, type AppTarget } from '@creativevault/core';
import { NEEDS_CONSENT, type AppOpenReply, type ConsentOpenReply, type PopupAction, type PopupState, type ToBackground, type ToContent, type WorkerBuildReply } from '../shared/messages';
import { restrictedReason } from '../shared/restricted';
import { pickerShortcut, shortcutForApp } from '../shared/shortcut';
import { CONSENT_VERSION, getSettings, hasConsent, setSettings } from '../shared/storage';
import { handleCommand, handleMenuClick, installMenu, type ActionDeps } from './actions';
import { NativeHost } from './native';
import { checkSave, senderAllowed } from './senders';
import {
  beginStitch,
  cancelStitch,
  endStitch,
  fetchFavicon,
  fetchImage,
  fetchOriginal,
  fetchThumb,
  forgetDebugger,
  fullCaptureCounts,
  fullShot,
  setRespectOtherClients,
  singleShot,
  stitchPart,
  viewShot,
} from './screenshot';

const host = new NativeHost();

/**
 * Says hello to the app, with the shortcut set in Chrome. The app records the
 * time, so its setup sees the extension at once, without a click on the icon.
 */
async function greetApp() {
  await host.ping(await shortcutForApp());
}

chrome.runtime.onInstalled.addListener(async (details) => {
  if (details.reason === 'install') await setSettings({ firstRunDone: false });
  await installMenu().catch(() => undefined);
  await greetApp();
});

chrome.runtime.onStartup.addListener(() => void greetApp());

/**
 * Opens a CreativeVault link. The app opens it itself when it can (no Chrome
 * prompt, no empty tab). An app without the open message, or one that did not
 * answer, gets the link through Chrome, which hands it to macOS. When the app
 * is not installed nothing would open, so nothing is tried.
 */
async function openLink(target: AppTarget, tabId: number | undefined): Promise<AppOpenReply> {
  const url = appLink(target);
  if (!url) return { ok: false };
  const reply = await host.open(url);
  if (reply.ok) return { ok: true, via: 'app' };
  if (reply.error.code === 'not_installed' || reply.error.code === 'other_copy' || tabId === undefined) return { ok: false };
  try {
    await chrome.tabs.update(tabId, { url });
    return { ok: true, via: 'chrome' };
  } catch {
    return { ok: false };
  }
}

async function contentReady(tabId: number): Promise<boolean> {
  try {
    const reply = await chrome.tabs.sendMessage(tabId, { type: 'cv:ping' } satisfies ToContent);
    return reply?.ok === true;
  } catch {
    return false;
  }
}

/** Injects the content script once per page. Needs activeTab (popup or shortcut). */
export async function ensureContent(tabId: number): Promise<{ ok: true } | { ok: false; error: string }> {
  if (await contentReady(tabId)) return { ok: true };
  try {
    await chrome.scripting.executeScript({ target: { tabId }, files: ['content.js'] });
    return { ok: true };
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
}

async function run(tabId: number, action: PopupAction) {
  // Nothing is injected or read before the person agrees to the consent screen.
  if (!(await hasConsent())) return { ok: false, error: NEEDS_CONSENT };
  const ready = await ensureContent(tabId);
  if (!ready.ok) return ready;
  await chrome.tabs.sendMessage(tabId, { type: 'cv:run', ...action } satisfies ToContent);
  if (action.action === 'howItWorks' || action.action === 'pick') await setSettings({ firstRunDone: true });
  return { ok: true };
}

async function popupState(tabId: number): Promise<PopupState> {
  const tab = await chrome.tabs.get(tabId);
  const url = tab.url ?? tab.pendingUrl ?? '';
  const fileAccess = await chrome.extension.isAllowedFileSchemeAccess();
  const restricted = restrictedReason(url, fileAccess);
  const [ping, settings] = await Promise.all([host.ping(), getSettings()]);
  // ping answers before setup is finished; Save to would then fail. Say so here already.
  const library = ping.ok && !versionMismatch(ping.version) ? await host.listSpaces() : null;
  const setupLeft = library && !library.ok && library.error.code === 'library_missing' ? library : null;
  return {
    tabId,
    url,
    domain: domainOf(url) || url,
    favicon: tab.favIconUrl && /^(https?|data):/.test(tab.favIconUrl) ? tab.favIconUrl : null,
    capturable: !restricted,
    reason: restricted ? `${restricted.title}. ${restricted.detail}` : null,
    // Tell the user to update the older side before they pick anything.
    host: ping.ok ? (versionMismatch(ping.version) ?? setupLeft ?? ping) : ping,
    firstRun: !settings.firstRunDone,
  };
}

/** The consent screen as a page of its own, for when Chrome will not open the popup. */
const CONSENT_PAGE = 'popup/index.html?consent';

/**
 * What the shortcut or the menu asked for before the person agreed: the tab and the kind of
 * action, never text from the page (null: a selection in a frame, to be chosen again). Kept in
 * session storage, so a worker that stops while the screen is open still knows it. The popup
 * that opens next takes it (taken), and only that popup's Agree runs it, on that tab, while it
 * is still in front of the popup's window, within five minutes. Agree and Not now remove it,
 * and so does the next screen once it is taken or old. When the screen opens as a page in a
 * tab instead, it goes at once: that page runs nothing. Session storage ends with Chrome.
 */
const PENDING = 'pendingAction';
const PENDING_FOR_MS = 5 * 60_000;
type Pending = { id: string; tabId: number; action: PopupAction | null; at: number; taken: boolean };

async function readPending(): Promise<Pending | undefined> {
  const stored = await chrome.storage.session.get(PENDING).catch(() => ({}) as Record<string, unknown>);
  return stored[PENDING] as Pending | undefined;
}

const fresh = (pending: Pending) => Date.now() - pending.at < PENDING_FOR_MS;

/**
 * Shows the consent screen. The popup opens only in a focused normal window,
 * and before Chrome 127 not at all for an extension from the Store: then the
 * same screen opens in a new tab.
 */
async function askConsent(tabId: number, action: PopupAction | null) {
  const pending: Pending = { id: crypto.randomUUID(), tabId, action, at: Date.now(), taken: false };
  await chrome.storage.session.set({ [PENDING]: pending }).catch(() => undefined);
  try {
    await chrome.action.openPopup();
  } catch {
    // The page in a tab runs nothing after Agree, so no later popup may take it either.
    await chrome.storage.session.remove(PENDING).catch(() => undefined);
    await chrome.tabs.create({ url: chrome.runtime.getURL(CONSENT_PAGE) }).catch(() => undefined);
  }
}

/**
 * consent:open: the popup showing the consent screen takes what the shortcut or the menu asked
 * for, unless another screen took it first or it is old, and then it goes.
 */
async function takePending(): Promise<ConsentOpenReply> {
  const pending = await readPending();
  if (!pending) return { pending: null, again: false };
  if (pending.taken || !fresh(pending)) {
    await chrome.storage.session.remove(PENDING).catch(() => undefined);
    return { pending: null, again: false };
  }
  await chrome.storage.session.set({ [PENDING]: { ...pending, taken: true } satisfies Pending }).catch(() => undefined);
  return { pending: pending.id, again: pending.action === null };
}

/**
 * After Agree: runs what the shortcut or the menu asked for, once, when the popup that took it
 * agreed (id), within five minutes, on its tab, which must still be the one in front of the
 * popup's window (windowId). Always removes it. The screen's page in a tab sends neither, so
 * nothing runs from there. True when it ran.
 */
async function runPending(windowId: number | undefined, id: string | undefined): Promise<boolean> {
  const pending = await readPending();
  await chrome.storage.session.remove(PENDING).catch(() => undefined);
  if (!pending?.action || !pending.taken || pending.id !== id || windowId === undefined || !fresh(pending)) return false;
  const tab = await chrome.tabs.get(pending.tabId).catch(() => null);
  if (!tab?.active || tab.windowId !== windowId) return false;
  return (await run(pending.tabId, pending.action)).ok;
}

const actionDeps: ActionDeps = {
  run,
  restricted: async (url) => Boolean(restrictedReason(url, await chrome.extension.isAllowedFileSchemeAccess())),
  openPopup: () => chrome.action.openPopup(),
  consented: hasConsent,
  askConsent,
};

/** Tabs waiting for their next page, to say there why the recording went. */
const waitingForPage = new Set<number>();

/**
 * The page that recorded went away (it reloaded or loaded another page): once
 * the tab's next page has loaded, it says why nothing was kept. Only when
 * Chrome still lets the extension in, as it does for the same site; another
 * site stays untouched.
 */
function tellNextPage(tabId: number) {
  if (waitingForPage.has(tabId)) return;
  waitingForPage.add(tabId);
  let timer: ReturnType<typeof setTimeout> | undefined;
  const done = () => {
    chrome.tabs.onUpdated.removeListener(onUpdated);
    chrome.tabs.onRemoved.removeListener(onRemoved);
    clearTimeout(timer);
    waitingForPage.delete(tabId);
  };
  const say = async () => {
    done();
    if (!(await ensureContent(tabId)).ok) return;
    await chrome.tabs.sendMessage(tabId, { type: 'rec:ended', reason: 'left' } satisfies ToContent, { frameId: 0 }).catch(() => undefined);
  };
  const onUpdated = (id: number, change: { status?: string }) => void (id === tabId && change.status === 'complete' && say());
  const onRemoved = (id: number) => void (id === tabId && done());
  chrome.tabs.onUpdated.addListener(onUpdated);
  chrome.tabs.onRemoved.addListener(onRemoved);
  timer = setTimeout(done, 20_000);
  void chrome.tabs.get(tabId).then(
    (tab) => void (tab.status === 'complete' && waitingForPage.has(tabId) && say()),
    () => done(),
  );
}

const recordings = new Recordings(chromeRecordingDeps(tellNextPage));

chrome.commands.onCommand.addListener((command, tab) => void handleCommand(command, tab, actionDeps));
// The bar's Cancel, a closed tab or DevTools taking over: the capture's debugger is gone.
chrome.debugger.onDetach.addListener((source) => forgetDebugger(source.tabId));
// A recording on a tab that closes, reloads or loads another page keeps nothing; one whose page only changed its address goes on.
chrome.tabs.onRemoved.addListener((tabId) => void recordings.tabRemoved(tabId));
chrome.tabs.onUpdated.addListener((tabId, change) => void recordings.tabUpdated(tabId, change));
chrome.contextMenus.onClicked.addListener((info, tab) => void handleMenuClick(info, tab, actionDeps));

// Playwright can neither press a chrome.commands shortcut nor click Chrome's own menu, so the
// test build lets the end to end tests call both. The shipped build never has this.
if (__TEST_HOOKS__) {
  Object.assign(globalThis, {
    __cvTest: {
      handleCommand: (command: string, tab: chrome.tabs.Tab) => handleCommand(command, tab, actionDeps),
      handleMenuClick: (info: chrome.contextMenus.OnClickData, tab: chrome.tabs.Tab) => handleMenuClick(info, tab, actionDeps),
      fullCaptures: () => ({ ...fullCaptureCounts }),
      // Playwright is a debugging client on every page it drives; the tests that check the stitch turn this back on.
      respectOtherClients: (on: boolean) => setRespectOtherClients(on),
    },
  });
}

function handle(message: ToBackground, sender: chrome.runtime.MessageSender): Promise<unknown> | undefined {
  const tab = sender.tab;
  switch (message.type) {
    case 'popup:state':
      return popupState(message.tabId);
    case 'popup:run': {
      const { type: _t, tabId, ...action } = message;
      return run(tabId, action as PopupAction);
    }
    case 'host:ping':
      return host.ping();
    case 'host:spaces':
      return host.listSpaces();
    case 'host:createSpace':
      return host.createSpace(message.name);
    case 'app:open':
      return openLink(message.target, tab?.id);
    case 'popup:open':
      return openLink(message.target, message.tabId);
    case 'host:save': {
      const refused = checkSave(message.save, tab?.url);
      if (refused) return Promise.resolve(refused);
      // A second line: the content script runs only after consent, but a save never goes without it.
      return hasConsent().then((ok) =>
        ok ? host.save(message.save, message.files) : ({ ok: false, error: { code: 'bad_request', message: 'CreativeVault has not been allowed to save yet.' } } as const),
      );
    }
    case 'shot:single':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return singleShot(tab.id, tab.windowId, message.clip, message.viewportWidth, message.dpr, message.radii, message.view, message.whole);
    case 'shot:view':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return viewShot(tab.id, tab.windowId);
    case 'shot:full':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return fullShot(tab.id, tab.windowId, message.clip, message.dpr, message.radii, message.whole);
    case 'rec:start':
      if (!tab?.id) return Promise.resolve({ ok: false, error: 'No tab' });
      return recordings.start(tab.id, sender.documentId, message.crop, message.view, message.dpr, message.mark ?? null);
    case 'rec:crop':
      if (tab?.id) void recordings.move(tab.id, message.crop, message.cover, message.view, message.mark);
      return Promise.resolve({ ok: true });
    case 'rec:hold':
      if (tab?.id) void recordings.hold(tab.id);
      return Promise.resolve({ ok: true });
    case 'rec:stop':
      if (!tab?.id) return Promise.resolve({ ok: false, error: 'No tab' });
      return recordings.stop(tab.id);
    case 'rec:cancel':
      if (tab?.id) void recordings.cancel(tab.id, { documentId: sender.documentId, left: message.reason === 'left' });
      return Promise.resolve({ ok: true });
    case 'rec:lost':
      void recordings.lost(message.error);
      return Promise.resolve({ ok: true });
    case 'shot:begin':
      if (!tab?.id) return Promise.resolve({ ok: false });
      beginStitch(tab.id, message.width, message.height, message.dpr, { radii: message.radii, previewHeight: message.previewHeight, whole: message.whole });
      return Promise.resolve({ ok: true });
    case 'shot:part':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return stitchPart(tab.id, tab.windowId, message.clip, message.destY, message.viewportWidth);
    case 'shot:end':
      if (!tab?.id) return Promise.resolve({ ok: false, error: 'No tab' });
      return endStitch(tab.id);
    case 'shortcut:get':
      return pickerShortcut().then((shortcut) => ({ shortcut }));
    case 'image:fetch':
      return fetchImage(message.url, tab?.url);
    case 'image:original':
      return fetchOriginal(message.url, tab?.url);
    case 'image:thumb':
      return fetchThumb(message.url, tab?.url);
    case 'favicon:fetch':
      return fetchFavicon(message.urls, tab?.url);
    case 'shot:cancel':
      if (tab?.id) cancelStitch(tab.id);
      return Promise.resolve({ ok: true });
    case 'storage:firstRunDone':
      return setSettings({ firstRunDone: true }).then(() => ({ ok: true }));
    case 'storage:lastSpace':
      return setSettings({ lastSpace: message.folder }).then(() => ({ ok: true }));
    case 'worker:build':
      return Promise.resolve({ build: __BUILD_ID__ } satisfies WorkerBuildReply);
    case 'consent:open':
      return takePending();
    case 'consent:agree':
      // ran: what the shortcut or the menu asked for has started, so the popup can close.
      return setSettings({ consent: CONSENT_VERSION }).then(async () => ({ ok: true, ran: await runPending(message.windowId, message.pending).catch(() => false) }));
    case 'consent:decline':
      return chrome.storage.session.remove(PENDING).then(() => ({ ok: true }));
    default:
      return undefined;
  }
}

chrome.runtime.onMessage.addListener((message: ToBackground, sender, sendResponse) => {
  // Popup actions only from the popup page; capture and save only from our
  // content script in a tab's top frame (senders.ts).
  if (!senderAllowed(message?.type, sender, chrome.runtime.id, chrome.runtime.getURL('popup/'), __TEST_HOOKS__)) return false;
  const result = handle(message, sender);
  if (!result) return false;
  result.then(sendResponse, (e: unknown) => sendResponse({ ok: false, error: e instanceof Error ? e.message : String(e) }));
  return true;
});
