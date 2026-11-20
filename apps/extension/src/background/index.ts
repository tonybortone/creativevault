// Service worker: routes messages, injects the content script on demand,
// takes screenshots and talks to the Mac app.

import { Recordings, chromeRecordingDeps } from './recording';
import { appLink, domainOf, versionMismatch, type AppTarget } from '@creativevault/core';
import type { AppOpenReply, PopupAction, PopupState, ToBackground, ToContent } from '../shared/messages';
import { restrictedReason } from '../shared/restricted';
import { pickerShortcut, shortcutForApp } from '../shared/shortcut';
import { getSettings, setSettings } from '../shared/storage';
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
  forgetDebugger,
  fullCaptureCounts,
  fullShot,
  patchShot,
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

const actionDeps: ActionDeps = {
  run,
  restricted: async (url) => Boolean(restrictedReason(url, await chrome.extension.isAllowedFileSchemeAccess())),
  openPopup: () => chrome.action.openPopup(),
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
      return refused ? Promise.resolve(refused) : host.save(message.save, message.files);
    }
    case 'shot:single':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return singleShot(tab.id, tab.windowId, message.clip, message.viewportWidth, message.dpr, message.radii, message.view, message.whole, message.hold);
    case 'shot:view':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return viewShot(tab.id, tab.windowId, message.hold ? message.viewportWidth ?? 0 : undefined);
    case 'shot:patch':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return patchShot(tab.id, tab.windowId, message.boxes, message.viewportWidth);
    case 'shot:full':
      if (!tab?.id || !tab.windowId) return Promise.resolve({ ok: false, error: 'No tab' });
      return fullShot(tab.id, tab.windowId, message.clip, message.dpr, message.radii, message.whole);
    case 'rec:start':
      if (!tab?.id) return Promise.resolve({ ok: false, error: 'No tab' });
      return recordings.start(tab.id, sender.documentId, message.crop, message.view, message.dpr);
    case 'rec:crop':
      if (tab?.id) void recordings.move(tab.id, message.crop, message.cover, message.view);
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
    case 'favicon:fetch':
      return fetchFavicon(message.urls, tab?.url);
    case 'shot:cancel':
      if (tab?.id) cancelStitch(tab.id);
      return Promise.resolve({ ok: true });
    case 'storage:firstRunDone':
      return setSettings({ firstRunDone: true }).then(() => ({ ok: true }));
    case 'storage:lastSpace':
      return setSettings({ lastSpace: message.folder }).then(() => ({ ok: true }));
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
