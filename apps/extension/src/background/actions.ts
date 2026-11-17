// What the picker shortcut and the right click menu do. The content script
// decides between saving the selection and picking, because only the page can
// read its own selection; these only route. Kept apart from index.ts, which
// registers Chrome's listeners as it loads, so tests can drive them.

import type { PopupAction } from '../shared/messages';
import { PICKER_COMMAND } from '../shared/shortcut';

export const MENU_ID = 'cv-save-selection';
export const MENU_TITLE = 'Save selection to CreativeVault';

export interface ActionDeps {
  /** Injects the content script and runs the action in the tab. */
  run(tabId: number, action: PopupAction): Promise<unknown>;
  /** True on a page Chrome keeps to itself (chrome://, the Web Store, a file without access). */
  restricted(url: string | undefined): Promise<boolean>;
  /** Shows the popup, which says why nothing can be saved here. */
  openPopup(): Promise<void>;
}

/** The right click menu on selected text. Menus outlive Chrome restarts, so install is enough. */
export async function installMenu(menus: Pick<typeof chrome.contextMenus, 'removeAll' | 'create'> = chrome.contextMenus): Promise<void> {
  await menus.removeAll();
  menus.create({ id: MENU_ID, title: MENU_TITLE, contexts: ['selection'] });
}

async function refuse(deps: ActionDeps) {
  // Say why in the popup instead of failing silently. openPopup needs a focused normal window.
  await deps.openPopup().catch(() => undefined);
}

/** The picker shortcut: picking, or saving the selection when there is one that counts (the page decides). */
export async function handleCommand(command: string, tab: chrome.tabs.Tab | undefined, deps: ActionDeps): Promise<void> {
  if (command !== PICKER_COMMAND || !tab?.id) return;
  if (await deps.restricted(tab.url)) return refuse(deps);
  await deps.run(tab.id, { action: 'pick', mode: 'section', toggle: true });
}

/**
 * Save selection to CreativeVault. A selection in a frame the top page cannot
 * read comes as Chrome's selectionText, which has lost its line breaks.
 */
export async function handleMenuClick(info: chrome.contextMenus.OnClickData, tab: chrome.tabs.Tab | undefined, deps: ActionDeps): Promise<void> {
  if (info.menuItemId !== MENU_ID || !tab?.id) return;
  if (await deps.restricted(tab.url)) return refuse(deps);
  const inFrame = typeof info.frameId === 'number' && info.frameId !== 0 && Boolean(info.selectionText);
  await deps.run(tab.id, { action: 'selection', via: 'menu', ...(inFrame ? { frameText: info.selectionText! } : {}) });
}
