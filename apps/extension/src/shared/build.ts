// Whether Chrome runs the background these files came with. The Mac app
// refreshes the extension's folder while Chrome is open: the popup and the
// content script then come from the new files, but the background stays the old
// one until the extension reloads, also after Chrome quits when both builds
// have the same version. The old one does not know what new files ask, and
// 0.1.2 starts a capture without asking for consent.

import type { ToBackground, WorkerBuildReply } from './messages';

/** False when the background is from another build. One from before worker:build gives no reply. */
export async function backgroundIsCurrent(): Promise<boolean> {
  const message: ToBackground = { type: 'worker:build' };
  const reply = (await chrome.runtime.sendMessage(message).catch(() => undefined)) as WorkerBuildReply | undefined;
  return reply?.build === __BUILD_ID__;
}
