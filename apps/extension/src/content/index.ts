// Content script entry. Injected on demand (popup or the shortcut) with activeTab,
// so it only ever runs on a page the user asked to capture.

import type { ToContent } from '../shared/messages';
import { Controller } from './controller';
import { watchScriptedMotion } from './extract/motion';
import { captureSection } from './extract/section';
import { screenshotElement } from './screenshot';

declare global {
  interface Window {
    __creativevault?: boolean;
  }
}

if (!window.__creativevault) {
  window.__creativevault = true;
  const controller = new Controller();

  chrome.runtime.onMessage.addListener((message: ToContent, sender, sendResponse) => {
    if (sender.id !== chrome.runtime.id) return false;
    switch (message.type) {
      case 'cv:ping':
        sendResponse({ ok: true });
        return false;
      case 'cv:run': {
        const { type: _t, ...action } = message;
        controller.run(action);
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
