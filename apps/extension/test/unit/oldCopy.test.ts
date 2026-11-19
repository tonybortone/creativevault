// @vitest-environment happy-dom
// A copy of the content script from before the takeover (814176c or earlier)
// that was in use when the extension was updated keeps listening on the
// window, and can take the page's clicks until the tab is refreshed. The new
// copy cannot reach it, so it says so in one line instead of starting a flow
// those clicks would never reach.

import { Controller } from '../../src/content/controller';

let controller: Controller | null = null;

beforeEach(() => {
  vi.stubGlobal('chrome', {
    runtime: { id: 'test', sendMessage: () => Promise.resolve({ ok: true, spaces: [] }) },
    storage: { local: { get: () => Promise.resolve({ pickSessions: 99 }), set: () => Promise.resolve() } },
  });
  document.body.replaceChildren();
  document.elementsFromPoint = () => [document.body];
});

afterEach(() => {
  controller?.stop();
  controller = null;
  document.querySelector('[data-creativevault]')?.remove();
  vi.unstubAllGlobals();
});

const root = () => document.querySelector('[data-creativevault]')!.shadowRoot!;

describe('a page an old copy may still hold', () => {
  it('asks to refresh the page, in one line, instead of picking', () => {
    controller = new Controller();
    controller.oldCopyOnPage();
    controller.run({ action: 'pick', mode: 'section' });
    const notice = root().querySelector('[data-testid="cv-notice"]');
    expect(notice?.textContent).toContain('Refresh this page to use CreativeVault here');
    expect(notice?.querySelector('.cv-banner-detail')).toBeNull();
    expect(root().querySelector('[data-testid="cv-bar"]')).toBeNull();
  });

  // While the old copy still picks, its window listeners come first: they eat
  // every click, and take Return and the first Esc. So the notice asks for
  // nothing the old copy would take: no button to click, no focus for
  // Return, and it goes by itself.
  it('needs no click and takes no focus, and goes by itself', async () => {
    vi.useFakeTimers();
    try {
      controller = new Controller();
      controller.oldCopyOnPage();
      controller.run({ action: 'pick', mode: 'section' });
      const notice = root().querySelector('[data-testid="cv-notice"]')!;
      expect(notice.querySelector('button')).toBeNull();
      expect(root().activeElement).toBeNull();
      await vi.advanceTimersByTimeAsync(7000);
      expect(document.querySelector('[data-creativevault]')?.shadowRoot?.querySelector('[data-testid="cv-notice"]') ?? null).toBeNull();
    } finally {
      vi.useRealTimers();
    }
  });

  it('picks as usual on a page with no old copy', () => {
    controller = new Controller();
    controller.run({ action: 'pick', mode: 'section' });
    expect(root().querySelector('[data-testid="cv-bar"]')).not.toBeNull();
  });
});
