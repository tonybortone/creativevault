// Content script entry. Injected on demand (popup or the shortcut) with activeTab,
// so it only ever runs on a page the user asked to capture. Once per page:
// a copy left by an extension that was since reloaded or updated is taken
// over (instance.ts).

import { backgroundIsCurrent } from '../shared/build';
import type { ToContent } from '../shared/messages';
import { Controller } from './controller';
import { watchScriptedMotion } from './extract/motion';
import { captureSection } from './extract/section';
import { TAKEOVER_EVENT, oldCopyLeft, runtimeAlive, takeOver, whenLinkCut } from './instance';
import { screenshotElement } from './screenshot';

declare global {
  interface Window {
    __creativevault?: unknown;
  }
}

if (takeOver(window, { alive: runtimeAlive })) {
  const controller = new Controller();
  // An older copy still holds the page: every flow asks for a refresh instead.
  if (oldCopyLeft()) controller.oldCopyOnPage();
  // This copy lost its extension: its UI goes, and a recording says why.
  whenLinkCut(() => controller.orphaned());
  // A new copy took the page over: this one stops, if it really lost its extension.
  document.addEventListener(TAKEOVER_EVENT, () => {
    if (!runtimeAlive()) controller.retire();
  });
  // The page goes away (a reload, another page, or the back and forward cache).
  window.addEventListener('pagehide', (e) => controller.pageHidden(e.persisted));

  // The background that asks may be older than this script (shared/build.ts): then nothing is
  // read. Once it is the right one it stays so: a reload would cut this copy off.
  let current = false;
  const ready = async () => (current ||= await backgroundIsCurrent());

  chrome.runtime.onMessage.addListener((message: ToContent, sender, sendResponse) => {
    if (sender.id !== chrome.runtime.id) return false;
    switch (message.type) {
      case 'cv:ping':
        sendResponse({ ok: true });
        return false;
      case 'rec:ended':
        controller.recordingEnded(message.reason);
        sendResponse({ ok: true });
        return false;
      case 'cv:run': {
        const { type: _t, ...action } = message;
        if (current) controller.run(action);
        else void ready().then((ok) => (ok ? controller.run(action) : controller.updateWaiting()));
        sendResponse({ ok: true });
        return false;
      }
      case 'cv:extract': {
        // Capture without any UI, for the technical test. Test build only.
        if (!__TEST_HOOKS__) return false;
        const el = document.querySelector(message.selector);
        if (!el) {
          sendResponse({ ok: false, error: 'No element for that selector' });
          return false;
        }
        void (async () => {
          try {
            const scripted = message.kind === 'motion' ? watchScriptedMotion(el) : Promise.resolve(0);
            const capture = await captureSection(el, { kind: message.kind });
            capture.motion.scriptedChanges = await scripted;
            const shot = await screenshotElement(el, { hide: async () => {}, show: () => {} });
            const base64Bytes = (url: string) => Math.round(((url.length - url.indexOf(',') - 1) * 3) / 4);
            sendResponse({
              ok: true,
              capture,
              shot: shot.ok
                ? {
                    width: shot.width,
                    height: shot.height,
                    pngBytes: shot.screenshot ? base64Bytes(shot.screenshot) : 0,
                    webpBytes: base64Bytes(shot.preview),
                    screenshot: message.withImages ? shot.screenshot : undefined,
                  }
                : shot,
            });
          } catch (e) {
            sendResponse({ ok: false, error: e instanceof Error ? e.message : String(e) });
          }
        })();
        return true;
      }
      default:
        return false;
    }
  });
}
