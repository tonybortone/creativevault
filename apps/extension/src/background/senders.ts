// Who may ask the background for what. The popup's actions come only from
// the popup page; everything that captures or saves comes only from our
// content script in the top frame of a tab. Pages cannot message the
// extension at all (no externally_connectable); this is a second line.

import { sourceDomain, validateSave, type ErrorReply, type Save } from '@creativevault/core';

export interface SenderInfo {
  id?: string;
  url?: string;
  frameId?: number;
  tab?: { id?: number; url?: string };
}

const POPUP_ONLY = new Set(['popup:state', 'popup:run', 'popup:open']);
/** The offscreen recorder only says it lost the tab's picture. */
const RECORDER_ONLY = new Set(['rec:lost']);
/** The consent screen: in the popup, or as the popup's page in a tab of its own when Chrome will not open the popup. */
const CONSENT_SCREEN = new Set(['consent:open', 'consent:agree', 'consent:decline']);

export function senderAllowed(type: string, sender: SenderInfo, extensionId: string, popupUrl: string, testHooks = false): boolean {
  if (sender.id !== extensionId) return false;
  // Our own offscreen page; the end to end tests open it in a tab of its own.
  if (RECORDER_ONLY.has(type)) return Boolean(sender.url?.startsWith(`chrome-extension://${extensionId}/offscreen/`));
  if (CONSENT_SCREEN.has(type)) return Boolean(sender.url?.startsWith(popupUrl));
  // Asked first by the popup's page, wherever it is open, and by our content script (below). It reads nothing.
  if (type === 'worker:build' && sender.url?.startsWith(popupUrl)) return true;
  if (POPUP_ONLY.has(type)) {
    // The real popup has no tab. The test build opens it as a tab page.
    return Boolean(sender.url?.startsWith(popupUrl)) && (testHooks || !sender.tab);
  }
  return typeof sender.tab?.id === 'number' && sender.frameId === 0 && !sender.url?.startsWith(`chrome-extension://${extensionId}/`);
}

/**
 * A save the content script sends must follow the schema and come from the
 * page it says it comes from. Null when it does.
 */
export function checkSave(save: Save, tabUrl: string | undefined): ErrorReply | null {
  const problems = validateSave(save);
  if (problems.length) {
    return { ok: false, error: { code: 'bad_request', message: `The save does not follow the schema: ${problems.map((p) => `${p.path} ${p.message}`).join(', ')}` } };
  }
  if (!tabUrl || sourceDomain(tabUrl) !== save.source.domain) {
    return { ok: false, error: { code: 'bad_request', message: 'The save does not come from the page in this tab.' } };
  }
  return null;
}
