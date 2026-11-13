// Content script entry. Injected on demand (popup or ⌥ C) with activeTab,
// so it only ever runs on a page the user asked to capture.

import type { ToContent } from '../shared/messages';
import { Controller } from './controller';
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
        // Capture without any UI. Used by the technical test and the end to
        // end tests to look at what a save contains.
        const el = document.querySelector(message.selector);
        if (!el) {
          sendResponse({ ok: false, error: 'No element for that selector' });
          return false;
        }
        void (async () => {
          try {
            const capture = await captureSection(el, { kind: message.kind });
            const shot = await screenshotElement(el, { hide: async () => {}, show: () => {} });
            sendResponse({
              ok: true,
              capture,
              shot: shot.ok ? { bytes: shot.bytes, width: shot.width, height: shot.height, preview: shot.preview.slice(0, 64) } : shot,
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
